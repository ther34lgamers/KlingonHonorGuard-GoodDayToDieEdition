package org.realgamers.khg;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.util.Log;
import android.view.View;
import android.widget.*;
import java.io.File;

/**
 * The launcher. Normally it starts the game at once. The setup screen (the folder holding the Klingon Honor Guard data folder made on a PC, "All files
 * access", the data check, Play) comes up instead, like the stock games' first-run and
 * post-crash screens, when:
 *   - this is the first start (setup never completed with Play),
 *   - the last session crashed, or the app recorded a device problem (LaunchState),
 *   - the app cannot read the data folder (missing folder, "All files access" not granted),
 *   - files are missing from the data folder and the player has not started the game with this data state before,
 *   - or it was asked for: the "Setup" shortcut (long-press on the icon), or adb extras: --ez setup true, --es data <path>, --ez check true, --ez start true.
 * Play starts the renderer saved last (GPU at first); the setup screen also offers the software renderer (SoftDrv) and the GPU renderer
 * explicitly (adb: --es renderer soft|gpu), a reset of the game's controls and settings to the defaults, and the dedicated server's console ("Dedicated server...": ServerSettingsActivity, profiles;
 * it starts EngineActivity in server mode. adb: am start -n org.realgamers.khg/.EngineActivity --es mode server [--es profile <name>]).
 */
public class MainActivity extends Activity {
    static final String TAG = "UEDATA";
    EditText path; TextView status;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        LaunchState.installCrashHandler(this);
        Intent in = getIntent();
        final boolean asked = in.getBooleanExtra("setup", false) || "true".equals(in.getStringExtra("setup")) || in.hasExtra("data") || in.hasExtra("check") || in.hasExtra("start");
        if (asked) { showSetup(null, null); return; }
        new Thread(() -> {                                                        // the data check reads ~2000 file sizes: off the UI thread
            final String[] why = reasonForSetup();
            runOnUiThread(() -> { if (isFinishing() || isDestroyed()) return; if (why == null) play(false, null); else showSetup(why[0], why[1]); });
        }, "ue-launch-check").start();
    }

    /** Null when the game can start at once, else {reason, details} for the setup screen. */
    String[] reasonForSetup() {
        String problem = LaunchState.pendingProblem(this);
        if (problem != null) { int nl = problem.indexOf("\n\n"); return new String[] { nl < 0 ? problem.trim() : problem.substring(0, nl), nl < 0 ? "" : problem.substring(nl + 2) }; }
        if (!LaunchState.setupDone(this)) return new String[] { "Welcome! Set the folder that holds your Klingon Honor Guard data (made on a PC from your own copy of the game: see the README), then press Play.", null };
        File root = GameLayout.dataRoot(this);
        DataCheck r = DataCheck.run(this, root);
        if (!r.dataRootExists) return new String[] { "The game data folder " + root + " was not found.", null };
        if (!r.accessOk) return new String[] { "The app no longer has \"All files access\", which it needs to read " + root + ".", null };
        if (!r.missing.isEmpty() && !dataState(root, r).equals(LaunchState.acceptedData(this))) return new String[] { "Some game files are missing from " + root + ".", null };
        Log.i(TAG, "starting the game: " + r.summary());
        return null;
    }

    /** What the player accepted by pressing Play: the folder and which files were missing then. */
    static String dataState(File root, DataCheck r) { return root.getAbsolutePath() + "|" + r.missing.size() + "|" + r.missing.hashCode(); }

    /** Starts the game (renderer gpu | soft, or null: the one saved last, which the game's menu can change) and leaves the launcher:
     *  quitting the game closes the app. */
    void play(boolean fromSetup, String renderer) {
        if (fromSetup) {
            File root = new File(path.getText().toString().trim()); GameLayout.setDataRoot(this, root.getPath());
            DataCheck r = DataCheck.run(this, root); LaunchState.accepted(this, dataState(root, r));
        }
        Intent i = new Intent(this, GameActivity.class);
        if (getIntent().getStringExtra("map") != null) i.putExtra("map", getIntent().getStringExtra("map"));
        if (renderer == null) renderer = getIntent().getStringExtra("renderer");
        if (renderer != null) i.putExtra("renderer", renderer);
        startActivity(i); overridePendingTransition(0, 0); finish();
    }

    void showSetup(String reason, String details) {
        LinearLayout root = new LinearLayout(this); root.setOrientation(LinearLayout.VERTICAL); root.setPadding(24, 24, 24, 24);
        TextView title = new TextView(this); title.setText(getString(R.string.app_name)); title.setTextSize(22); root.addView(title);
        if (reason != null) {
            TextView r = new TextView(this); r.setText(reason); r.setTextSize(16); r.setTextColor(0xFFFFD83A); r.setPadding(0, 12, 0, 12); root.addView(r);
        }
        TextView help = new TextView(this); help.setText("Copy the Klingon Honor Guard data folder made on your PC from your own game (System, Maps, Textures, Sounds, Videos, Music, SystemLocalized and Help) to the device and set its location: KlingonHonorGuard-Android-Data.sh in the Linux release or \"Klingon Honor Guard Android Data.bat\" in the Windows release makes it (README-Android.txt). The app brings the 227k engine for Android."); root.addView(help);
        path = new EditText(this); path.setSingleLine(true); path.setText(GameLayout.dataRoot(this).getPath()); root.addView(path);
        root.addView(button("Choose folder...", v -> browse())); // the folders of the device's storage
        root.addView(button("Grant \"All files access\"", v -> grantAccess()));
        root.addView(button("Save location and check data", v -> check()));
        root.addView(button("Play", v -> play(true, null)));
        root.addView(button("Play (software renderer)", v -> play(true, "soft")));
        root.addView(button("Play (GPU renderer)", v -> play(true, "gpu")));
        root.addView(button("Reset controls and settings to defaults", v -> askReset()));
        // a dedicated server on this device: its console (profiles, maps, mutators, mods, settings), then its own screen with the log
        root.addView(button("Dedicated server...", v -> startServer()));
        status = new TextView(this); status.setTextSize(12); status.setTypeface(android.graphics.Typeface.MONOSPACE); status.setTextIsSelectable(true); root.addView(status);
        ScrollView sv = new ScrollView(this); sv.addView(root); setContentView(sv);   // one scrolling page: the details stay reachable on small screens
        if (details != null && !details.trim().isEmpty()) status.setText(details.trim() + "\n\n");
        Intent in = getIntent();                                                  // headless driving over adb: --es data <path> --ez check true --ez start true
        if (in.getStringExtra("data") != null) { path.setText(in.getStringExtra("data")); GameLayout.setDataRoot(this, in.getStringExtra("data")); }
        if (in.getBooleanExtra("start", false)) play(true, null);
        else check();                                                             // show the data folder's state right away
    }

    /** A way out of settings the game cannot be played with (the gamepad turned off, unusable controls, video settings). */
    void askReset() {
        new android.app.AlertDialog.Builder(this).setTitle("Reset controls and settings?")
            .setMessage("Puts all of the game's settings back to their defaults at the next start: touch, gamepad, keyboard and mouse controls, video, sound, the renderer, the player's name and game options.\n\n"
                + "Saved games, the data folder and dedicated server profiles are kept.")
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Reset", (d, w) -> {
                String why = EngineActivity.resetSettings(this, new File(path.getText().toString().trim()));
                String m = why == null ? "Controls and settings reset: the next start uses the defaults." : why;
                say(m); Toast.makeText(this, m, Toast.LENGTH_LONG).show();
            }).show();
    }

    /** Opens the dedicated server's console (ServerSettingsActivity); the launcher stays below it. */
    void startServer() {
        String p = path.getText().toString().trim(); GameLayout.setDataRoot(this, p);
        startActivity(new Intent(this, ServerSettingsActivity.class));
    }

    // ---- the data folder: a folder browser (FolderBrowser) over the device's storage ----

    boolean browseWhenBack;
    boolean hasAccess() {
        return Build.VERSION.SDK_INT >= 30 ? android.os.Environment.isExternalStorageManager()
            : checkSelfPermission(android.Manifest.permission.READ_EXTERNAL_STORAGE) == android.content.pm.PackageManager.PERMISSION_GRANTED;
    }
    static boolean hasDir(File f, String name) { File[] l = f.listFiles(); if (l != null) for (File x : l) if (x.isDirectory() && x.getName().equalsIgnoreCase(name)) return true; return false; }

    void browse() {
        if (!hasAccess()) { browseWhenBack = true; say("Browsing needs \"All files access\": grant it, then the folders come up."); grantAccess(); return; }
        new FolderBrowser(this, "holding System, Maps, Textures and Sounds (the data folder made from your Klingon Honor Guard).", f -> hasDir(f, "System") && hasDir(f, "Maps"), folder -> {
            File up = folder.getParentFile();                                 // a System folder chosen: use the folder holding it
            if (folder.getName().equalsIgnoreCase("System") && up != null && !hasDir(folder, "System")) folder = up;
            path.setText(folder.getAbsolutePath());
            check();                                                          // saves the location and shows what is in it
        }).show(new File(path.getText().toString().trim()));
    }

    Button button(String t, View.OnClickListener l) { Button b = new Button(this); b.setText(t); b.setOnClickListener(l); return b; }
    void say(String s) { Log.i(TAG, s); runOnUiThread(() -> status.append(s + "\n")); }

    @Override protected void onResume() { super.onResume(); if (status != null && accessAsked) { accessAsked = false; check(); if (browseWhenBack && hasAccess()) { browseWhenBack = false; browse(); } } }   // back from the permission screen
    boolean accessAsked;

    void grantAccess() {
        accessAsked = true;
        if (Build.VERSION.SDK_INT >= 30) {
            Intent i = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:" + getPackageName()));
            try { startActivity(i); } catch (Exception e) { startActivity(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)); }
        } else requestPermissions(new String[]{android.Manifest.permission.READ_EXTERNAL_STORAGE, android.Manifest.permission.WRITE_EXTERNAL_STORAGE}, 1);
    }

    void check() {
        String p = path.getText().toString().trim(); GameLayout.setDataRoot(this, p);
        say("data folder: " + p);
        new Thread(() -> {
            File root = new File(p); DataCheck r = DataCheck.run(this, root);
            say(r.summary());
            for (int i = 0; i < Math.min(15, r.missing.size()); i++) say("  missing: " + r.missing.get(i));
            for (int i = 0; i < Math.min(5, r.sizeDiffers.size()); i++) say("  size differs: " + r.sizeDiffers.get(i));
            say(r.required() ? (r.wrongSize > 0 ? "READY, but some files differ from 227k (is the 227k patch applied?)." : "READY: all expected files are present.") : "NOT READY.");
        }).start();
    }
}
