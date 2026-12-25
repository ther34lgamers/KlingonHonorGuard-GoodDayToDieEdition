package org.realgamers.khg;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.SparseIntArray;
import java.io.File;
import java.io.FileOutputStream;
import java.io.RandomAccessFile;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;

/**
 * On-screen gamepad for touch devices. Two floating sticks (left half: move, right half: look) and buttons that mirror the pad's default bindings
 * (A jump, B duck, X use the selected item, Y next item, LB/RB previous/next weapon, LT alt-fire, RT fire, Back scores, Start menu; bindings in
 * EngineActivity.padBindings). It reports the same state a physical pad would; GameActivity merges it into files/input/pad.txt. It stays invisible (but keeps listening) while a physical controller is
 * in use, and appears at the first touch. In menus: touches go to the game as the mouse (Klingons.KhgMenuTouch works its menus with them), with keys
 * for the arrows, Enter (OK) and Escape (BACK) and the system's keyboard (KEYS); the keys work whatever the pad settings are.
 */
final class TouchControls extends View {
    interface Listener { void onTouchState(float lx, float ly, float rx, float ry, float lt, float rt, int buttons); }
    /** A key of the menu layout (SDL scancode and key code). */
    interface KeyListener { void onMenuKey(int scancode, int key, boolean down); }

    private static final int B_A = 0, B_B = 1, B_X = 2, B_Y = 3, B_BACK = 4, B_START = 6, B_LB = 9, B_RB = 10;
    private static final int KIND_BUTTON = 0, KIND_LT = 1, KIND_RT = 2, KIND_KEY = 3, KIND_KEYBOARD = 4;

    private static final class Btn {
        final String label; final int kind, bit; int key; float cx, cy, r; boolean down; long downAt; int pressSeq;
        Btn(String label, int kind, int bit) { this.label = label; this.kind = kind; this.bit = bit; }
        Btn(String label, int scancode, int key, boolean menuKey) { this(label, KIND_KEY, scancode); this.key = key; }
        boolean menuOnly() { return kind == KIND_KEY || kind == KIND_KEYBOARD; }
    }

    private static final int SC = 0x40000000;                           // SDL: a key code made of the scancode
    private final Listener listener;
    private final Btn[] btns = {
        new Btn("FIRE", KIND_RT, 0), new Btn("ALT", KIND_LT, 0), new Btn("JUMP", KIND_BUTTON, B_A), new Btn("DUCK", KIND_BUTTON, B_B),
        new Btn("USE", KIND_BUTTON, B_X), new Btn("ITEM", KIND_BUTTON, B_Y), new Btn("<", KIND_BUTTON, B_LB), new Btn(">", KIND_BUTTON, B_RB),
        new Btn("SCORE", KIND_BUTTON, B_BACK), new Btn("MENU", KIND_BUTTON, B_START),
        new Btn("\u25B2", 82, SC | 82, true), new Btn("\u25BC", 81, SC | 81, true), new Btn("\u25C0", 80, SC | 80, true), new Btn("\u25B6", 79, SC | 79, true),
        new Btn("OK", 40, 13, true), new Btn("BACK", 41, 27, true), new Btn("KEYS", KIND_KEYBOARD, 0),
    };
    private final SparseIntArray role = new SparseIntArray();           // pointer id -> ROLE_LEFT, ROLE_RIGHT or 100 + button index
    private static final int ROLE_LEFT = 1, ROLE_RIGHT = 2;
    private float lbx, lby, lx, ly, rbx, rby, rx, ry;                   // floating stick base and current touch point
    private boolean leftOn, rightOn;
    private final float dp, leftRadius, rightRadius;
    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG), text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private boolean shown;
    private float oLx, oLy, oRx, oRy, oLt, oRt; private int oBtn = -1;
    // Menu mode (the engine has released the mouse: a menu or the console is up): touches become mouse events at game-window coordinates.
    private static final int ROLE_MOUSE = 3;
    private final File menuFile, touchFile; private FileOutputStream touchOut; private boolean menuMode; private int mouseId = -1;
    private volatile int frameW = 800, frameH = 450;
    private final Runnable pollMenu = new Runnable() { @Override public void run() { refreshMenuMode(); postDelayed(this, 200); } };

    TouchControls(Context c, Listener l, boolean showAtStart, File menuFile, File touchFile) {
        super(c); listener = l; shown = showAtStart; this.menuFile = menuFile; this.touchFile = touchFile; dp = c.getResources().getDisplayMetrics().density;
        leftRadius = 70 * dp; rightRadius = 55 * dp;
        line.setStyle(Paint.Style.STROKE); line.setStrokeWidth(2 * dp); text.setTextAlign(Paint.Align.CENTER);
        setClickable(true);
        setDefaultFocusHighlightEnabled(false);          // (no frame round the picture once it has had the focus for the system's keyboard)
    }

    /** Size of the engine's frame (the game window), for mapping screen touches to window pixels. */
    void setFrameSize(int w, int h) { frameW = w; frameH = h; }

    @Override protected void onAttachedToWindow() { super.onAttachedToWindow(); post(pollMenu); }
    @Override protected void onDetachedFromWindow() { removeCallbacks(pollMenu); super.onDetachedFromWindow(); }

    private void refreshMenuMode() {
        if (mouseId >= 0) return;                         // a touch is dragging in a menu (the engine captures the mouse then): keep the menu layout
        boolean m = false;
        try (RandomAccessFile f = new RandomAccessFile(menuFile, "r")) { m = f.length() > 0 && f.readByte() == '1'; } catch (Exception e) { /* no file yet: not in a menu */ }
        if (m != menuMode) { menuMode = m; placeMenuButton(); if (m) { leftOn = rightOn = false; } for (Btn b : btns) if (b.menuOnly() != m) { if (b.kind == KIND_KEY && b.down) sendKey(b, false); b.down = false; } if (!m) hideKeyboard(); invalidate(); report(); if (menuListener != null) menuListener.onMenuMode(m); }
    }

    /** Screen coordinates -> pixels of the engine's window (the frame is letterboxed on the screen); null before the first layout. */
    int[] mapToGame(float sx, float sy) {
        int w = getWidth(), h = getHeight(), fw = frameW, fh = frameH; if (w <= 0 || h <= 0 || fw <= 0 || fh <= 0) return null;
        float scale = Math.min(w / (float) fw, h / (float) fh), ox = (w - fw * scale) / 2f, oy = (h - fh * scale) / 2f;
        return new int[] { Math.max(0, Math.min(fw - 1, Math.round((sx - ox) / scale))), Math.max(0, Math.min(fh - 1, Math.round((sy - oy) / scale))) };
    }

    boolean inMenu() { return menuMode; }
    interface MenuListener { void onMenuMode(boolean menu); }
    private MenuListener menuListener;
    void setMenuListener(MenuListener l) { menuListener = l; }
    private KeyListener keyListener;
    void setKeyListener(KeyListener l) { keyListener = l; }
    private void sendKey(Btn b, boolean down) { if (keyListener != null) keyListener.onMenuKey(b.bit, b.key, down); }

    // A held arrow repeats (the game's menus take presses only)
    private final Runnable repeatKeys = new Runnable() { @Override public void run() {
        boolean any = false;
        for (Btn b : btns) if (b.kind == KIND_KEY && b.down && (b.key & SC) != 0) { sendKey(b, false); sendKey(b, true); any = true; }
        if (any) postDelayed(this, 120);
    } };

    // The system's keyboard, for names, addresses and the console: its keys come as key events (GameActivity.dispatchKeyEvent)
    private boolean keyboard;                                           // asked for (the player can also close it)
    private InputMethodManager imm() { return (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE); }
    boolean keyboardUp() {
        if (android.os.Build.VERSION.SDK_INT < 30) return keyboard;
        android.view.WindowInsets in = getRootWindowInsets(); return in != null && in.isVisible(android.view.WindowInsets.Type.ime());
    }
    private void toggleKeyboard() { if (keyboardUp()) hideKeyboard(); else { keyboard = true; setFocusable(true); setFocusableInTouchMode(true); requestFocus(); imm().showSoftInput(this, 0); } }
    private void hideKeyboard() { if (!keyboard) return; keyboard = false; imm().hideSoftInputFromWindow(getWindowToken(), 0); clearFocus(); }
    @Override public boolean onCheckIsTextEditor() { return true; }
    @Override public InputConnection onCreateInputConnection(EditorInfo e) {
        e.inputType = EditorInfo.TYPE_NULL; e.imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN | EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_ACTION_NONE;
        return new BaseInputConnection(this, false);
    }

    private void sendMouse(float sx, float sy, int state) {
        int[] g = mapToGame(sx, sy); if (g == null) return; int x = g[0], y = g[1];
        try {
            if (touchOut == null) touchOut = new FileOutputStream(touchFile, true);
            touchOut.write((x + " " + y + " " + state + "\n").getBytes());
        } catch (Exception e) { touchOut = null; }
    }

    void setShown(boolean s) { if (shown != s) { shown = s; postInvalidate(); } }

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) {
        place(0, w - 100 * dp, h - 105 * dp, 50 * dp);          // fire
        place(1, w - 62 * dp, h - 225 * dp, 36 * dp);           // alt-fire
        place(2, w - 210 * dp, h - 75 * dp, 36 * dp);           // jump
        place(3, w - 300 * dp, h - 55 * dp, 28 * dp);           // duck
        place(4, w - 195 * dp, h - 180 * dp, 29 * dp);          // use
        place(5, w - 62 * dp, h - 315 * dp, 26 * dp);           // next item (Y)
        place(6, 52 * dp, 46 * dp, 28 * dp);                    // LB
        place(7, w - 52 * dp, 46 * dp, 28 * dp);                // RB
        place(8, w / 2f - 62 * dp, 32 * dp, 24 * dp);           // scores
        final float px = 59 * dp, py = h - 60 * dp, ps = 40 * dp, pr = 19 * dp;          // menus: the arrows round OK, in the menu frame's left margin
        place(10, px, py - ps, pr); place(11, px, py + ps, pr); place(12, px - ps, py, pr); place(13, px + ps, py, pr); place(14, px, py, pr);
        place(15, w - 40 * dp, h - 36 * dp, 26 * dp); place(16, w - 40 * dp, h - 100 * dp, 24 * dp);
        placeMenuButton();
    }
    /** The play buttons in play, the keys in menus. */
    private boolean active(Btn b) { return b.menuOnly() == menuMode; }
    /** MENU (Start): top centre in play; in menus BACK takes its place. */
    private void placeMenuButton() {
        final int w = getWidth(), h = getHeight();
        place(9, w / 2f + 62 * dp, 32 * dp, 24 * dp);
    }
    private void place(int i, float x, float y, float r) { btns[i].cx = x; btns[i].cy = y; btns[i].r = r; }

    @Override protected void onDraw(Canvas c) {
        if (!shown) return;
        text.setTextSize(13 * dp);
        for (Btn b : btns) {
            if (!active(b)) continue;
            fill.setColor(b.down ? 0x88FFFFFF : 0x33FFFFFF); c.drawCircle(b.cx, b.cy, b.r, fill);
            line.setColor(b.down ? 0xFFFFFFFF : 0x88FFFFFF); c.drawCircle(b.cx, b.cy, b.r, line);
            text.setColor(b.down ? 0xFF000000 : 0xCCFFFFFF); c.drawText(b.label, b.cx, b.cy + 4.5f * dp, text);
        }
        if (menuMode) return;
        stick(c, leftOn, lbx, lby, lx, ly, leftRadius, getWidth() * 0.18f, getHeight() * 0.72f);
        stick(c, rightOn, rbx, rby, rx, ry, rightRadius, getWidth() * 0.58f, getHeight() * 0.62f);
    }

    private void stick(Canvas c, boolean on, float bx, float by, float x, float y, float r, float hx, float hy) {
        if (!on) { fill.setColor(0x14FFFFFF); c.drawCircle(hx, hy, r, fill); line.setColor(0x33FFFFFF); c.drawCircle(hx, hy, r, line); return; }
        fill.setColor(0x22FFFFFF); c.drawCircle(bx, by, r, fill); line.setColor(0x66FFFFFF); c.drawCircle(bx, by, r, line);
        float dx = x - bx, dy = y - by, d = (float) Math.hypot(dx, dy); if (d > r) { dx *= r / d; dy *= r / d; }
        fill.setColor(0x77FFFFFF); c.drawCircle(bx + dx, by + dy, r * 0.42f, fill);
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        if (e.getToolType(e.getActionIndex()) == MotionEvent.TOOL_TYPE_MOUSE) return false;      // a physical mouse is handled by the activity (InputBridge)
        if (!shown) { shown = true; invalidate(); }
        int a = e.getActionMasked();
        switch (a) {
            case MotionEvent.ACTION_DOWN: case MotionEvent.ACTION_POINTER_DOWN: { int i = e.getActionIndex(); down(e.getPointerId(i), e.getX(i), e.getY(i)); break; }
            case MotionEvent.ACTION_MOVE: for (int i = 0; i < e.getPointerCount(); i++) move(e.getPointerId(i), e.getX(i), e.getY(i)); break;
            case MotionEvent.ACTION_POINTER_UP: { int i = e.getActionIndex(); up(e.getPointerId(i), e.getX(i), e.getY(i)); break; }
            case MotionEvent.ACTION_UP: case MotionEvent.ACTION_CANCEL: if (mouseId >= 0) { int i = e.getActionIndex(); sendMouse(e.getX(i), e.getY(i), 0); mouseId = -1; } releaseAll(); break;
            default: break;
        }
        report(); invalidate(); return true;
    }

    private void down(int id, float x, float y) {
        refreshMenuMode();
        for (int i = 0; i < btns.length; i++) {
            Btn b = btns[i]; if (!active(b)) continue;
            float d = (float) Math.hypot(x - b.cx, y - b.cy);
            if (d <= b.r * (b.menuOnly() ? 1.05f : 1.3f)) {
                final boolean was = b.down; b.down = true; b.downAt = SystemClock.uptimeMillis(); b.pressSeq++; role.put(id, 100 + i);
                if (b.kind == KIND_KEYBOARD && !was) toggleKeyboard();
                if (b.kind == KIND_KEY) { if (was) sendKey(b, false); sendKey(b, true); removeCallbacks(repeatKeys); if ((b.key & SC) != 0) postDelayed(repeatKeys, 400); }
                return;
            }
        }
        if (menuMode) { if (mouseId < 0) { mouseId = id; role.put(id, ROLE_MOUSE); sendMouse(x, y, 1); } return; }
        if (x < getWidth() * 0.42f) { if (!leftOn) { leftOn = true; lbx = lx = x; lby = ly = y; role.put(id, ROLE_LEFT); } }
        else if (!rightOn) { rightOn = true; rbx = rx = x; rby = ry = y; role.put(id, ROLE_RIGHT); }
    }

    private void move(int id, float x, float y) {
        int r = role.get(id, 0);
        if (r == ROLE_LEFT) { lx = x; ly = y; } else if (r == ROLE_RIGHT) { rx = x; ry = y; } else if (r == ROLE_MOUSE) sendMouse(x, y, 2);
    }

    private void up(int id, float x, float y) {
        int r = role.get(id, 0); role.delete(id);
        if (r == ROLE_MOUSE) { sendMouse(x, y, 0); mouseId = -1; }
        if (r == ROLE_LEFT) leftOn = false; else if (r == ROLE_RIGHT) rightOn = false; else if (r >= 100) release(btns[r - 100]);
    }

    /** The engine reads the buttons once a frame, so a quick tap (adb, or a light finger) could fall between two reads: a button stays down
     *  for at least MIN_HOLD_MS. */
    private static final long MIN_HOLD_MS = 100;
    private void up(Btn b) { b.down = false; if (b.kind == KIND_KEY) sendKey(b, false); }
    private void release(Btn b) {
        if (!b.down) return;
        long left = MIN_HOLD_MS - (SystemClock.uptimeMillis() - b.downAt);
        if (left <= 0) { up(b); return; }
        final int seq = b.pressSeq;
        postDelayed(() -> { if (b.pressSeq == seq && b.down) { up(b); report(); invalidate(); } }, left);
    }

    private void releaseAll() { role.clear(); leftOn = rightOn = false; for (Btn b : btns) release(b); }

    private static float clamp1(float v) { return v > 1f ? 1f : (v < -1f ? -1f : v); }

    private void report() {
        float sLx = 0, sLy = 0, sRx = 0, sRy = 0, lt = 0, rt = 0; int mask = 0;
        if (leftOn) { sLx = clamp1((lx - lbx) / leftRadius); sLy = clamp1(-(ly - lby) / leftRadius); }
        if (rightOn) { sRx = clamp1((rx - rbx) / rightRadius); sRy = clamp1(-(ry - rby) / rightRadius); }
        for (Btn b : btns) if (b.down) { if (b.kind == KIND_LT) lt = 1f; else if (b.kind == KIND_RT) rt = 1f; else if (b.kind == KIND_BUTTON) mask |= 1 << b.bit; }
        if (sLx == oLx && sLy == oLy && sRx == oRx && sRy == oRy && lt == oLt && rt == oRt && mask == oBtn) return;
        oLx = sLx; oLy = sLy; oRx = sRx; oRy = sRy; oLt = lt; oRt = rt; oBtn = mask;
        listener.onTouchState(sLx, sLy, sRx, sRy, lt, rt, mask);
    }
}
