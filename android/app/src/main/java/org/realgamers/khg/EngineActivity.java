package org.realgamers.khg;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.util.Log;
import android.view.WindowManager;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.*;
import java.util.*;

/**
 * Runs Klingon Honor Guard on OldUnreal 227k (glibc ARM64 build) inside the app: lays out the engine's folder tree (GameLayout) and starts the engine
 * through the bundled glibc loader with the preloaded shim (android/shim/ue227exe.c). GameActivity extends this with the
 * screen and the input; on its own this activity only shows the engine log. Output is logged to logcat, tag UESRV.
 * Started with --es mode server (the server console, ServerSettingsActivity) it runs a dedicated server instead: 227's ucc-bin-arm64
 * "server <url>" with an ini of its own (files/config/UnrealServer.ini, rebuilt from 227's template and the profile at every start),
 * and shows the log, the server's status (map, players) and the address players connect to. Extras: profile <name> (a saved server
 * profile; default: the default profile), map <url> (overrides the profile's start URL).
 *   adb shell am start -n org.realgamers.khg/.GameActivity [--es map M02] [--ei seconds 60] [--ez reset_ini true] [--ez nosound true]
 *     [--es renderer gpu|soft|ax]   (ax: AXOpenGLDrv, the GPU renderer with per-pixel lighting, docs/RENDERERS.md)
 * Renderers: gpu (NabGpuDrv, the default) or soft (SoftDrv, the port of 227's software renderer, src/native/SoftDrv227). An explicit choice
 * (renderer extra: the launcher's buttons, adb) is saved in the ini; without one the ini's GameRenderDevice decides, so the game's own menu
 * can switch (Options > Preferences > Video > Video Driver, Restart). That Restart, like every other in the game's menus, is the engine's
 * RELAUNCH: it saves its settings, exits and starts itself again, which cannot work from inside the app; the app starts the game screen again
 * instead (with the presenter of the renderer now saved: GameActivity).
 */
public class EngineActivity extends Activity {
    static final String TAG = "UESRV";
    final StringBuilder shown = new StringBuilder();
    TextView tv, statusView;                            // the log, and (dedicated server) the server's status line
    volatile Process engine;
    AudioBridge audio;
    volatile boolean stopping;                          // the app stopped the engine (screen closed, test timer): not a crash
    volatile String critical, signal, crashContext;     // the engine's first "Critical:" line, its crash signal line and the log before them
    volatile int gpuWaitingSeconds;
    volatile boolean background;                        // the game screen is in the background: the engine keeps running

    static final String GPU_DEVICE = "NabGpuDrv.NabGpuRenderDevice", AX_DEVICE = "AXOpenGLDrv.NabGpuRenderDevice", SOFT_DEVICE = "SoftDrv.SoftwareRenderDevice", CLIENT = "SDLDrv.SDLClient", APP_SECTION = "KhgAndroid";
    volatile boolean relaunch;                          // the engine asked to be started again (RELAUNCH: a setting the game's menu restarts for)

    /** The render device of this start: the renderer extra (gpu | soft), else the ini's (any other device, e.g. a GL device the menu offers
     *  but the app cannot run, counts as gpu). GameActivity picks its presenter with the same rule. */
    static String chosenDevice(android.content.Context c, Intent in) {
        String r = in.getStringExtra("renderer");
        if (r != null) return "soft".equals(r) ? SOFT_DEVICE : "ax".equals(r) ? AX_DEVICE : GPU_DEVICE;      // ax: AXOpenGLDrv, the GPU renderer with per-pixel lighting
        String d = null; try { if (systemIni(c).exists()) d = IniFile.load(systemIni(c)).get("Engine.Engine", "GameRenderDevice"); } catch (Exception e) { }
        return d != null && d.equalsIgnoreCase(SOFT_DEVICE) ? SOFT_DEVICE : d != null && d.equalsIgnoreCase(AX_DEVICE) ? AX_DEVICE : GPU_DEVICE;
    }

    void log(String s) { Log.i(TAG, s); synchronized (shown) { shown.append(s).append('\n'); if (shown.length() > 20000) shown.delete(0, shown.length() - 16000); } runOnUiThread(() -> { if (tv != null) synchronized (shown) { tv.setText(shown); } }); }

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        LaunchState.installCrashHandler(this);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (!(this instanceof GameActivity)) {
            tv = new TextView(this); tv.setTextSize(9); tv.setTypeface(android.graphics.Typeface.MONOSPACE); ScrollView sv = new ScrollView(this); sv.addView(tv);
            android.widget.LinearLayout col = new android.widget.LinearLayout(this); col.setOrientation(android.widget.LinearLayout.VERTICAL);
            statusView = new TextView(this); statusView.setTextSize(16); statusView.setPadding(16, 8, 16, 8); statusView.setTextColor(0xFFFFD83A);
            col.addView(statusView); col.addView(sv, new android.widget.LinearLayout.LayoutParams(-1, 0, 1f)); setContentView(col);
        }
        File in = new File(getFilesDir(), "input"), fr = new File(getFilesDir(), "frames"); in.mkdirs(); fr.mkdirs();
        for (String f : new String[]{"input/events.log", "input/touch.log", "input/menu.txt", "frames/gpu.shm", "frames/fb.shm"}) new File(getFilesDir(), f).delete();
        new Thread(() -> {
            try { run(); }
            catch (Throwable t) { log("EXCEPTION " + t); Log.e(TAG, "failed", t); if (!stopping) { LaunchState.sessionEnded(this); LaunchState.problem(this, "The game could not be started: " + t, Log.getStackTraceString(t) + "\n" + logTail(40)); toSetup(); } }
        }, "ue-engine").start();
    }

    /** The engine is a child process of the app: stop it when the screen goes away so no session lingers. */
    @Override protected void onDestroy() {
        stopping = true; Process p = engine; if (p != null) p.destroyForcibly(); if (audio != null) audio.stop();
        LaunchState.sessionEnded(this);
        super.onDestroy();
    }

    void toSetup() { runOnUiThread(() -> { if (isFinishing()) return; startActivity(new Intent(this, MainActivity.class)); finish(); }); }

    String logTail(int n) {
        String s; synchronized (shown) { s = shown.toString(); }
        int i = s.length(); for (int k = 0; k <= n && i > 0; k++) i = s.lastIndexOf('\n', i - 1);
        return s.substring(Math.max(0, i + 1));
    }

    /** Engine output lines that tell of trouble: fatal errors, crash signals, and the GPU renderer never reaching the screen. */
    void watch(String l) {
        if (critical == null && (l.contains("Critical:") || l.startsWith("appError called")) && !l.contains("backtrace")) critical = l.trim();
        if (signal == null && l.contains("Signal: SIG") && !stopping) signal = l.trim();
        if (crashContext == null && (critical != null || signal != null)) crashContext = logTail(40);
        // RELAUNCH (the game's Restart buttons): the engine saves its settings and quits, then fails to start itself again ("Failed to launch
        // process": it cannot exec its own binary from inside the app). That error is expected; the app restarts the game instead.
        // Its attempt leaves a forked copy of itself behind, asleep and holding the log pipe open: once the engine has exited, that copy is
        // killed so the log ends and run() can go on.
        if (!relaunch && l.contains("appRequestExit(0) RELAUNCH")) {
            relaunch = true; stopping = true; log("the game asked to be restarted");
            final Process p = engine;
            new Thread(() -> { try { p.waitFor(); } catch (InterruptedException e) { } killStrayEngines(); }, "ue-relaunch").start();
        }
        if (l.contains("NABFPS:")) {                    // once a second (NabGpuDrv): "gpu attached" or "gpu waiting" for the screen's executor
            if (l.contains("gpu waiting")) {
                if (!background && ++gpuWaitingSeconds == 20) LaunchState.problem(this, GPU_PROBLEM + " (the GPU renderer's frames did not reach the screen for 20 s).",
                    "If the screen was off when the game started, start it again with the screen on.\n\n" + logTail(20));
            } else if (l.contains("gpu attached")) { if (gpuWaitingSeconds >= 20) LaunchState.clearProblemIf(this, GPU_PROBLEM); gpuWaitingSeconds = 0; }
        }
    }
    static final String GPU_PROBLEM = "The game's picture did not appear";
    volatile String device;                             // the render device this start uses

    /** Kills engine processes of this app other than the running one: what an engine's RELAUNCH leaves behind (see watch). */
    void killStrayEngines() {
        final String exe = new File(GameLayout.sysArm(this), GameLayout.exe(this, "unreal-bin")).getPath();
        File[] procs = new File("/proc").listFiles(); if (procs == null) return;
        for (File d : procs) {
            int pid; try { pid = Integer.parseInt(d.getName()); } catch (NumberFormatException e) { continue; }
            if (pid == android.os.Process.myPid()) continue;
            try (FileInputStream in = new FileInputStream(new File(d, "cmdline"))) {
                byte[] b = new byte[4096]; int n = in.read(b); if (n <= 0) continue;
                if (new String(b, 0, n).contains(exe)) { log("stopping a leftover engine process " + pid); android.os.Process.killProcess(pid); }
            } catch (Exception e) { /* not ours or gone */ }
        }
    }

    /** The persistent ini files (the engine's own folder is rebuilt at every start). */
    static File configDir(android.content.Context c) { return new File(c.getFilesDir(), "config"); }
    static File systemIni(android.content.Context c) { return new File(configDir(c), "KHG.ini"); }
    static File userIni(android.content.Context c) { return new File(configDir(c), "KHGUser.ini"); }

    /** The setup screen's reset: removes the game's settings files, so the next start makes them again from the data folder's templates
     *  (run(): fresh). Saved games (in the data folder) and the dedicated server's profiles and inis are not touched. Refused while a game
     *  runs (the engine saves its settings when it quits) and without readable templates (the game could not start without settings).
     *  Returns null when done, else why not. */
    static String resetSettings(android.content.Context c, File data) {
        if (LaunchState.sessionLive) return "The game is running and would save its settings again: quit it first (Main menu > QUIT), then reset.";
        for (String n : new String[]{"KHG.ini", "KHGUser.ini"}) {
            File t = new File(data, "System/" + n);
            if (!t.canRead() || t.length() == 0) return "Not reset: " + t + " (the default settings) cannot be read. Set the data folder and \"All files access\" first.";
        }
        for (File f : new File[]{userIni(c), systemIni(c)}) if (f.exists() && !f.delete()) return "Not reset completely: cannot delete " + f + ".";
        Log.i("UESRV", "settings reset from the setup screen");
        return null;
    }

    void run() throws Exception {
        String d = getIntent().getStringExtra("data");
        File data = d != null ? new File(d) : GameLayout.dataRoot(this);
        log("data folder: " + data);
        if (DataCheck.needsAllFilesAccess(this, data)) {
            LaunchState.problem(this, "The app needs \"All files access\" to read the game data in " + data + ".", ""); toSetup(); return;
        }
        for (String n : GameLayout.prepare(this, data)) log(n);
        if ("server".equals(getIntent().getStringExtra("mode"))) { runServer(); return; }
        File nat = new File(getApplicationInfo().nativeLibraryDir), files = getFilesDir();
        File glibc = new File(files, "glibc"), gconv = new File(files, "gconv"), sys = GameLayout.sysArm(this), home = new File(files, "home"), run = new File(files, "run");
        run.mkdirs();
        File exe = new File(sys, GameLayout.exe(this, "unreal-bin")), sysIni = systemIni(this), uIni = userIni(this);
        configDir(this).mkdirs();
        boolean reset = getIntent().getBooleanExtra("reset_ini", false), fresh = reset || !sysIni.exists();
        // the templates: the data folder's KHG.ini and KHGUser.ini (scripts/android-data.sh: 227k's, with the game's settings
        // and key bindings)
        if (fresh) GameLayout.copy(new java.io.FileInputStream(new File(data, "System/KHG.ini")), sysIni);
        if (reset || !uIni.exists()) { GameLayout.copy(new java.io.FileInputStream(new File(data, "System/KHGUser.ini")), uIni); padBindings(uIni); }
        else upgradeStickBindings(uIni);
        touchMenus(uIni);
        IniFile ini = IniFile.load(sysIni);
        // NabGpuDrv or SoftDrv: the only renderers that can draw here (227's GL devices need a GL context in the glibc process).
        device = fresh && getIntent().getStringExtra("renderer") == null ? GPU_DEVICE : chosenDevice(this, getIntent());
        for (String k : new String[]{"GameRenderDevice", "WindowedRenderDevice", "RenderDevice"}) ini.set("Engine.Engine", k, device);
        ini.set("Engine.Engine", "ViewportManager", CLIENT);             // DefaultLinux.ini says SDL2Drv.SDL2Client; 227 reads and saves SDLDrv.SDLClient
        String size = getIntent().getStringExtra("size");
        if (size == null && (fresh || ini.get(CLIENT, "WindowedViewportX") == null)) size = defaultSize();
        if (size != null) { String[] wh = size.split("x"); for (String k : new String[]{"Windowed", "Fullscreen"}) { ini.set(CLIENT, k + "ViewportX", wh[0]); ini.set(CLIENT, k + "ViewportY", wh[1]); } }
        ini.set(CLIENT, "StartupFullscreen", "False"); ini.set(CLIENT, "UseJoystick", "True"); ini.set(CLIENT, "JoystickNumber", "0");
        if (GameLayout.hdPaths(this, ini)) log("larger textures: " + new File(GameLayout.dataRoot(this), "HDTextures"));
        ini.save(sysIni);
        log("renderer " + ini.get("Engine.Engine", "GameRenderDevice") + ", " + ini.get(CLIENT, "WindowedViewportX") + "x" + ini.get(CLIENT, "WindowedViewportY"));
        // No map given: 227's own start (the ini's LocalMap: the intro flyby, then the menu).
        String map = getIntent().getStringExtra("map"); if (map == null) map = ini.get("URL", "LocalMap"); if (map == null) map = "Klingon.unr";
        // Preloaded: the shim
        String preload = new File(nat, "libue227exe.so").getPath();
        List<String> cmd = new ArrayList<>(Arrays.asList(new File(nat, "libld_so.so").getPath(), "--preload", preload,
            "--library-path", glibc.getPath() + ":" + sys.getPath(), exe.getPath(), map, "ini=" + sysIni.getPath(), "userini=" + uIni.getPath(), "-log"));
        final boolean sound = !getIntent().getBooleanExtra("nosound", false);
        if (!sound) cmd.add("-nosound");
        final boolean soft = SOFT_DEVICE.equals(device);
        if (soft) cmd.add("-NoForceSDLDrv");                              // 227's launcher would replace SoftDrv with OpenGLDrv
        ProcessBuilder pb = new ProcessBuilder(cmd).directory(sys).redirectErrorStream(true);
        Map<String, String> env = pb.environment();
        env.put("HOME", home.getPath()); env.put("XDG_RUNTIME_DIR", run.getPath()); env.put("NAB_EXE_PATH", exe.getPath()); env.put("GCONV_PATH", gconv.getPath());
        env.put("GLIBC_TUNABLES", "glibc.pthread.rseq=0");
        env.put("DBUS_SESSION_BUS_ADDRESS", "disabled:");                 // SDL3 would otherwise try to start a D-Bus session
        env.put("SDL_VIDEODRIVER", "offscreen"); env.put("SDL_AUDIODRIVER", "dummy");
        env.put("NAB_SCREEN_SIZE", screenSize());
        env.put("NAB_GPU_SHM", new File(files, "frames/gpu.shm").getPath());
        if (soft) env.put("NAB_SOFT_SHM", new File(files, "frames/fb.shm").getPath());   // SoftDrv's frames for GameActivity's presenter (NabFrameSink.h)
        env.put("NAB_INPUT_FILE", new File(files, "input/events.log").getPath()); env.put("NAB_TOUCH_FILE", new File(files, "input/touch.log").getPath());
        env.put("NAB_MENU_FILE", new File(files, "input/menu.txt").getPath()); env.put("NAB_PAD_FILE", new File(files, "input/pad.txt").getPath());
        if (getIntent().getBooleanExtra("touchdebug", false)) env.put("NAB_TOUCH_DEBUG", "1");
        if (sound) { audio = new AudioBridge(files); env.putAll(audio.prepare()); audio.start(); }
        String extra = getIntent().getStringExtra("env");                // debugging: --es env "NAB_GPU_STATS=1;OTHER=2" for the engine process
        if (extra != null) for (String kv : extra.split(";")) { int i = kv.indexOf('='); if (i > 0) env.put(kv.substring(0, i), kv.substring(i + 1)); }
        log("start: " + cmd.subList(5, cmd.size()));
        LaunchState.sessionStarted(this);
        Process p = pb.start(); engine = p;
        int seconds = getIntent().getIntExtra("seconds", 0);
        if (seconds > 0) new Thread(() -> { try { Thread.sleep(seconds * 1000L); } catch (InterruptedException e) { } log("stopping after " + seconds + " s"); stopping = true; p.destroy(); }).start();
        try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()))) { String l; while ((l = r.readLine()) != null) { log(l); watch(l); } } catch (InterruptedIOException e) { /* stopped */ }
        int code = p.waitFor();
        log("engine exit code " + code);
        if (engine != p) return;
        if (relaunch) {                                                   // a new game screen, with what the engine saved (the renderer among it)
            LaunchState.sessionEnded(this); log("starting the game again (renderer now " + chosenDevice(this, new Intent()) + ")");
            runOnUiThread(() -> { Intent i = getIntent(); for (String k : new String[]{"renderer", "size", "reset_ini"}) i.removeExtra(k); setIntent(i); recreate(); });
            return;
        }
        if (!stopping && (code != 0 || critical != null || signal != null)) {     // the engine crashed or gave up: tell the player on the setup screen
            LaunchState.sessionEnded(this);
            String what = critical != null ? critical.replaceFirst("^.*?Critical:\\s*", "") : signal != null ? signal.replaceFirst("^.*?Signal:\\s*", "") : "exit code " + code;
            LaunchState.problem(this, "The game stopped with an error: " + what, "Engine exit code " + code + ". The engine log up to the error:\n" + (crashContext != null ? crashContext + "\n[...]\n" + logTail(8) : logTail(60)));
            toSetup(); return;
        }
        LaunchState.sessionEnded(this); if (!isFinishing()) runOnUiThread(this::finish);      // the player quit: the app closes
    }


    /** Dedicated server: 227's ucc "server <url>" through the same loader and shim, no screen, no sound. Its ini is rebuilt at every start
     *  from 227's template with the profile applied (ServerProfile.apply); the player's ini persists. The log stays on this screen; Back
     *  (closing the screen) stops the server. Android may stop a background app: keep the screen open while the server runs. */
    void runServer() throws Exception {
        File nat = new File(getApplicationInfo().nativeLibraryDir), files = getFilesDir();
        File glibc = new File(files, "glibc"), gconv = new File(files, "gconv"), sys = GameLayout.sysArm(this), home = new File(files, "home"), run = new File(files, "run");
        run.mkdirs(); configDir(this).mkdirs();
        File exe = new File(sys, GameLayout.exe(this, "ucc-bin")), ini = new File(configDir(this), "KHGServer.ini"), uIni = new File(configDir(this), "KHGServerUser.ini");
        ServerProfile prof = new ServerProfile(); String pn = getIntent().getStringExtra("profile");
        if (pn != null) try { prof = ServerProfile.load(this, pn); } catch (Exception e) { log("cannot load server profile \"" + pn + "\" (" + e + "): using the default settings"); }
        File data = GameLayout.dataRoot(this);
        GameLayout.copy(new java.io.FileInputStream(new File(data, "System/KHG.ini")), ini);   // the server's ini = the game's template + the profile
        IniFile si = IniFile.load(ini); for (String n : prof.apply(si)) log(n); GameLayout.hdPaths(this, si); si.save(ini);
        if (getIntent().getBooleanExtra("reset_ini", false) || !uIni.exists()) GameLayout.copy(new java.io.FileInputStream(new File(data, "System/KHGUser.ini")), uIni);
        String map = getIntent().getStringExtra("map"); if (map == null || map.trim().isEmpty()) map = prof.url();
        String port = String.valueOf(prof.port);
        List<String> cmd = new ArrayList<>(Arrays.asList(new File(nat, "libld_so.so").getPath(), "--preload", new File(nat, "libue227exe.so").getPath(),
            "--library-path", glibc.getPath() + ":" + sys.getPath(), exe.getPath(), "server", map.trim(), "ini=" + ini.getPath(), "userini=" + uIni.getPath(), "-log"));
        ProcessBuilder pb = new ProcessBuilder(cmd).directory(sys).redirectErrorStream(true);
        Map<String, String> env = pb.environment();
        env.put("HOME", home.getPath()); env.put("XDG_RUNTIME_DIR", run.getPath()); env.put("NAB_EXE_PATH", exe.getPath()); env.put("GCONV_PATH", gconv.getPath());
        env.put("GLIBC_TUNABLES", "glibc.pthread.rseq=0"); env.put("DBUS_SESSION_BUS_ADDRESS", "disabled:");
        env.put("SDL_VIDEODRIVER", "offscreen"); env.put("SDL_AUDIODRIVER", "dummy");
        log("dedicated server: " + map.trim());
        for (String a : localAddresses()) log("players connect to " + a + ":" + port + " (Multiplayer > Open Location: unreal://" + a + ":" + port + ")");
        log("start: " + cmd.subList(5, cmd.size()));
        Process p = pb.start(); engine = p;
        int seconds = getIntent().getIntExtra("seconds", 0);
        if (seconds > 0) new Thread(() -> { try { Thread.sleep(seconds * 1000L); } catch (InterruptedException e) { } log("stopping after " + seconds + " s"); stopping = true; p.destroy(); }).start();
        final String addr = localAddresses().get(0) + ":" + port;
        // The server sets the terminal title (ESC ] 0 ; <map> (<n> players) BEL) between its log lines, without line breaks: read character
        // by character, a title goes to the status line at once and is left out of the log.
        try (Reader r = new InputStreamReader(p.getInputStream())) {
            StringBuilder line = new StringBuilder(), t = null; int c, prev = 0;
            while ((c = r.read()) >= 0) {
                if (t != null) {                                          // inside a title
                    if (c == 7 || c == '\n') { final String st = t.toString().replaceFirst("^0;", "").trim() + "   -   " + addr; t = null; runOnUiThread(() -> { if (statusView != null) statusView.setText(st); }); }
                    else t.append((char) c);
                } else if (prev == 27 && c == ']') { line.setLength(Math.max(0, line.length() - 1)); t = new StringBuilder(); }
                else if (c == '\n') { String l = line.toString().trim(); line.setLength(0); if (!l.isEmpty()) log(l); }
                else line.append((char) c);
                prev = c;
            }
            if (line.toString().trim().length() > 0) log(line.toString().trim());
        } catch (InterruptedIOException e) { /* stopped */ }
        runOnUiThread(() -> { if (statusView != null) statusView.setText("server stopped"); });
        log("server exit code " + p.waitFor() + (stopping ? "" : ": the server stopped (the log above says why). Close this screen to go back."));
    }

    /** The device's IPv4 addresses on its networks (Wi-Fi, Ethernet, a hotspot), for players to connect to. */
    static List<String> localAddresses() {
        List<String> out = new ArrayList<>();
        try {
            for (java.net.NetworkInterface n : Collections.list(java.net.NetworkInterface.getNetworkInterfaces())) {
                if (!n.isUp() || n.isLoopback()) continue;
                for (java.net.InetAddress a : Collections.list(n.getInetAddresses()))
                    if (a instanceof java.net.Inet4Address && !a.isLoopbackAddress()) out.add(a.getHostAddress());
            }
        } catch (Exception e) { /* none known */ }
        if (out.isEmpty()) out.add("<this device's address>");
        return out;
    }

    /** Pad bindings of a fresh user ini (the shim's virtual joystick: Joy1 right trigger, Joy2 A, Joy3 left trigger, Joy4 B, Joy5 RB, Joy6 LB,
     *  Joy7 X, Joy8 Y, Joy9 Back, Joy11 left stick click (Start presses Escape: the shim), Joy12 right stick click; the D-pad keeps 227's defaults). */
    static void padBindings(File uIni) throws IOException {
        IniFile u = IniFile.load(uIni);
        // The pad's buttons are the game's Klingons.KhgPad (Options > Gamepad), on this app's layout (0: the shim's virtual joystick);
        // the stick bindings serve when its stick handling is off.
        u.removeSection("Klingons.KhgPad");                                // (a template from a PC that was played on)
        u.set("Klingons.KhgPad", "bEnabled", "True"); u.set("Klingons.KhgPad", "Layout", "0");
        for (String[] kv : STICKS) u.set("Engine.Input", kv[0], kv[1]);
        u.save(uIni);
    }

    /** Menu touches reach the game as the mouse; Klingons.KhgMenuTouch works its menus with them where this is set (a PC's mouse is left alone). */
    static void touchMenus(File uIni) throws IOException {
        IniFile u = IniFile.load(uIni); if ("True".equals(u.get("Klingons.KhgMenuTouch", "bEnabled"))) return;
        u.set("Klingons.KhgMenuTouch", "bEnabled", "True"); u.save(uIni);
    }

    /** Stick bindings. 227's SDLDrv hands a joystick axis over as value / 65536 (+-0.5 at full deflection, SDL's up = negative), and its
     *  default bindings (speed 2 to 5.9) then barely move the player: full deflection here equals the keyboard's MoveForward/StrafeRight
     *  (300), turns at 250 (keyboard 150) and looks up/down at 200. With the Gamepad menu's stick handling on (UGoldPad, the default),
     *  the sticks bypass these bindings. */
    static final String[][] STICKS = { {"JoyX", "Axis aStrafe Speed=600"}, {"JoyY", "Axis aBaseY Speed=-600"}, {"JoyU", "Axis aBaseX Speed=500"}, {"JoyV", "Axis aLookUp Speed=-400"} };

    /** A user ini from before the stick bindings (still 227's JoyY default) gets them; bindings the player changed are kept. */
    static void upgradeStickBindings(File uIni) throws IOException {
        IniFile u = IniFile.load(uIni); String y = u.get("Engine.Input", "JoyY");
        if (y == null || !y.replace(" ", "").equalsIgnoreCase("AxisaBaseYspeed=2")) return;
        for (String[] kv : STICKS) u.set("Engine.Input", kv[0], kv[1]);
        u.save(uIni);
    }

    /** The screen in landscape, "WxH". */
    String screenSize() {
        android.util.DisplayMetrics m = new android.util.DisplayMetrics(); getWindowManager().getDefaultDisplay().getRealMetrics(m);
        return Math.max(m.widthPixels, m.heightPixels) + "x" + Math.min(m.widthPixels, m.heightPixels);
    }

    /** The first start's resolution: 720 lines at the screen's aspect ratio (UWindow's menus need about 600 lines to fit). */
    String defaultSize() {
        String[] s = screenSize().split("x"); int w = Integer.parseInt(s[0]), h = Integer.parseInt(s[1]);
        int lines = Math.min(720, h);
        return ((int) Math.round((double) lines * w / h / 2) * 2) + "x" + lines;
    }
}
