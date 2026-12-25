package org.realgamers.khg;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.os.Bundle;
import android.system.Os;
import android.util.Log;
import android.view.InputDevice;
import android.view.PointerIcon;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import java.io.File;
import java.io.FileOutputStream;
import java.io.RandomAccessFile;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.MappedByteBuffer;
import java.nio.channels.FileChannel;
import org.nabrepumped.NabGpu;
import org.nabrepumped.NabGpuRestart;

/**
 * The game screen. Starts the engine (EngineActivity) and shows its frames. GPU renderer: NabGpuDrv writes a command stream into
 * shared memory the executor hands it (no file: frames/gpu.shm.sock) and the GLES 3 executor (libnabgpu.so, org.nabrepumped.NabGpu) replays it on this SurfaceView. Software renderer
 * (SoftDrv): each finished frame goes into files/frames/fb.shm (header + RGBA pixels, layout in src/native/common/NabFrameSink.h), which
 * this activity maps, copies into a Bitmap and draws letter-boxed on the SurfaceView (NAB's presenter). Input: controllers and the on-screen pad go to
 * files/input/pad.txt (the shim's virtual SDL joystick), keyboard and mouse to files/input/events.log, menu touches to files/input/touch.log.
 * Extras: size, map, data, seconds, reset_ini, nosound (as EngineActivity).
 */
public class GameActivity extends EngineActivity implements SurfaceHolder.Callback {
    static final String DTAG = "UEDISP";
    static final int HEADER = 4096;
    SurfaceView view; volatile boolean running;
    Thread presenter; boolean gpu = true;
    InputBridge input; int mouseButtons, lastMx = -1, lastMy = -1; boolean pointerCaptured, mouseSeen;

    // ---- Input: Android controller state -> files/input/pad.txt, read by the shim's virtual SDL joystick (NAB_PAD_FILE) ----
    // File format: "lx ly rx ry lt rt buttons" (sticks -1..1 with up = +1, triggers 0..1, buttons = bit mask in the order below).
    static final int B_A = 0, B_B = 1, B_X = 2, B_Y = 3, B_BACK = 4, B_GUIDE = 5, B_START = 6, B_LS = 7, B_RS = 8, B_LB = 9, B_RB = 10, B_UP = 11, B_DOWN = 12, B_LEFT = 13, B_RIGHT = 14;
    final float[] axis = new float[6]; int buttons, hatBits; boolean l2Key, r2Key;
    File padFile, padTmp;
    // touch overlay state (merged with the physical pad: larger stick deflection wins, triggers and buttons are OR-ed)
    final float[] tAxis = new float[6]; int tButtons; TouchControls touch;

    static int bitFor(int keyCode) {
        switch (keyCode) {
            case KeyEvent.KEYCODE_BUTTON_A: return B_A; case KeyEvent.KEYCODE_BUTTON_B: return B_B; case KeyEvent.KEYCODE_BUTTON_X: return B_X; case KeyEvent.KEYCODE_BUTTON_Y: return B_Y;
            case KeyEvent.KEYCODE_BUTTON_SELECT: return B_BACK; case KeyEvent.KEYCODE_BUTTON_MODE: return B_GUIDE; case KeyEvent.KEYCODE_BUTTON_START: return B_START;
            case KeyEvent.KEYCODE_BUTTON_THUMBL: return B_LS; case KeyEvent.KEYCODE_BUTTON_THUMBR: return B_RS;
            case KeyEvent.KEYCODE_BUTTON_L1: return B_LB; case KeyEvent.KEYCODE_BUTTON_R1: return B_RB;
            case KeyEvent.KEYCODE_DPAD_UP: return B_UP; case KeyEvent.KEYCODE_DPAD_DOWN: return B_DOWN; case KeyEvent.KEYCODE_DPAD_LEFT: return B_LEFT; case KeyEvent.KEYCODE_DPAD_RIGHT: return B_RIGHT;
            default: return -1;
        }
    }

    static float pick(float a, float b) { return Math.abs(a) >= Math.abs(b) ? a : b; }

    void onTouchState(float lx, float ly, float rx, float ry, float lt, float rt, int mask) {
        synchronized (this) { tAxis[0] = lx; tAxis[1] = ly; tAxis[2] = rx; tAxis[3] = ry; tAxis[4] = lt; tAxis[5] = rt; tButtons = mask; }
        writePad();
    }

    /** A physical controller was used: hide the on-screen controls (the first touch brings them back). */
    void padUsed() { if (touch != null) touch.setShown(false); }

    static boolean hasPhysicalPad() {
        for (int id : InputDevice.getDeviceIds()) { InputDevice d = InputDevice.getDevice(id); if (d != null && (d.getSources() & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD) return true; }
        return false;
    }

    synchronized void writePad() {
        if (padFile == null) return;
        int b = buttons | hatBits | tButtons; float lt = Math.max(Math.max(axis[4], l2Key ? 1f : 0f), tAxis[4]), rt = Math.max(Math.max(axis[5], r2Key ? 1f : 0f), tAxis[5]);
        String t = String.format(java.util.Locale.US, "%.3f %.3f %.3f %.3f %.3f %.3f %d\n", pick(axis[0], tAxis[0]), pick(axis[1], tAxis[1]), pick(axis[2], tAxis[2]), pick(axis[3], tAxis[3]), lt, rt, b);
        Log.i("UEINPUT", "pad " + t.trim());
        try (FileOutputStream o = new FileOutputStream(padTmp)) { o.write(t.getBytes()); padTmp.renameTo(padFile); } catch (Exception e) { Log.w(DTAG, "pad write failed", e); }
    }

    // ---- Physical keyboard and mouse -> files/input/events.log (see InputBridge) ----
    /** A real keyboard key, as opposed to a controller button or an injected D-pad key (adb input keyevent): those stay on the pad path. */
    static boolean isKeyboard(KeyEvent e) {
        final int code = e.getKeyCode();
        if (KeyEvent.isGamepadButton(code)) return false;
        InputDevice d = e.getDevice();
        if (d != null && (d.getSources() & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD) return false;
        final boolean alphabetic = d != null && d.getKeyboardType() == InputDevice.KEYBOARD_TYPE_ALPHABETIC;
        final boolean dpad = code == KeyEvent.KEYCODE_DPAD_UP || code == KeyEvent.KEYCODE_DPAD_DOWN || code == KeyEvent.KEYCODE_DPAD_LEFT || code == KeyEvent.KEYCODE_DPAD_RIGHT || code == KeyEvent.KEYCODE_DPAD_CENTER;
        return alphabetic || (!dpad && SdlKeys.map(code) != null && (d == null || d.isVirtual()));
    }

    boolean handleKey(KeyEvent e) {
        final int[] m = SdlKeys.map(e.getKeyCode()); if (m == null) return false;
        final boolean down = e.getAction() == KeyEvent.ACTION_DOWN; final int mod = SdlKeys.mods(e.getMetaState());
        input.key(down, m[0], m[1], mod, down && e.getRepeatCount() > 0 ? 1 : 0);
        if (down) {                                                                   // SDL sends text input after a printable key goes down
            final int u = e.getUnicodeChar();
            if ((u & KeyCharacterMap.COMBINING_ACCENT) == 0 && u >= 32 && u != 127 && (mod & (0x00C0 | 0x0300 | 0x0C00)) == 0) input.text(new String(Character.toChars(u)));
        }
        if (!touch.keyboardUp()) padUsed();             // (the on-screen controls opened the system's keyboard: they stay)
        return true;
    }

    static boolean isMouse(MotionEvent e) {
        return (e.getSource() & InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE || (e.getSource() & InputDevice.SOURCE_MOUSE_RELATIVE) == InputDevice.SOURCE_MOUSE_RELATIVE
            || e.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE;
    }

    /** Menus: absolute pointer position. Play: relative motion (needs pointer capture, which updateCapture() manages). Buttons and the wheel either way. */
    boolean handleMouse(MotionEvent e) {
        mouseSeen = true; padUsed();
        if ((e.getSource() & InputDevice.SOURCE_MOUSE_RELATIVE) == InputDevice.SOURCE_MOUSE_RELATIVE) input.relative(e.getX(), e.getY());
        else if (touch.inMenu()) {
            final int[] g = touch.mapToGame(e.getX(), e.getY());
            if (g != null && (g[0] != lastMx || g[1] != lastMy)) { lastMx = g[0]; lastMy = g[1]; input.absolute(g[0], g[1]); }
        }
        final int act = e.getActionMasked(); int bs = e.getButtonState();
        if (act == MotionEvent.ACTION_DOWN && bs == 0) bs = MotionEvent.BUTTON_PRIMARY;              // injected taps (adb) carry no button state; a real mouse reports it with the press
        else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) bs = 0;
        final int changed = bs ^ mouseButtons;
        final int[][] map = { { MotionEvent.BUTTON_PRIMARY, 1 }, { MotionEvent.BUTTON_TERTIARY, 2 }, { MotionEvent.BUTTON_SECONDARY, 3 }, { MotionEvent.BUTTON_BACK, 4 }, { MotionEvent.BUTTON_FORWARD, 5 } };
        for (int[] b : map) if ((changed & b[0]) != 0) input.button(b[1], (bs & b[0]) != 0);
        mouseButtons = bs;
        if (act == MotionEvent.ACTION_SCROLL) { final float v = e.getAxisValue(MotionEvent.AXIS_VSCROLL); if (v != 0f) input.wheel(v > 0f ? 1 : -1); }
        updateCapture();
        return true;
    }

    /** Captured (relative) pointer during play when a mouse is in use; released in menus, where the engine wants absolute positions. */
    void updateCapture() {
        if (view == null || touch == null) return;
        final boolean want = mouseSeen && !touch.inMenu() && hasWindowFocus();
        if (want == pointerCaptured) return;
        if (want) view.requestPointerCapture(); else view.releasePointerCapture();
        pointerCaptured = want;
    }
    @Override public void onWindowFocusChanged(boolean focus) { super.onWindowFocusChanged(focus); if (focus) updateCapture(); else pointerCaptured = false; }
    @Override public void onPointerCaptureChanged(boolean has) { super.onPointerCaptureChanged(has); pointerCaptured = has; Log.i("UEINPUT", "pointer capture " + (has ? "on" : "off")); }
    @Override public boolean dispatchTouchEvent(MotionEvent e) { if (e.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE) return handleMouse(e); return super.dispatchTouchEvent(e); }

    @Override public boolean dispatchKeyEvent(KeyEvent e) {
        int code = e.getKeyCode(), down = e.getAction() == KeyEvent.ACTION_DOWN ? 1 : 0;
        Log.i("UEINPUT", "key " + KeyEvent.keyCodeToString(code) + (down == 1 ? " down" : " up") + " source=0x" + Integer.toHexString(e.getSource()));
        if (code == KeyEvent.KEYCODE_BACK && (e.getSource() & InputDevice.SOURCE_GAMEPAD) == 0) return super.dispatchKeyEvent(e);     // system Back leaves the game
        if (isKeyboard(e) && handleKey(e)) return true;
        if ((e.getSource() & (InputDevice.SOURCE_GAMEPAD | InputDevice.SOURCE_JOYSTICK | InputDevice.SOURCE_DPAD)) != 0) padUsed();
        int bit = bitFor(code);
        if (bit >= 0) { synchronized (this) { if (down == 1) buttons |= 1 << bit; else buttons &= ~(1 << bit); } writePad(); return true; }
        if (code == KeyEvent.KEYCODE_BUTTON_L2) { l2Key = down == 1; writePad(); return true; }
        if (code == KeyEvent.KEYCODE_BUTTON_R2) { r2Key = down == 1; writePad(); return true; }
        return super.dispatchKeyEvent(e);
    }

    static float dz(float v) { return Math.abs(v) < 0.08f ? 0f : v; }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent e) {
        if (isMouse(e)) return handleMouse(e);
        if ((e.getSource() & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK && e.getAction() == MotionEvent.ACTION_MOVE) {
            synchronized (this) {
                axis[0] = dz(e.getAxisValue(MotionEvent.AXIS_X)); axis[1] = -dz(e.getAxisValue(MotionEvent.AXIS_Y));
                float rx = e.getAxisValue(MotionEvent.AXIS_Z), ry = e.getAxisValue(MotionEvent.AXIS_RZ);
                if (rx == 0f && ry == 0f) { rx = e.getAxisValue(MotionEvent.AXIS_RX); ry = e.getAxisValue(MotionEvent.AXIS_RY); }
                axis[2] = dz(rx); axis[3] = -dz(ry);
                axis[4] = Math.max(e.getAxisValue(MotionEvent.AXIS_LTRIGGER), e.getAxisValue(MotionEvent.AXIS_BRAKE));
                axis[5] = Math.max(e.getAxisValue(MotionEvent.AXIS_RTRIGGER), e.getAxisValue(MotionEvent.AXIS_GAS));
                float hx = e.getAxisValue(MotionEvent.AXIS_HAT_X), hy = e.getAxisValue(MotionEvent.AXIS_HAT_Y);
                hatBits = (hy < -0.5f ? 1 << B_UP : 0) | (hy > 0.5f ? 1 << B_DOWN : 0) | (hx < -0.5f ? 1 << B_LEFT : 0) | (hx > 0.5f ? 1 << B_RIGHT : 0);
            }
            if (axis[0] != 0f || axis[1] != 0f || axis[2] != 0f || axis[3] != 0f || axis[4] > 0.3f || axis[5] > 0.3f) padUsed();
            writePad(); return true;
        }
        return super.dispatchGenericMotionEvent(e);
    }

    @Override protected void onCreate(Bundle b) {
        final String chosen = chosenDevice(this, getIntent());
        gpu = !SOFT_DEVICE.equals(chosen);                                  // the presenter for the renderer EngineActivity will start
        if (gpu && !NabGpu.use(chosen)) NabGpuRestart.restart(this, getIntent());     // the other GPU renderer's executor: a new process
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_FULLSCREEN);
        File dir = new File(getFilesDir(), "input"); dir.mkdirs(); padFile = new File(dir, "pad.txt"); padTmp = new File(dir, "pad.tmp"); writePad();
        super.onCreate(b);                                                           // starts the engine process
        view = new SurfaceView(this); view.getHolder().addCallback(this);
        FrameLayout root = new FrameLayout(this); root.addView(view);
        touch = new TouchControls(this, this::onTouchState, !hasPhysicalPad(), new File(getFilesDir(), "input/menu.txt"), new File(getFilesDir(), "input/touch.log")); root.addView(touch);
        input = new InputBridge(new File(getFilesDir(), "input/events.log")); touch.setMenuListener(m -> runOnUiThread(this::updateCapture));
        touch.setKeyListener((sc, k, down) -> input.key(down, sc, k, 0, 0));
        view.setFocusable(true); view.setFocusableInTouchMode(true); view.requestFocus(); view.setOnCapturedPointerListener((v, ev) -> handleMouse(ev));
        root.setPointerIcon(PointerIcon.getSystemIcon(this, PointerIcon.TYPE_NULL));            // the game draws its own pointer
        setContentView(root);
        view.setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
    }

    /** Leaving the game screen (Home, task switch, another app, screen off) keeps the session: the menu opens, which pauses a single-player
     *  game, and a network game stays connected and in step. Sound is muted meanwhile. Back still quits (onBackPressed). */
    @Override protected void onStop() {
        super.onStop();
        if (isFinishing() || isChangingConfigurations()) return;
        background = true; LaunchState.sessionInBackground(this, true); if (audio != null) audio.setMuted(true);
        synchronized (this) { java.util.Arrays.fill(axis, 0f); java.util.Arrays.fill(tAxis, 0f); buttons = hatBits = tButtons = 0; l2Key = r2Key = false; }
        writePad();                                                                   // no button stays held: its release may never arrive
        if (input != null && inPlay()) { input.key(true, 41, 27, 0, 0); input.key(false, 41, 27, 0, 0); log("in the background: opening the menu"); }   // Escape
    }
    @Override protected void onStart() {
        super.onStart();
        if (!background) return;
        background = false; gpuWaitingSeconds = 0; LaunchState.sessionInBackground(this, false); if (audio != null) audio.setMuted(false);
    }
    @Override public void onBackPressed() { finish(); }                               // Android 12+ would only move a root activity to the back

    /** The engine is in play (the shim's menu file says "0"): not in a menu or the console, and not still starting up (no file yet). */
    boolean inPlay() {
        try (RandomAccessFile f = new RandomAccessFile(new File(getFilesDir(), "input/menu.txt"), "r")) { return f.length() > 0 && f.readByte() == '0'; } catch (Exception e) { return false; }
    }

    @Override public void surfaceCreated(SurfaceHolder h) {
        running = true;
        if (gpu) {                                                                    // a native EGL thread replays the engine's command stream on this surface
            NabGpu.nativeStart(h.getSurface(), new File(getFilesDir(), "frames/gpu.shm").getPath());
            presenter = new Thread(this::followGpuFrameSize, "ue-gpu-size"); presenter.start();
            return;
        }
        presenter = new Thread(() -> present(h), "ue-present"); presenter.start();
    }
    @Override public void surfaceChanged(SurfaceHolder h, int f, int w, int hh) { }
    @Override public void surfaceDestroyed(SurfaceHolder h) { running = false; if (gpu) NabGpu.nativeStop(); if (presenter != null) try { presenter.join(500); } catch (InterruptedException e) { } }

    static long inodeOf(File f) { try { return Os.stat(f.getPath()).st_ino; } catch (Exception e) { return -1; } }

    /** Software path (as NAB's): map files/frames/fb.shm, and draw every new frame (the counter at byte 20 changes) scaled to the screen,
     *  letter-boxed, on a hardware canvas. The engine recreates the file at a new start: then it is mapped again. */
    void present(SurfaceHolder holder) {
        File fb = new File(getFilesDir(), "frames/fb.shm");
        try {
            while (running) {
                while (running && !(fb.exists() && fb.length() > HEADER)) Thread.sleep(50);
                if (!running) return;
                long ino = inodeOf(fb);
                try (RandomAccessFile raf = new RandomAccessFile(fb, "r"); FileChannel ch = raf.getChannel()) {
                    MappedByteBuffer m = ch.map(FileChannel.MapMode.READ_ONLY, 0, ch.size()); m.order(ByteOrder.LITTLE_ENDIAN);
                    while (running && m.getInt(0) != 0x4642414E) Thread.sleep(20);
                    Bitmap bmp = null; int bw = 0, bh = 0, last = 0, shown = 0, nullLocks = 0; long t0 = System.nanoTime();
                    Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG); Rect dst = new Rect(); boolean hw = true;
                    while (running) {
                        int frame = m.getInt(20);
                        if (System.nanoTime() - t0 >= 1_000_000_000L) {
                            Log.i(DTAG, String.format("shown %d in the last second (engine frame %d, null locks %d, %dx%d)", shown, frame, nullLocks, bw, bh)); shown = 0; nullLocks = 0; t0 = System.nanoTime();
                            if (inodeOf(fb) != ino) { Log.i(DTAG, "frame file replaced: remapping"); break; }
                        }
                        if (frame == last) { Thread.sleep(1); continue; }
                        int w = m.getInt(8), h = m.getInt(12);
                        if (w <= 0 || h <= 0) continue;
                        if (bmp == null || w != bw || h != bh) { bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); bw = w; bh = h; if (touch != null) touch.setFrameSize(w, h); }
                        ByteBuffer px = m.duplicate(); px.position(HEADER); px.limit(HEADER + w * h * 4);
                        bmp.copyPixelsFromBuffer(px.slice()); last = frame;
                        // a hardware canvas: the scaling to the screen runs on the GPU (a software canvas managed ~22 frames a second for
                        // 1152x720 onto 2560x1600 on the tablet); the software one only where a hardware canvas cannot be had
                        Canvas c = null;
                        if (hw) try { c = holder.lockHardwareCanvas(); } catch (Exception e) { hw = false; Log.w(DTAG, "no hardware canvas: " + e); }
                        if (!hw) c = holder.lockCanvas();
                        if (c == null) { nullLocks++; continue; }
                        int cw = c.getWidth(), ch2 = c.getHeight(); float sc = Math.min(cw / (float) w, ch2 / (float) h);
                        int dw = (int) (w * sc), dh = (int) (h * sc); dst.set((cw - dw) / 2, (ch2 - dh) / 2, (cw + dw) / 2, (ch2 + dh) / 2);
                        c.drawColor(0xFF000000); c.drawBitmap(bmp, null, dst, paint); holder.unlockCanvasAndPost(c);
                        shown++;
                    }
                }
            }
        } catch (Exception e) {
            Log.e(DTAG, "presenter failed", e);
            if (running) { LaunchState.problem(this, "The game's picture could not be shown: " + e, Log.getStackTraceString(e)); stopping = true; Process p = engine; if (p != null) p.destroy(); toSetup(); }
        }
    }

    /** GPU path: the engine's frame size (from the command stream's header, through the executor: the stream is in memory) for the touch
     *  mapping; it changes when the player picks another resolution in the menu. */
    void followGpuFrameSize() {
        try {
            while (running) {
                final int st = NabGpu.nativeState();
                if (st < 0) {                                                         // the screen side of the GPU renderer could not start: nothing will ever show
                    LaunchState.problem(this, "The GPU renderer could not start on this device (" + (st == -1 ? "no suitable OpenGL ES 3 configuration" : st == -2 ? "EGL setup failed" : "the renderer's shaders or command stream failed") + ").",
                        "Try Play (software renderer). The details are in the device log (adb logcat -s NABGPU).");
                    stopping = true; Process p = engine; if (p != null) p.destroy(); toSetup(); return;
                }
                final long size = NabGpu.nativeFrameSize(); final int w = (int) (size >>> 32), h = (int) size;
                if (w > 0 && h > 0 && touch != null) touch.setFrameSize(w, h);
                Thread.sleep(250);
            }
        } catch (Exception e) { Log.w(DTAG, "frame size watcher stopped: " + e); }
    }
}
