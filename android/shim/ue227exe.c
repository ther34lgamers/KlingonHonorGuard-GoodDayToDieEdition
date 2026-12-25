// LD_PRELOAD shim for running Unreal 227 (OldUnreal 227k, glibc ARM64 build, SDL3) inside an Android app. The 227 counterpart of
// android/shim/nabexe.c (UT469e, SDL2): same file protocol with the app, SDL3 event layouts and calls.
//
//  1. /proc/self/exe: the engine finds its folder with readlink("/proc/self/exe") and chdir()s there (appChdirSystem). Started through
//     the bundled loader, that link is the loader in the app's native-library folder, so it is answered with $NAB_EXE_PATH
//     (<files>/game/SystemARM64/unreal-bin-arm64, where the app lays out the engine).
//  2. Touch, keyboard and mouse: the app appends lines to $NAB_TOUCH_FILE ("x y s": s 1 press, 2 move, 0 release; window pixels; menus
//     only) and $NAB_INPUT_FILE (K/T/R/P/B/W lines, see read_input_file); they reach the engine as SDL3 events through SDL_PollEvent.
//     A press is held back to a later pass than the motion before it (the viewport applies the cursor position after a pass's button
//     events). Mouse grab (relative mode = play) goes to $NAB_MENU_FILE ("1" = menu or console up) for the app.
//  3. Gamepad: $NAB_PAD_FILE holds "lx ly rx ry lt rt buttons" (sticks -1..1 with up = +1, triggers 0..1, buttons in the bit order of
//     NAB's backend: A B X Y Back Guide Start LS RS LB RB Up Down Left Right). The shim attaches an SDL3 virtual joystick that 227's own
//     joystick code reads (UseJoystick=True; axes X Y Z R U V = left x, left y, left trigger, right trigger, right x, right y; Joy1..Joy13,
//     D-pad = hat 0; the mapping to Joy numbers is in pad_to_joystick). Start presses Escape (227's menus). While a menu has the mouse,
//     the left stick moves the pointer, A clicks, B presses Escape.
//  4. Placeholder system cursors: SDL's offscreen driver has none; the render device draws the pointer.
// Build: scripts/android-libs.sh (arm64) or  gcc -shared -fPIC -O2 ue227exe.c -o libue227exe.so -ldl  (desktop tests)
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/types.h>

#define REAL(ret, name, args) static ret (*real) args; if (!real) real = (ret (*) args)dlsym(RTLD_NEXT, name)

// ---- 1. /proc/self/exe ----------------------------------------------------------------------------------------------------------------
static int is_self_exe(const char* p)
{
	if (!p) return 0;
	if (!strcmp(p, "/proc/self/exe")) return 1;
	char b[48]; snprintf(b, sizeof b, "/proc/%d/exe", (int)getpid());
	return !strcmp(p, b);
}
static ssize_t fake_exe(char* buf, size_t n)
{
	const char* e = getenv("NAB_EXE_PATH");
	if (!e || !*e) return -2;
	size_t l = strlen(e); if (l > n) l = n;                     // readlink semantics: truncated, no terminating NUL
	memcpy(buf, e, l); return (ssize_t)l;
}
ssize_t readlink(const char* path, char* buf, size_t n)
{
	if (is_self_exe(path)) { ssize_t r = fake_exe(buf, n); if (r != -2) return r; }
	REAL(ssize_t, "readlink", (const char*, char*, size_t)); return real(path, buf, n);
}
ssize_t readlinkat(int dirfd, const char* path, char* buf, size_t n)
{
	if (is_self_exe(path)) { ssize_t r = fake_exe(buf, n); if (r != -2) return r; }
	REAL(ssize_t, "readlinkat", (int, const char*, char*, size_t)); return real(dirfd, path, buf, n);
}
ssize_t __readlink_chk(const char* path, char* buf, size_t n, size_t buflen) { (void)buflen; return readlink(path, buf, n); }
ssize_t __readlinkat_chk(int dirfd, const char* path, char* buf, size_t n, size_t buflen) { (void)buflen; return readlinkat(dirfd, path, buf, n); }

// ---- SDL3 types (the subset used here; layouts as in SDL3's SDL_events.h / SDL_joystick.h, stable across SDL 3.x) ---------------------
typedef struct SDL_Window SDL_Window;
typedef struct SDL_Joystick SDL_Joystick;
typedef struct { uint32_t type, reserved; uint64_t timestamp; uint32_t windowID, which, scancode, key; uint16_t mod, raw; bool down, repeat; } SdlKeyEv;
typedef struct { uint32_t type, reserved; uint64_t timestamp; uint32_t windowID; const char* text; } SdlTextEv;
typedef struct { uint32_t type, reserved; uint64_t timestamp; uint32_t windowID, which, state; float x, y, xrel, yrel; } SdlMotionEv;
typedef struct { uint32_t type, reserved; uint64_t timestamp; uint32_t windowID, which; uint8_t button; bool down; uint8_t clicks, padding; float x, y; } SdlButtonEv;
typedef struct { uint32_t type, reserved; uint64_t timestamp; uint32_t windowID, which; float x, y; uint32_t direction; float mouse_x, mouse_y; int32_t integer_x, integer_y; } SdlWheelEv;
typedef union { uint32_t type; SdlKeyEv key; SdlTextEv text; SdlMotionEv motion; SdlButtonEv button; SdlWheelEv wheel; uint8_t padding[128]; } SdlEvent;
_Static_assert(sizeof(SdlEvent) == 128, "SDL_Event is 128 bytes");
_Static_assert(offsetof(SdlTextEv, text) == 24 && offsetof(SdlMotionEv, x) == 28 && offsetof(SdlButtonEv, x) == 28 && offsetof(SdlKeyEv, down) == 36, "SDL3 event layout");
enum { EV_KEY_DOWN = 0x300, EV_KEY_UP = 0x301, EV_TEXT = 0x303, EV_MOTION = 0x400, EV_BUTTON_DOWN = 0x401, EV_BUTTON_UP = 0x402, EV_WHEEL = 0x403 };
typedef struct {
	uint32_t version; uint16_t type, padding, vendor_id, product_id, naxes, nbuttons, nballs, nhats, ntouchpads, nsensors, padding2[2];
	uint32_t button_mask, axis_mask; const char* name; const void* touchpads; const void* sensors; void* userdata;
	void (*Update)(void*); void (*SetPlayerIndex)(void*, int); bool (*Rumble)(void*, uint16_t, uint16_t); bool (*RumbleTriggers)(void*, uint16_t, uint16_t);
	bool (*SetLED)(void*, uint8_t, uint8_t, uint8_t); bool (*SendEffect)(void*, const void*, int); bool (*SetSensorsEnabled)(void*, bool); void (*Cleanup)(void*);
} SdlVirtualJoystickDesc;
_Static_assert(sizeof(void*) != 8 || sizeof(SdlVirtualJoystickDesc) == 136, "SDL_VirtualJoystickDesc layout");

static double now_s(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + (uint64_t)t.tv_nsec; }
static int debug_on(void) { static int d = -1; if (d < 0) d = getenv("NAB_TOUCH_DEBUG") != NULL; return d; }

// ---- window, mouse grab, cursors ------------------------------------------------------------------------------------------------------
static SDL_Window* g_window; static int g_relative = 0, g_menu_written = -1;
static uint32_t window_id(void) { REAL(uint32_t, "SDL_GetWindowID", (SDL_Window*)); return (g_window && real) ? real(g_window) : 1; }

static void note_menu(int menu)
{
	const char* path = getenv("NAB_MENU_FILE"); if (!path || !*path || g_menu_written == menu) return;
	FILE* f = fopen(path, "w"); if (f) { fputs(menu ? "1\n" : "0\n", f); fclose(f); g_menu_written = menu; }
}

SDL_Window* SDL_CreateWindow(const char* title, int w, int h, uint64_t flags)
{
	REAL(SDL_Window*, "SDL_CreateWindow", (const char*, int, int, uint64_t));
	SDL_Window* win = real(title, w, h, flags); if (win && !g_window) { g_window = win; note_menu(1); }
	return win;
}
bool SDL_SetWindowRelativeMouseMode(SDL_Window* w, bool enabled)
{
	REAL(bool, "SDL_SetWindowRelativeMouseMode", (SDL_Window*, bool));
	if (w) g_window = w; g_relative = enabled ? 1 : 0; note_menu(!g_relative);
	if (debug_on()) fprintf(stderr, "NABMOUSE relative mode %d\n", g_relative);
	if (real) real(w, enabled);
	return true;                                                  // the offscreen driver refuses relative mode (227 then logs a failed assertion each time): the shim provides it
}

static char g_dummy_cursor[64];
static int is_dummy_cursor(const void* c) { return (const char*)c >= g_dummy_cursor && (const char*)c < g_dummy_cursor + sizeof g_dummy_cursor; }
void* SDL_CreateSystemCursor(int id)
{
	REAL(void*, "SDL_CreateSystemCursor", (int)); void* c = real ? real(id) : NULL;
	if (!c) { static int told; if (!told) { told = 1; fprintf(stderr, "NabShim: no system cursors on this SDL driver; using placeholders\n"); } c = g_dummy_cursor + (id & 63); }
	return c;
}
bool SDL_SetCursor(void* c) { REAL(bool, "SDL_SetCursor", (void*)); if (is_dummy_cursor(c)) return true; return real ? real(c) : true; }
void SDL_DestroyCursor(void* c) { REAL(void, "SDL_DestroyCursor", (void*)); if (!is_dummy_cursor(c) && real) real(c); }

// ---- injected event queue --------------------------------------------------------------------------------------------------------------
#define NABQ 512
static SdlEvent g_q[NABQ]; static int g_qh, g_qt, g_sawMotion, g_sawButton; static float g_mx = -1, g_my = -1; static uint32_t g_btnmask;
static void q_push(SdlEvent* e) { int n = (g_qt + 1) % NABQ; if (n == g_qh) return; e->key.timestamp = now_ns(); g_q[g_qt] = *e; g_qt = n; }

static void window_size(int* w, int* h)
{
	REAL(bool, "SDL_GetWindowSize", (SDL_Window*, int*, int*)); *w = *h = 0;
	if (g_window && real) real(g_window, w, h);
}
static void ensure_mouse(void) { if (g_mx < 0) { int w, h; window_size(&w, &h); g_mx = w > 0 ? w / 2.f : 320.f; g_my = h > 0 ? h / 2.f : 240.f; } }

static void push_motion(float x, float y)
{
	ensure_mouse();
	SdlEvent e; memset(&e, 0, sizeof e); e.motion.type = EV_MOTION; e.motion.windowID = window_id(); e.motion.state = g_btnmask;
	e.motion.x = x; e.motion.y = y; e.motion.xrel = x - g_mx; e.motion.yrel = y - g_my; q_push(&e); g_mx = x; g_my = y;
}
static void push_button(int button, int down)
{
	ensure_mouse();
	if (down) g_btnmask |= 1u << (button - 1); else g_btnmask &= ~(1u << (button - 1));
	SdlEvent e; memset(&e, 0, sizeof e); e.button.type = down ? EV_BUTTON_DOWN : EV_BUTTON_UP; e.button.windowID = window_id();
	e.button.button = (uint8_t)button; e.button.down = down != 0; e.button.clicks = 1; e.button.x = g_mx; e.button.y = g_my; q_push(&e);
}
/* Typed characters. 227k_15's SDLDrv types them from key-down events itself (SDL_GetKeyFromScancode, US layout in the offscreen driver) and
 * handles text events too, so a key and its text, as the app sends them, came out twice ("ooppeenn" in the console). The app's text is kept: it has the
 * keyboard's own layout, dead keys and repeat. So printable keys are no characters to the engine (an F-key's code in their place: no
 * text), except the keypad's, which the engine maps by scancode: those lose their text event instead. Backspace, Enter, Escape stay. */
static int g_kpTyped;                                            // the last key pressed was a keypad key the engine types a character for
uint32_t SDL_GetKeyFromScancode(uint32_t scancode, uint16_t mod, bool key_event)
{
	REAL(uint32_t, "SDL_GetKeyFromScancode", (uint32_t, uint16_t, bool)); const uint32_t k = real ? real(scancode, mod, key_event) : 0;
	const char* feed = getenv("NAB_INPUT_FILE");
	return feed && *feed && k >= 32 && k < 272 && k != 127 ? 0x4000003Au /* SDLK_F1 */ : k;
}
static void push_key(int down, int scancode, int key, int mod, int repeat)
{
	if (down) g_kpTyped = (scancode >= 84 && scancode <= 87) || (scancode >= 89 && scancode <= 99 && (mod & 0x1000) != 0);      // KP / * - +; 1..0 . with Num Lock
	SdlEvent e; memset(&e, 0, sizeof e); e.key.type = down ? EV_KEY_DOWN : EV_KEY_UP; e.key.windowID = window_id();
	e.key.scancode = (uint32_t)scancode; e.key.key = (uint32_t)key; e.key.mod = (uint16_t)mod; e.key.down = down != 0; e.key.repeat = repeat != 0; q_push(&e);
}

void SDL_WarpMouseInWindow(SDL_Window* w, float x, float y)
{
	REAL(void, "SDL_WarpMouseInWindow", (SDL_Window*, float, float));
	if (!g_window && w) g_window = w;
	if (!g_relative) push_motion(x, y); else if (real) real(w, x, y);
}
uint32_t SDL_GetMouseState(float* x, float* y)
{
	REAL(uint32_t, "SDL_GetMouseState", (float*, float*));
	if (g_mx < 0 && g_window) ensure_mouse();
	if (g_mx < 0) return real ? real(x, y) : 0;
	if (x) *x = g_mx; if (y) *y = g_my;
	return g_btnmask;
}

// ---- 2. touch and keyboard/mouse files ------------------------------------------------------------------------------------------------
// Appended by the app; read incrementally. Lines: see the header comment and read_input_file.
typedef struct { const char* env; int fd; off_t off; char line[160]; int len; double next; } Feed;
static Feed g_touch = { "NAB_TOUCH_FILE", -1 }, g_input = { "NAB_INPUT_FILE", -1 };
static int g_touch_active;

static void feed_read(Feed* f, double period, void (*on_line)(const char*))
{
	double t = now_s(); if (t < f->next) return; f->next = t + period;
	const char* path = getenv(f->env); if (!path || !*path) return;
	if (f->fd < 0) { f->fd = open(path, O_RDONLY | O_CLOEXEC); if (f->fd < 0) { f->next = t + 0.1; return; } }
	char buf[512]; ssize_t n;
	while ((n = pread(f->fd, buf, sizeof buf, f->off)) > 0) {
		f->off += n;
		for (ssize_t i = 0; i < n; i++) {
			if (buf[i] != '\n') { if (f->len < (int)sizeof f->line - 1) f->line[f->len++] = buf[i]; continue; }
			f->line[f->len] = 0; f->len = 0; on_line(f->line);
		}
	}
}

static void on_touch_line(const char* l)
{
	int x, y, st; if (sscanf(l, "%d %d %d", &x, &y, &st) != 3) return;
	if (g_relative && !g_touch_active) return;                  // in play the mouse belongs to the game (a gesture begun in a menu is finished)
	if (st == 1) g_touch_active = 1;
	push_motion((float)x, (float)y);
	if (st != 2) push_button(1, st != 0);
	if (st == 0) g_touch_active = 0;
}

#define NTEXT 16
static char g_text[NTEXT][32]; static int g_textn;               // SDL3 text events carry a pointer: kept alive in a ring
static void on_input_line(const char* line)
{
	SdlEvent e; memset(&e, 0, sizeof e); int a, b, c, d, f; double dx, dy;
	switch (line[0]) {
	case 'K': if (sscanf(line + 1, "%d %d %d %d %d", &a, &b, &c, &d, &f) == 5) push_key(a, b, c, d, f); break;
	case 'T': {
		char* s = g_text[g_textn++ % NTEXT]; const char* h = line + 2; int k = 0;
		while (h[0] && h[1] && k < 31) { unsigned v; if (sscanf(h, "%2x", &v) != 1) break; s[k++] = (char)v; h += 2; }
		s[k] = 0; if (k && !g_kpTyped) { e.text.type = EV_TEXT; e.text.windowID = window_id(); e.text.text = s; q_push(&e); }
		break; }
	case 'R': if (g_relative && sscanf(line + 1, "%lf %lf", &dx, &dy) == 2) { ensure_mouse(); e.motion.type = EV_MOTION; e.motion.windowID = window_id(); e.motion.state = g_btnmask; e.motion.x = g_mx; e.motion.y = g_my; e.motion.xrel = (float)dx; e.motion.yrel = (float)dy; q_push(&e); } break;
	case 'P': if (!g_relative && sscanf(line + 1, "%d %d", &a, &b) == 2) push_motion((float)a, (float)b); break;
	case 'B': if (sscanf(line + 1, "%d %d", &a, &b) == 2) push_button(a, b); break;
	case 'W': if (sscanf(line + 1, "%d", &a) == 1) { ensure_mouse(); e.wheel.type = EV_WHEEL; e.wheel.windowID = window_id(); e.wheel.y = (float)a; e.wheel.integer_y = a; e.wheel.mouse_x = g_mx; e.wheel.mouse_y = g_my; q_push(&e); } break;
	default: break;
	}
}

// ---- 3. gamepad -> SDL3 virtual joystick ----------------------------------------------------------------------------------------------
enum { B_A, B_B, B_X, B_Y, B_BACK, B_GUIDE, B_START, B_LS, B_RS, B_LB, B_RB, B_UP, B_DOWN, B_LEFT, B_RIGHT };
#define NJOYBUTTONS 12
static float g_pad[6]; static unsigned g_padButtons, g_padPrev; static double g_padNext, g_padMenuT;
static SDL_Joystick* g_joy; static int g_joyTried;

static void read_pad(void)
{
	double t = now_s(); if (t < g_padNext) return; g_padNext = t + 0.004;
	const char* path = getenv("NAB_PAD_FILE"); if (!path || !*path) return;
	int fd = open(path, O_RDONLY | O_CLOEXEC); if (fd < 0) return;  // the app replaces the file atomically (rename): reopen each time
	char buf[160]; ssize_t n = read(fd, buf, sizeof buf - 1); close(fd); if (n <= 0) return; buf[n] = 0;
	float v[6]; unsigned b;
	if (sscanf(buf, "%f %f %f %f %f %f %u", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &b) == 7) { memcpy(g_pad, v, sizeof v); g_padButtons = b; }
}

static int16_t ax(float v) { if (v > 1) v = 1; if (v < -1) v = -1; return (int16_t)lrintf(v * 32767.f); }
static int16_t trig(float v) { if (v > 1) v = 1; if (v < 0) v = 0; return (int16_t)lrintf(v * 65535.f - 32768.f); }

// Joy numbers (button index + 1) as android binds them (EngineActivity writes the bindings into a fresh User.ini):
// Joy1 right trigger, Joy2 A, Joy3 left trigger, Joy4 B, Joy5 RB, Joy6 LB, Joy7 X, Joy8 Y, Joy9 Back, Joy11 LS, Joy12 RS (227 reads 12 buttons);
// Start (Joy10) presses Escape instead (menu_pad).
static void pad_to_joystick(void)
{
	REAL(bool, "SDL_SetJoystickVirtualAxis", (SDL_Joystick*, int, int16_t));
	static bool (*button)(SDL_Joystick*, int, bool); static bool (*hat)(SDL_Joystick*, int, uint8_t);
	if (!button) { button = (bool (*)(SDL_Joystick*, int, bool))dlsym(RTLD_NEXT, "SDL_SetJoystickVirtualButton"); hat = (bool (*)(SDL_Joystick*, int, uint8_t))dlsym(RTLD_NEXT, "SDL_SetJoystickVirtualHat"); }
	if (!g_joy || !real || !button || !hat) return;
	const int play = 1;              // KHG: always the joystick (Klingons.KhgPad drives the game's own menus with it, not a pointer)
	const unsigned bs = play ? g_padButtons : 0;
	real(g_joy, 0, ax(play ? g_pad[0] : 0)); real(g_joy, 1, ax(play ? -g_pad[1] : 0));      // SDL: down = +
	real(g_joy, 2, trig(play ? g_pad[4] : 0)); real(g_joy, 3, trig(play ? g_pad[5] : 0));
	real(g_joy, 4, ax(play ? g_pad[2] : 0)); real(g_joy, 5, ax(play ? -g_pad[3] : 0));
	const bool joy[NJOYBUTTONS] = { play && g_pad[5] > 0.5f, (bs >> B_A) & 1, play && g_pad[4] > 0.5f, (bs >> B_B) & 1, (bs >> B_RB) & 1, (bs >> B_LB) & 1,
		(bs >> B_X) & 1, (bs >> B_Y) & 1, (bs >> B_BACK) & 1, false /* Start: Escape, see menu_pad */, (bs >> B_LS) & 1, (bs >> B_RS) & 1 };
	for (int i = 0; i < NJOYBUTTONS; i++) button(g_joy, i, joy[i]);
	hat(g_joy, 0, (uint8_t)(((bs >> B_UP) & 1) | (((bs >> B_RIGHT) & 1) << 1) | (((bs >> B_DOWN) & 1) << 2) | (((bs >> B_LEFT) & 1) << 3)));
}

static void attach_joystick(void)
{
	if (g_joyTried || !getenv("NAB_PAD_FILE")) return;
	REAL(uint32_t, "SDL_WasInit", (uint32_t)); if (!real || !(real(0x200) & 0x200)) return;       // SDL_INIT_JOYSTICK
	g_joyTried = 1;
	uint32_t (*attach)(const SdlVirtualJoystickDesc*) = (uint32_t (*)(const SdlVirtualJoystickDesc*))dlsym(RTLD_NEXT, "SDL_AttachVirtualJoystick");
	SDL_Joystick* (*open)(uint32_t) = (SDL_Joystick* (*)(uint32_t))dlsym(RTLD_NEXT, "SDL_OpenJoystick");
	if (!attach || !open) return;
	SdlVirtualJoystickDesc d; memset(&d, 0, sizeof d);
	d.version = sizeof d; d.type = 1 /* SDL_JOYSTICK_TYPE_GAMEPAD */; d.naxes = 6; d.nbuttons = NJOYBUTTONS; d.nhats = 1; d.name = "Android gamepad (touch and controllers)";
	uint32_t id = attach(&d);
	if (id) g_joy = open(id);                                     // our own handle for the Set*Virtual* calls; the engine opens its own
	fprintf(stderr, "NabShim: virtual joystick %s (id %u)\n", g_joy ? "attached" : "FAILED", id);
	pad_to_joystick();
}

uint32_t* SDL_GetJoysticks(int* count)
{
	attach_joystick();
	REAL(uint32_t*, "SDL_GetJoysticks", (int*)); return real(count);
}
void SDL_UpdateJoysticks(void)
{
	attach_joystick(); read_pad(); pad_to_joystick();
	REAL(void, "SDL_UpdateJoysticks", (void)); real();
}

// Menus: left stick or D-pad moves the pointer, A clicks, B / Start press Escape.
static void menu_pad(void)
{
	read_pad();
	double t = now_s(), dt = g_padMenuT ? t - g_padMenuT : 0; g_padMenuT = t; if (dt > 0.1) dt = 0.1;
	const unsigned b = g_padButtons, pressed = b & ~g_padPrev, released = g_padPrev & ~b; g_padPrev = b;
	// KHG: Start presses Escape (the game's ShowMenu binding; in its menus, back); the rest of the pad is the joystick in menus too
	// (Klingons.KhgPad: D-pad and stick move, A chooses, B goes back), so no pointer here.
	if (pressed & (1u << B_START)) { push_key(1, 41, 27, 0, 0); push_key(0, 41, 27, 0, 0); }
	(void)released; (void)dt; return;
	float x = g_pad[0] + ((b >> B_RIGHT) & 1) - ((b >> B_LEFT) & 1), y = g_pad[1] + ((b >> B_UP) & 1) - ((b >> B_DOWN) & 1);
	if (fabsf(x) > 0.15f || fabsf(y) > 0.15f) {
		int w, h; window_size(&w, &h); ensure_mouse(); const float speed = (h > 0 ? h : 480) * 0.9f * (float)dt;
		float nx = g_mx + x * fabsf(x) * speed, ny = g_my - y * fabsf(y) * speed;
		if (w > 0) { if (nx < 0) nx = 0; if (nx > w - 1) nx = w - 1; if (ny < 0) ny = 0; if (ny > h - 1) ny = h - 1; }
		push_motion(nx, ny);
	}
	if (pressed & (1u << B_A)) push_button(1, 1);
	if (released & (1u << B_A)) push_button(1, 0);
	if (pressed & ((1u << B_B) | (1u << B_START))) { push_key(1, 41, 27, 0, 0); push_key(0, 41, 27, 0, 0); }   // Escape
}

bool SDL_PollEvent(SdlEvent* ev)
{
	REAL(bool, "SDL_PollEvent", (SdlEvent*));
	if (!g_sawMotion && !g_sawButton) { feed_read(&g_touch, 0.004, on_touch_line); feed_read(&g_input, 0.002, on_input_line); menu_pad(); }
	if (g_qh != g_qt && ev) {
		SdlEvent* e = &g_q[g_qh];
		const int isButton = e->type == EV_BUTTON_DOWN || e->type == EV_BUTTON_UP;    // keys, text and the wheel are not held back
		if (!isButton || (!g_sawMotion && !g_sawButton)) {
			*ev = *e; g_qh = (g_qh + 1) % NABQ;
			if (debug_on()) fprintf(stderr, "NABMOUSE ev 0x%x x=%.0f y=%.0f relative=%d\n", e->type, e->type == EV_MOTION ? e->motion.x : e->button.x, e->type == EV_MOTION ? e->motion.y : e->button.y, g_relative);
			if (isButton) g_sawButton = 1; else if (e->type == EV_MOTION) g_sawMotion = 1;
			return true;
		}
	}
	bool r = real(ev);
	if (!r) g_sawMotion = g_sawButton = 0;                        // end of this pass
	return r;
}
