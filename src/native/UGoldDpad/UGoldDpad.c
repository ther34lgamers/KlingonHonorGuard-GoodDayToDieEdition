/* UGoldDpad: the gamepad on Unreal 227 for Linux and macOS (a library the launcher preloads into the engine: UnrealGold.sh and
 * KlingonHonorGuard.sh with LD_PRELOAD, the macOS launchers with DYLD_INSERT_LIBRARIES). Built by scripts/build-dpad.sh.
 *
 * 227k's SDLDrv (SDK: SDLDrv/Src/SDLClient.cpp, SDLViewport.cpp) opens the joystick at index JoystickNumber of SDL_GetJoysticks once,
 * when the client starts, and every frame reads its axes 0..5 as JoyX JoyY JoyZ JoyR JoyU JoyV and its buttons as Joy1..Joy12 (Joy16
 * without a hat) by their raw numbers; a hat arrives as an event and becomes Joy13 (up), Joy14 (down), Joy15 (left), Joy16 (right).
 * Raw numbers differ from pad to pad and from system to system: an Xbox pad on Linux (evdev) is LX LY LT RX RY RT, the 8BitDo
 * Ultimate 2 Wireless on macOS (and SDL's HIDAPI drivers) LX LY RX RY LT RT, and UGoldPad and KhgPad then took the resting
 * triggers for the look stick. A pad switched on after the start was never seen, and the hat event was dropped (it names the
 * joystick's instance ID, 1 and up, where SDLDrv compares the index, 0 and up).
 *
 * So the engine is shown one joystick of SDL's own (a virtual joystick, "UGold gamepad") in a fixed layout, the Linux Xbox one
 * that UGoldPad and KhgPad know (UGoldPad's PadKind 1, KhgPad's Layout 1), filled every frame from SDL's gamepad mapping of
 * the first gamepad connected (any make SDL knows; plugged in or switched on at any time):
 *   axes     LX LY LT RX RY RT (sticks -32768..32767, down and right +; triggers -32768 at rest .. 32767 pressed)
 *   buttons  A B X Y LB RB Back Start Guide LS RS, (Joy12 unused), D-pad up down left right as Joy13..Joy16
 * It is first in SDL_GetJoysticks; joysticks without a gamepad mapping follow it, gamepads are left out (the virtual one stands
 * for them), and their hat events are dropped (the D-pad comes as buttons). UGOLD_PAD_RAW=1 in the environment turns all of it
 * off (the engine then sees the joysticks as SDL reports them). The Android app's shim has its own virtual joystick.
 *
 * The window title: 227k's window on Linux and macOS had an empty title bar (2026-12-21; SDLDrv creates it untitled and SetTitleBar
 * left it so, though SystemLocalized names the Product), so the taskbar and the window menu showed no game. UGOLD_WINDOW_TITLE,
 * which the launchers set ("Unreal Gold", "Klingon Honor Guard"), is the title of every window the engine creates or retitles. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <SDL3/SDL.h>

#define NAXES 6
#define NBUTTONS 16

/* the virtual joystick's controls, in order */
static const SDL_GamepadAxis Axes[NAXES] = {
	SDL_GAMEPAD_AXIS_LEFTX, SDL_GAMEPAD_AXIS_LEFTY, SDL_GAMEPAD_AXIS_LEFT_TRIGGER,
	SDL_GAMEPAD_AXIS_RIGHTX, SDL_GAMEPAD_AXIS_RIGHTY, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER };
static const int Buttons[NBUTTONS] = {
	SDL_GAMEPAD_BUTTON_SOUTH, SDL_GAMEPAD_BUTTON_EAST, SDL_GAMEPAD_BUTTON_WEST, SDL_GAMEPAD_BUTTON_NORTH,
	SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, SDL_GAMEPAD_BUTTON_BACK, SDL_GAMEPAD_BUTTON_START,
	SDL_GAMEPAD_BUTTON_GUIDE, SDL_GAMEPAD_BUTTON_LEFT_STICK, SDL_GAMEPAD_BUTTON_RIGHT_STICK, -1,
	SDL_GAMEPAD_BUTTON_DPAD_UP, SDL_GAMEPAD_BUTTON_DPAD_DOWN, SDL_GAMEPAD_BUTTON_DPAD_LEFT, SDL_GAMEPAD_BUTTON_DPAD_RIGHT };

/* SDL's functions. macOS: dyld's interposition (the table at the end) changes the engine's calls into libSDL3.0.dylib, and inside
   this library the names still mean SDL's own functions (-undefined dynamic_lookup). Linux: this library comes first in the
   lookup, so SDL's own functions are taken from libSDL3.so.0, which SDLDrv.so has loaded. */
#if defined(__APPLE__)
#define REAL(f) f
#define HAVE(f) 1
static int Resolve(void) { return 1; }
#else
#define FN(f) static __typeof__(f)* real_##f;
#define REAL(f) real_##f
#define HAVE(f) (real_##f != NULL)
FN(SDL_PollEvent) FN(SDL_GetJoysticks) FN(SDL_UpdateJoysticks) FN(SDL_IsGamepad) FN(SDL_GetGamepads) FN(SDL_OpenGamepad)
FN(SDL_CloseGamepad) FN(SDL_GamepadConnected) FN(SDL_GetGamepadAxis) FN(SDL_GetGamepadButton) FN(SDL_GetGamepadName)
FN(SDL_AttachVirtualJoystick) FN(SDL_GetJoystickFromID) FN(SDL_SetJoystickVirtualAxis) FN(SDL_SetJoystickVirtualButton)
FN(SDL_InitSubSystem) FN(SDL_GetTicks) FN(SDL_malloc) FN(SDL_free) FN(SDL_GetError) FN(SDL_CreateWindow) FN(SDL_SetWindowTitle)
static int Resolve(void)
{
	static int Done = -1;
	if (Done >= 0)
		return Done;
	void* h = dlopen("libSDL3.so.0", RTLD_NOW | RTLD_NOLOAD);
	if (!h)
		return 0;                                                  /* not yet loaded: ask again on the next call */
#define GET(f) if (!(real_##f = (__typeof__(f)*)dlsym(h, #f))) { fprintf(stderr, "UGoldDpad: no %s in libSDL3\n", #f); Done = 0; }
	Done = 1;
	GET(SDL_PollEvent) GET(SDL_GetJoysticks) GET(SDL_UpdateJoysticks) GET(SDL_IsGamepad) GET(SDL_GetGamepads) GET(SDL_OpenGamepad)
	GET(SDL_CloseGamepad) GET(SDL_GamepadConnected) GET(SDL_GetGamepadAxis) GET(SDL_GetGamepadButton) GET(SDL_GetGamepadName)
	GET(SDL_AttachVirtualJoystick) GET(SDL_GetJoystickFromID) GET(SDL_SetJoystickVirtualAxis) GET(SDL_SetJoystickVirtualButton)
	GET(SDL_InitSubSystem) GET(SDL_GetTicks) GET(SDL_malloc) GET(SDL_free) GET(SDL_GetError) GET(SDL_CreateWindow) GET(SDL_SetWindowTitle)
	return Done;
}
#endif

static int Raw = -1;                  /* UGOLD_PAD_RAW: everything passed on as it is */
static SDL_JoystickID Virtual;        /* the virtual joystick (0: none) */
static SDL_Gamepad* Pad;              /* the gamepad that fills it */
static Uint64 LastScan;

/* SDL's functions found, and the layout wanted (otherwise the calls are passed on) */
static int Active(void)
{
	if (Raw < 0)
	{
		const char* e = getenv("UGOLD_PAD_RAW");
		Raw = e && *e && *e != '0';
	}
	return Resolve() && !Raw;
}

static void MakeVirtual(void)
{
	if (Virtual)
		return;
	if (!REAL(SDL_InitSubSystem)(SDL_INIT_GAMEPAD))
		fprintf(stderr, "UGoldDpad: SDL_InitSubSystem(GAMEPAD): %s\n", REAL(SDL_GetError)());
	SDL_VirtualJoystickDesc d;
	SDL_INIT_INTERFACE(&d);
	d.type = SDL_JOYSTICK_TYPE_UNKNOWN;   /* not a gamepad itself: SDL makes no mapping for it, and it never stands for itself */
	d.naxes = NAXES;
	d.nbuttons = NBUTTONS;
	d.name = "UGold gamepad";
	Virtual = REAL(SDL_AttachVirtualJoystick)(&d);
	if (!Virtual)
		fprintf(stderr, "UGoldDpad: no virtual joystick: %s\n", REAL(SDL_GetError)());
}

/* the first gamepad connected (once a second while there is none); a gamepad that went away is closed */
static void FindPad(void)
{
	if (Pad && !REAL(SDL_GamepadConnected)(Pad))
	{
		fprintf(stderr, "UGoldDpad: gamepad disconnected\n");
		REAL(SDL_CloseGamepad)(Pad);
		Pad = NULL;
	}
	Uint64 Now = REAL(SDL_GetTicks)();
	if (Pad || (LastScan && Now - LastScan < 1000))
		return;
	LastScan = Now;
	int n = 0;
	SDL_JoystickID* ids = REAL(SDL_GetGamepads)(&n);
	for (int i = 0; ids && i < n && !Pad; i++)
		if (ids[i] != Virtual && (Pad = REAL(SDL_OpenGamepad)(ids[i])))
			fprintf(stderr, "UGoldDpad: gamepad %s\n", REAL(SDL_GetGamepadName)(Pad) ? REAL(SDL_GetGamepadName)(Pad) : "(no name)");
	REAL(SDL_free)(ids);
}

/* the gamepad's state into the virtual joystick (it reaches the engine at the update that follows) */
static void Fill(void)
{
	SDL_Joystick* j = Virtual ? REAL(SDL_GetJoystickFromID)(Virtual) : NULL;
	if (!j)
		return;                       /* not opened (UseJoystick off, another JoystickNumber): nothing reads it */
	FindPad();
	for (int i = 0; i < NAXES; i++)
	{
		int v = Pad ? REAL(SDL_GetGamepadAxis)(Pad, Axes[i]) : 0;
		if (Axes[i] == SDL_GAMEPAD_AXIS_LEFT_TRIGGER || Axes[i] == SDL_GAMEPAD_AXIS_RIGHT_TRIGGER)
			v = v * 2 - 32768;            /* 0..32767 -> -32768..32766: resting at -full, as an evdev trigger */
		REAL(SDL_SetJoystickVirtualAxis)(j, i, (Sint16)v);
	}
	for (int i = 0; i < NBUTTONS; i++)
		REAL(SDL_SetJoystickVirtualButton)(j, i, Pad && Buttons[i] >= 0 && REAL(SDL_GetGamepadButton)(Pad, (SDL_GamepadButton)Buttons[i]));
}

/* the joystick list: the virtual one first, then the joysticks that are not gamepads */
static SDL_JoystickID* GetJoysticks(int* count)
{
	int n = 0;
	if (!Active())
		return HAVE(SDL_GetJoysticks) ? REAL(SDL_GetJoysticks)(count) : NULL;
	MakeVirtual();
	SDL_JoystickID* ids = REAL(SDL_GetJoysticks)(&n);
	if (!Virtual || !ids)
	{
		if (count)
			*count = n;
		return ids;
	}
	SDL_JoystickID* out = (SDL_JoystickID*)REAL(SDL_malloc)((n + 2) * sizeof *out);
	int k = 0;
	if (out)
	{
		out[k++] = Virtual;
		for (int i = 0; i < n; i++)
			if (ids[i] != Virtual && !REAL(SDL_IsGamepad)(ids[i]))
				out[k++] = ids[i];
		out[k] = 0;
		REAL(SDL_free)(ids);
		ids = out;
	}
	else
		k = n;
	if (count)
		*count = k;
	return ids;
}

static void UpdateJoysticks(void)
{
	if (Active())
		Fill();
	if (HAVE(SDL_UpdateJoysticks))
		REAL(SDL_UpdateJoysticks)();
}

static bool PollEvent(SDL_Event* e)
{
	if (!Active())
		return HAVE(SDL_PollEvent) && REAL(SDL_PollEvent)(e);
	for (;;)
	{
		if (!HAVE(SDL_PollEvent) || !REAL(SDL_PollEvent)(e))
			return false;
		/* a gamepad's hat: its D-pad comes through the virtual joystick */
		if (e && e->type == SDL_EVENT_JOYSTICK_HAT_MOTION && Virtual && REAL(SDL_IsGamepad)(e->jhat.which))
			continue;
		return true;
	}
}

/* the window title (above) */
static const char* Title(const char* title)
{
	const char* t = getenv("UGOLD_WINDOW_TITLE");
	return t && *t ? t : title;
}

static SDL_Window* CreateWindow(const char* title, int w, int h, SDL_WindowFlags flags)
{
	if (!Resolve() || !HAVE(SDL_CreateWindow))
		return NULL;
	return REAL(SDL_CreateWindow)(Title(title), w, h, flags);
}

static bool SetWindowTitle(SDL_Window* window, const char* title)
{
	return Resolve() && HAVE(SDL_SetWindowTitle) && REAL(SDL_SetWindowTitle)(window, Title(title));
}

#if defined(__APPLE__)
__attribute__((used, section("__DATA,__interpose"))) static const struct { const void* with; const void* what; } ugold_interpose[] = {
	{ (const void*)PollEvent, (const void*)SDL_PollEvent },
	{ (const void*)GetJoysticks, (const void*)SDL_GetJoysticks },
	{ (const void*)UpdateJoysticks, (const void*)SDL_UpdateJoysticks },
	{ (const void*)CreateWindow, (const void*)SDL_CreateWindow },
	{ (const void*)SetWindowTitle, (const void*)SDL_SetWindowTitle },
};
#else
__attribute__((visibility("default"))) bool SDL_PollEvent(SDL_Event* e) { return PollEvent(e); }
__attribute__((visibility("default"))) SDL_JoystickID* SDL_GetJoysticks(int* count) { return GetJoysticks(count); }
__attribute__((visibility("default"))) void SDL_UpdateJoysticks(void) { UpdateJoysticks(); }
__attribute__((visibility("default"))) SDL_Window* SDL_CreateWindow(const char* t, int w, int h, SDL_WindowFlags f) { return CreateWindow(t, w, h, f); }
__attribute__((visibility("default"))) bool SDL_SetWindowTitle(SDL_Window* win, const char* t) { return SetWindowTitle(win, t); }
#endif
