//=============================================================================
// KhgPad (KHG on 227k): console-style gamepad play. A PlayerInteraction that KlingonHUD gives the local player on every map
// (Attach, a transient object: saved games never hold it). It takes the pad's events before the key bindings:
//   sticks     left moves, right looks, with dead zones, a response curve, turn boost and the optional aim assist (from Unreal
//              Gold's UGoldPad: UGoldPadPlayer's PlayerTick adds the shaped sticks to the input axes before PlayerInput)
//   buttons    its own mapping (Ctrl: action -> control), set in Options > Gamepad > Buttons by pressing the control; the
//              actions run as KHG's input aliases do ("Button bFire | Fire", "Jump | Axis aUp ...")
//   triggers   axes on desktop pads, made into two controls (left and right trigger)
//   menus      D-pad and left stick move, MENU SELECT / MENU BACK are Enter / Escape, MENU (Start) opens and closes them
// Controls: 0..15 = Joy1..Joy16, 16..19 = D-pad up, down, left, right (hat: IK_JoyPov* on Windows; on SDL Joy13..Joy16,
// once tools/patch_sdldrv_hat.py has made 227k's SDLDrv take hat events), 20 = left trigger, 21 = right trigger.
// Axes (Raw: JoyX Y Z R U V) and the default buttons depend on how the platform reports a pad (Layout):
//   0 Android app (SDL virtual joystick): left X Y, right U V, triggers Z R (0..+); buttons RT A LT B RB LB X Y Back Start LS RS
//   1 Linux (SDL, evdev order):           left X Y, right R U, triggers Z V (rest at -); buttons A B X Y LB RB Back Start Guide LS RS
//   2 Windows (WinDrv, winmm):            left X Y, right U R, triggers both on Z (left +, right -); buttons A B X Y LB RB Back Start LS RS
// Settings in the player's ini, [Klingons.KhgPad]; bEnabled=False hands everything to the key bindings again.
//=============================================================================
class KhgPad extends PlayerInteraction
	config(User);

const NACTIONS = 14;
const A_MENU = 11;
const A_SELECT = 12;
const A_BACK = 13;
const NCTRL = 22;
const C_DPAD = 16;
const C_LT = 20;
const C_RT = 21;
const NO_CTRL = 255;
const KEY_JOY1 = 200;                   // 0xC8 IK_Joy1 .. 0xD7 IK_Joy16
const KEY_JOYX = 224;                   // 0xE0 IK_JoyX, Y, Z, R
const KEY_JOYU = 232;                   // 0xE8 IK_JoyU, 0xE9 IK_JoyV
const KEY_POV = 240;                    // 0xF0 IK_JoyPovUp, Down, Left, Right
// Full deflection, in the units PlayerInput sees (a held key's binding speed times 20; UGoldPadPlayer's measurements)
const MOVE_RATE = 6000.0;
const TURN_RATE = 2500.0;
const PITCH_RATE = 2000.0;
const DEG = 0.0174533;

var() config bool bEnabled;
var() config byte Layout;               // 0 Android, 1 Linux, 2 Windows; 255: not chosen yet (Attach picks by the platform)
var config bool bMapped;                // Ctrl holds a mapping (the layout's defaults are set once; the Android app sets only Layout)
var() config byte Ctrl[14];             // the control of each action (NO_CTRL: none)
var() config float LookSpeedX, LookSpeedY;
var() config bool bInvertLook;
var() config float LookDeadZone, MoveDeadZone, LookCurve, TurnBoost;
var() config bool bAimAssist;
var() config float AimStrength, AimSlowdown, AimTracking, AimPull, AimRange, AimAngle;
var() config float StickScale;
var config bool bDebug;                 // logs the pad's events and the attach          // the largest axis value seen (full deflection); SDL +-0.5, WinDrv +-1

var string ActionCommand[14];           // as KHG's aliases (System/default.ini)
var localized string ActionName[14];
var localized string ControlName[22];
var localized string AndroidButtons, LinuxButtons, WindowsButtons;   // the layouts' button names, Joy1 first, comma separated
var localized string NoneText;

var transient float Raw[6];
var transient byte bDown[22];        // (no bool arrays in UnrealScript)
var transient byte bRan[22];           // the control's press ran its actions (its release then ends them)
var transient float LastPadTime, RepeatTime;
var transient byte Repeating[22];       // the control's press came again while down (no release will come: see KeyEvent)
var transient float SeenTime[22];
var transient int RepeatKey;
var transient float HeldUp;             // aUp from held Jump / Duck ("Axis aUp Speed=...")
var transient int CaptureFor;           // KlingonMenuGamepadButtons: the next control pressed goes there (-1: none)
var transient float BoostTime, SlowFactor, YawRest, PitchRest;
var transient Pawn LastTarget;
var transient rotator LastBearing;
var transient bool bOnTarget;

// ---------------------------------------------------------------------------------------------------------------- setup

static function KhgPad Attach(PlayerPawn P)
{
	local KhgPad N;
	local PlayerInteraction I;

	if (P == None || P.Player == None || Viewport(P.Player) == None)
		return None;
	N = KhgPad(P.FindInteraction(class'KhgPad'));
	if (N != None)
		return N;
	N = new(P.Outer, 'None', RF_Transient) class'KhgPad';
	N.PlayerOwner = P;
	if (P.LocalInteractions == None || P.LocalInteractions.Priority <= N.Priority)
	{
		N.NextInteraction = P.LocalInteractions;
		P.LocalInteractions = N;
	}
	else
	{
		for (I = P.LocalInteractions; I != None; I = I.NextInteraction)
			if (I.NextInteraction == None || I.NextInteraction.Priority <= N.Priority)
			{
				N.NextInteraction = I.NextInteraction;
				I.NextInteraction = N;
				break;
			}
	}
	N.Initialized();
	if (N.bDebug)
		Log("KhgPad: attached to" @ P @ "layout" @ N.Layout @ "scale" @ N.StickScale @ "UseJoystick" @ P.ConsoleCommand("get ini:Engine.Engine.ViewportManager UseJoystick") @ "client" @ P.Player.Outer @ P.Player.Outer.GetPropertyText("UseJoystick"));
	return N;
}

function Initialized()
{
	CaptureFor = -1;
	SlowFactor = 1.0;
	if (Layout > 2 || !bMapped)
	{
		if (Layout > 2)
			Layout = PlatformLayout();
		SetButtonDefaults();
		bMapped = True;
		SaveConfig();
	}
	if (StickScale <= 0)
		StickScale = PlatformScale();
}

function byte PlatformLayout()
{
	if (PlayerOwner != None && PlayerOwner.Player != None && InStr(Caps(string(PlayerOwner.Player.Class)), "WINDRV.") == 0)
		return 2;
	return 1;
}

function float PlatformScale()
{
	if (Layout == 2)
		return 1.0;
	return 0.5;
}

// The layout's console-style buttons: RT fire, LT alt fire, A jump, B duck, X use item, Y reload, RB / LB next / previous
// weapon, D-pad right / left next / previous item, Back scores, Start menu; A and B also select and go back in menus.
function SetButtonDefaults()
{
	local int i;

	for (i = 0; i < NACTIONS; i++)
		Ctrl[i] = NO_CTRL;
	Ctrl[5] = C_DPAD + 3;
	Ctrl[6] = C_DPAD + 2;
	if (Layout == 0)
	{
		Ctrl[0] = 0; Ctrl[1] = 2; Ctrl[2] = 1; Ctrl[3] = 3; Ctrl[4] = 6; Ctrl[9] = 7;
		Ctrl[7] = 4; Ctrl[8] = 5; Ctrl[10] = 8; Ctrl[A_MENU] = 9; Ctrl[A_SELECT] = 1; Ctrl[A_BACK] = 3;
	}
	else
	{
		Ctrl[0] = C_RT; Ctrl[1] = C_LT; Ctrl[2] = 0; Ctrl[3] = 1; Ctrl[4] = 2; Ctrl[9] = 3;
		Ctrl[7] = 5; Ctrl[8] = 4; Ctrl[10] = 6; Ctrl[A_MENU] = 7; Ctrl[A_SELECT] = 0; Ctrl[A_BACK] = 1;
	}
}

// Options > Gamepad's DEFAULTS (config variables' class defaults hold the ini's values: spelled out, as defaultproperties)
function SetDefaults()
{
	bEnabled = True;
	LookSpeedX = 1.0;
	LookSpeedY = 1.0;
	bInvertLook = False;
	LookDeadZone = 0.15;
	MoveDeadZone = 0.15;
	LookCurve = 2.0;
	TurnBoost = 1.6;
	bAimAssist = True;
	AimStrength = 0.6;
	AimSlowdown = 0.5;
	AimTracking = 0.6;
	AimPull = 0.3;
	AimRange = 3000;
	AimAngle = 6;
	StickScale = PlatformScale();
	SetButtonDefaults();
	SaveConfig();
}

// A control's name on the layout's pad: the Android layout says the Retroid Pocket's labels (its built-in controls report as
// an Xbox pad: the app's virtual joystick buttons RT A LT B RB LB X Y Back Start LS RS), Linux and Windows an Xbox pad's;
// buttons a layout has no name for, and the trigger axes, keep ControlName
function string ControlText(byte C)
{
	local string S;

	if (C >= NCTRL)
		return NoneText;
	if (C < C_DPAD)
	{
		if (Layout == 0)
			S = Word(AndroidButtons, C);
		else if (Layout == 1)
			S = Word(LinuxButtons, C);
		else if (Layout == 2)
			S = Word(WindowsButtons, C);
		if (S != "")
			return S;
	}
	return ControlName[C];
}

static function string Word(string S, int N)
{
	local int i;

	while (N > 0)
	{
		i = InStr(S, ",");
		if (i < 0)
			return "";
		S = Mid(S, i + 1);
		N--;
	}
	i = InStr(S, ",");
	if (i >= 0)
		S = Left(S, i);
	return S;
}

// ---------------------------------------------------------------------------------------------------------------- input

function bool Busy()
{
	return PlayerOwner == None || PlayerOwner.Player == None || PlayerOwner.Player.Console == None
		|| PlayerOwner.Player.Console.IsInState('Typing');
}

function bool InMenu()
{
	return PlayerOwner.bShowMenu && PlayerOwner.myHUD != None && PlayerOwner.myHUD.MainMenu != None;
}

event bool KeyEvent(Actor.EInputKey Key, Actor.EInputAction Action, float Delta)
{
	local int K, i;

	if (bDebug && Action != IST_Hold)
		Log("KhgPad: key" @ int(Key) @ int(Action) @ Delta);
	if (Key == IK_LeftMouse && class'KhgMenuTouch'.default.bEnabled && !Busy() && InMenu())
	{
		class'KhgMenuTouch'.static.Input(PlayerOwner.myHUD.MainMenu, Action);       // touch, also with the pad off
		return True;
	}
	if (!bEnabled || Busy())
		return False;
	K = Key;
	if (Action == IST_Axis)
	{
		if (K >= KEY_JOYX && K < KEY_JOYX + 4)
			i = K - KEY_JOYX;
		else if (K == KEY_JOYU || K == KEY_JOYU + 1)
			i = K - KEY_JOYU + 4;
		else
			return False;
		Raw[i] = Delta;
		if (Abs(Delta) > StickScale && Abs(Delta) < 100000.0)
			StickScale = Abs(Delta);
		if (Abs(Delta) > 0.25 * StickScale)
			LastPadTime = Now();
		Triggers();
		if (i == 1)
			Update();
		return True;
	}
	if (K >= KEY_JOY1 && K < KEY_JOY1 + 16)
	{
		i = K - KEY_JOY1;
		// SDLDrv (Linux, Android) hands the hat over as Joy13..Joy16: up, down, left, right (tools/patch_sdldrv_hat.py)
		if (Layout != 2 && i >= 12)
			i = C_DPAD + i - 12;
	}
	else if (K >= KEY_POV && K < KEY_POV + 4)
		i = C_DPAD + K - KEY_POV;
	else
		return False;
	// While a menu (or the game's console) takes the keys, 227 never sees the button held, so its polling sends the press
	// again every frame and no release: the presses stopping is the release then (Update).
	if (Action == IST_Press)
	{
		if (bDown[i] != 0)
			Repeating[i] = 1;
		else
			Control(i, True);
		SeenTime[i] = Now();
	}
	else if (Action == IST_Release)
	{
		Repeating[i] = 0;
		Control(i, False);
	}
	// Passed on: 227's SDLDrv and WinDrv poll the buttons and send a press while the input system does not hold the key
	// down, a release once it does; a swallowed press would come again every frame and its release never. The game's
	// JoyN key bindings are left out of the player's ini (make_game_data.py), so the input system does nothing else with it.
	return False;
}

// The trigger axes as two controls (pressed past a quarter of full deflection, released below a tenth: a desktop pad's
// trigger rests at -full on SDL, at 0 elsewhere).
function Triggers()
{
	local float L, R;

	if (Layout == 2)
	{
		L = FMax(Raw[2], 0);
		R = FMax(-Raw[2], 0);
	}
	else if (Layout == 1)
	{
		L = Raw[2];
		R = Raw[5];
	}
	else
	{
		L = Raw[2];
		R = Raw[3];
	}
	if (bDown[C_LT] == 0 && L > 0.25 * StickScale)
		Control(C_LT, True);
	else if (bDown[C_LT] != 0 && L < 0.1 * StickScale)
		Control(C_LT, False);
	if (bDown[C_RT] == 0 && R > 0.25 * StickScale)
		Control(C_RT, True);
	else if (bDown[C_RT] != 0 && R < 0.1 * StickScale)
		Control(C_RT, False);
}

function Control(int C, bool bPress)
{
	local int a;

	if ((bDown[C] != 0) == bPress)
		return;
	bDown[C] = byte(bPress);
	LastPadTime = Now();
	if (bPress && CaptureFor >= 0)
	{
		a = CaptureFor;
		CaptureFor = -1;
		Assign(a, C);
		return;
	}
	if (bPress && InMenu())
	{
		if (C == C_DPAD)
			MenuKey(EInputKey.IK_Up);
		else if (C == C_DPAD + 1)
			MenuKey(EInputKey.IK_Down);
		else if (C == C_DPAD + 2)
			MenuKey(EInputKey.IK_Left);
		else if (C == C_DPAD + 3)
			MenuKey(EInputKey.IK_Right);
		else if (C == Ctrl[A_SELECT])
			MenuKey(EInputKey.IK_Enter);
		else if (C == Ctrl[A_BACK] || C == Ctrl[A_MENU])
			MenuKey(EInputKey.IK_Escape);
		return;
	}
	if (!bPress && bRan[C] == 0)
		return;
	bRan[C] = byte(bPress);
	for (a = 0; a < A_SELECT; a++)
		if (Ctrl[a] == C)
		{
			if (a == A_MENU)
			{
				if (bPress && !InMenu())
					PlayerOwner.ConsoleCommand("ShowMenu");
			}
			else
				Run(a, bPress);
		}
}

// One control per action, one action per control among the game's (the menu's select and back may share a game button)
function Assign(int A, int C)
{
	local int i;

	for (i = 0; i < NACTIONS; i++)
		if (i != A && Ctrl[i] == C && (A < A_SELECT) == (i < A_SELECT))
			Ctrl[i] = NO_CTRL;
	Ctrl[A] = C;
	SaveConfig();
}

function MenuKey(byte K)
{
	if (PlayerOwner.myHUD != None && PlayerOwner.myHUD.MainMenu != None)
		PlayerOwner.myHUD.MainMenu.MenuProcessInput(K, 1);     // IST_Press
}

// An action as KHG's input aliases run it: "Button X" holds X while the control is down, "Axis aUp Speed=S" adds while
// it is held, any other command runs once when pressed.
function Run(int A, bool bPress)
{
	local string Cmd, Part;
	local int i;

	Cmd = ActionCommand[A];
	if (bDebug)
		Log("KhgPad: run" @ ActionName[A] @ bPress @ "at" @ PlayerOwner.Location @ "yaw" @ PlayerOwner.ViewRotation.Yaw);
	while (Cmd != "")
	{
		i = InStr(Cmd, "|");
		if (i < 0)
		{
			Part = Cmd;
			Cmd = "";
		}
		else
		{
			Part = Left(Cmd, i);
			Cmd = Mid(Cmd, i + 1);
		}
		while (Left(Part, 1) == " ")
			Part = Mid(Part, 1);
		while (Right(Part, 1) == " ")
			Part = Left(Part, Len(Part) - 1);
		if (Left(Caps(Part), 7) == "BUTTON ")
		{
			if (bPress)
				PlayerOwner.SetPropertyText(Mid(Part, 7), "1");
			else
				PlayerOwner.SetPropertyText(Mid(Part, 7), "0");
		}
		else if (Left(Caps(Part), 9) == "AXIS AUP ")
		{
			if (bPress)
				HeldUp += float(Mid(Part, InStr(Caps(Part), "SPEED=") + 6)) * 20.0;
			else
				HeldUp -= float(Mid(Part, InStr(Caps(Part), "SPEED=") + 6)) * 20.0;
		}
		else if (bPress && Part != "")
			RunCommand(Part);
	}
}

// As console commands, the ones that are also the names of input aliases (Fire, AltFire, Jump) would be the aliases, and those do
// nothing without a key: the pad did not fire or jump, nor restart the level after death (Dying.Fire). Called in the player's state.
function RunCommand(string Cmd)
{
	if (Cmd ~= "Fire")
		PlayerOwner.Fire(0);
	else if (Cmd ~= "AltFire")
		PlayerOwner.AltFire(0);
	else if (Cmd ~= "Jump")
		PlayerOwner.Jump(0);
	else
		PlayerOwner.ConsoleCommand(Cmd);
}

// ---------------------------------------------------------------------------------------------------------------- per frame

event bool PlayerTick(float DeltaTime)
{
	local float MoveX, MoveY, LookX, LookY, MoveMag, LookMag, Turn, Look, Boost;

	if (!bEnabled || PlayerOwner == None)
		return False;
	if (Busy())
	{
		ClearSticks();
		return False;
	}
	if (InMenu())
		return False;
	GetSticks(MoveX, MoveY, LookX, LookY);
	if (HeldUp != 0)
		PlayerOwner.aUp += HeldUp;
	MoveMag = Shape(MoveX, MoveY, MoveDeadZone, 1.0);
	LookMag = Shape(LookX, LookY, LookDeadZone, LookCurve);
	if (LookMag >= 0.9 && Abs(LookX) >= 0.8 * LookMag)
		BoostTime += DeltaTime;
	else
		BoostTime = 0;
	Boost = 1.0 + (FMax(TurnBoost, 1.0) - 1.0) * FClamp((BoostTime - 0.25) / 0.35, 0.0, 1.0);
	Turn = LookX * TURN_RATE * LookSpeedX * Boost;
	Look = -LookY * PITCH_RATE * LookSpeedY;
	if (bInvertLook)
		Look = -Look;
	AimAssist(DeltaTime, FMax(MoveMag, LookMag), Turn, Look);
	PlayerOwner.aStrafe += MoveX * MOVE_RATE;
	PlayerOwner.aBaseY -= MoveY * MOVE_RATE;
	PlayerOwner.aBaseX += Turn;
	PlayerOwner.aLookUp += Look;
	return False;
}

// Real time (Level.RealTimeSeconds goes on while the game is paused for its menus)
function float Now()
{
	return PlayerOwner.Level.RealTimeSeconds;
}

// Every frame of a pad, also while paused (227 polls the pad every frame and sends each axis, so JoyY's event is the tick:
// no render or tick event of the interaction comes while the menus are up): repeating presses that stopped are releases;
// the left stick in menus.
function Update()
{
	local int i;
	local float X, Y, LX, LY;

	for (i = 0; i < NCTRL; i++)
		if (bDown[i] != 0 && Repeating[i] != 0 && Now() - SeenTime[i] > 0.15)
		{
			Repeating[i] = 0;
			Control(i, False);
		}
	if (InMenu() && !Busy())
	{
		GetSticks(X, Y, LX, LY);
		if (bDebug && (Abs(X) > 0.3 || Abs(Y) > 0.3))
			Log("KhgPad: menu stick" @ X @ Y @ "now" @ Now() @ "repeat" @ RepeatTime @ RepeatKey);
		MenuStick(X, Y);
	}
	else
		RepeatKey = 0;
}

// The left stick in menus: an arrow key, repeated while held (after 0.4 s, then every 0.15 s)
function MenuStick(float X, float Y)
{
	local int K;

	if (Y < -0.6)
		K = EInputKey.IK_Up;
	else if (Y > 0.6)
		K = EInputKey.IK_Down;
	else if (X < -0.6)
		K = EInputKey.IK_Left;
	else if (X > 0.6)
		K = EInputKey.IK_Right;
	if (K == 0)
	{
		RepeatKey = 0;
		return;
	}
	if (K != RepeatKey)
	{
		RepeatKey = K;
		RepeatTime = Now() + 0.4;
		MenuKey(K);
	}
	else if (Now() >= RepeatTime)
	{
		RepeatTime = Now() + 0.15;
		MenuKey(K);
	}
}

function ClearSticks()
{
	local int i;

	for (i = 0; i < 6; i++)
		Raw[i] = 0;
}

// Sticks as -1..1 (full deflection 1; up negative, as the hardware reports it)
function GetSticks(out float MoveX, out float MoveY, out float LookX, out float LookY)
{
	MoveX = FClamp(Raw[0] / StickScale, -1.0, 1.0);
	MoveY = FClamp(Raw[1] / StickScale, -1.0, 1.0);
	if (Layout == 0)
	{
		LookX = Raw[4];
		LookY = Raw[5];
	}
	else if (Layout == 1)
	{
		LookX = Raw[3];
		LookY = Raw[4];
	}
	else
	{
		LookX = Raw[4];
		LookY = Raw[3];
	}
	LookX = FClamp(LookX / StickScale, -1.0, 1.0);
	LookY = FClamp(LookY / StickScale, -1.0, 1.0);
}

function float Shape(out float X, out float Y, float DeadZone, float Curve)
{
	local float Mag, M;

	Mag = Sqrt(X * X + Y * Y);
	if (Mag <= DeadZone || Mag < 0.0001)
	{
		X = 0;
		Y = 0;
		return 0;
	}
	M = FMin((Mag - DeadZone) / FMax(0.01, 1.0 - DeadZone), 1.0);
	if (Curve > 1.0)
		M = M ** Curve;
	X = X / Mag * M;
	Y = Y / Mag * M;
	return M;
}

// ---------------------------------------------------------------------------------------------------------------- aim assist
// (UGoldPadPlayer's: slowdown on a target, tracking its motion and a gentle pull while the player moves or looks; single
// player only, never in network games)

function AimAssist(float DeltaTime, float Activity, out float Turn, out float Look)
{
	local Pawn T;
	local vector Eye, Spot;
	local rotator Bearing;
	local float Slow, Strength, Rate;

	Slow = 1.0;
	if (bAimAssist && AimStrength > 0 && PlayerOwner.Level.NetMode == NM_Standalone && PlayerOwner.Health > 0
		&& PlayerOwner.Weapon != None && Now() - LastPadTime < 2.0)
		T = FindTarget(Eye, Spot);
	if (T != None)
	{
		Strength = FClamp(AimStrength, 0.0, 1.0);
		Bearing = rotator(Spot - Eye);
		if (bOnTarget)
			Slow = 1.0 - FClamp(AimSlowdown, 0.0, 0.9) * Strength;
		else
			Slow = 1.0 - 0.5 * FClamp(AimSlowdown, 0.0, 0.9) * Strength;
		Activity = FMin(1.0, Activity * 2.0);
		if (Activity > 0)
		{
			if (T == LastTarget)
			{
				YawRest += Clamp(Diff(Bearing.Yaw, LastBearing.Yaw), -2000, 2000) * AimTracking * Strength * Activity;
				PitchRest += Clamp(Diff(Bearing.Pitch, LastBearing.Pitch), -2000, 2000) * AimTracking * Strength * Activity;
			}
			Rate = FMin(1.0, AimPull * Strength * Activity * 4.0 * DeltaTime);
			YawRest += Diff(Bearing.Yaw, PlayerOwner.ViewRotation.Yaw) * Rate;
			PitchRest += Diff(Bearing.Pitch, PlayerOwner.ViewRotation.Pitch) * Rate;
			TurnView();
		}
	}
	LastTarget = T;
	LastBearing = Bearing;
	if (SlowFactor <= 0)
		SlowFactor = 1.0;
	SlowFactor += (Slow - SlowFactor) * FMin(1.0, DeltaTime * 12.0);
	Turn *= SlowFactor;
	Look *= SlowFactor;
}

function TurnView()
{
	local int Y, P;

	Y = int(YawRest);
	YawRest -= Y;
	PlayerOwner.ViewRotation.Yaw += Y;
	P = int(PitchRest);
	PitchRest -= P;
	if (P != 0)
		PlayerOwner.ViewRotation.Pitch = ClampPitch(PlayerOwner.ViewRotation.Pitch + P);
}

function int ClampPitch(int Pitch)
{
	Pitch = Pitch & 65535;
	if (Pitch > 18000 && Pitch < 32768)
		return 18000;
	if (Pitch >= 32768 && Pitch < 49152)
		return 49152;
	return Pitch;
}

function int Diff(int A, int B)
{
	local int D;

	D = (A - B) & 65535;
	if (D > 32767)
		D -= 65536;
	return D;
}

function Pawn FindTarget(out vector Eye, out vector AimSpot)
{
	local Pawn O, Best;
	local vector Dir, D, Spot;
	local float Dist, Ang, Size, Score, BestScore, Cone;

	Eye = PlayerOwner.Location;
	Eye.Z += PlayerOwner.EyeHeight;
	Dir = vector(PlayerOwner.ViewRotation);
	Cone = FClamp(AimAngle, 0.0, 45.0) * DEG;
	BestScore = 1000.0;
	for (O = PlayerOwner.Level.PawnList; O != None; O = O.nextPawn)
	{
		if (!IsEnemy(O))
			continue;
		Spot = O.Location;
		Spot.Z += 0.3 * O.CollisionHeight;
		D = Spot - Eye;
		Dist = VSize(D);
		if (Dist > AimRange || Dist < 1.0)
			continue;
		Ang = Acos(FClamp((D / Dist) dot Dir, -1.0, 1.0));
		Size = Atan(O.CollisionRadius / Dist);
		if (Ang > Cone + Size)
			continue;
		Score = Ang - Size;
		if (Score >= BestScore || !PlayerOwner.FastTrace(Spot, Eye))
			continue;
		Best = O;
		BestScore = Score;
		AimSpot = Spot;
		bOnTarget = Ang <= 1.15 * Size;
	}
	return Best;
}

function bool IsEnemy(Pawn O)
{
	local PlayerReplicationInfo Mine, Theirs;

	if (O == PlayerOwner || O.bDeleteMe || O.Health <= 0 || O.bHidden || !O.bCollideActors || O.IsA('Spectator'))
		return False;
	if (O.bIsPlayer)
	{
		Mine = PlayerOwner.PlayerReplicationInfo;
		Theirs = O.PlayerReplicationInfo;
		if (Theirs != None && Theirs.bIsSpectator)
			return False;
		if (PlayerOwner.Level.Game != None && PlayerOwner.Level.Game.bTeamGame && Mine != None && Theirs != None && Mine.Team == Theirs.Team)
			return False;
		return PlayerOwner.Level.Game == None || PlayerOwner.Level.Game.bDeathMatch;
	}
	if (O.AttitudeToPlayer > ATTITUDE_Fear && O.AttitudeToPlayer < ATTITUDE_Ignore)
		return True;
	return O.Enemy == PlayerOwner && O.AttitudeToPlayer < ATTITUDE_Friendly;
}

event NotifyLevelChange()
{
	local int a;

	for (a = 0; a < NCTRL; a++)
		if (bDown[a] != 0)
			Control(a, False);
	ClearSticks();
	SaveConfig();          // (StickScale as learnt)
}

defaultproperties
{
	bEnabled=True
	Layout=255
	Ctrl(0)=255
	Ctrl(1)=255
	Ctrl(2)=255
	Ctrl(3)=255
	Ctrl(4)=255
	Ctrl(5)=255
	Ctrl(6)=255
	Ctrl(7)=255
	Ctrl(8)=255
	Ctrl(9)=255
	Ctrl(10)=255
	Ctrl(11)=255
	Ctrl(12)=255
	Ctrl(13)=255
	LookSpeedX=1.0
	LookSpeedY=1.0
	LookDeadZone=0.15
	MoveDeadZone=0.15
	LookCurve=2.0
	TurnBoost=1.6
	bAimAssist=True
	AimStrength=0.6
	AimSlowdown=0.5
	AimTracking=0.6
	AimPull=0.3
	AimRange=3000
	AimAngle=6
	ActionCommand(0)="Button bFire | Fire"
	ActionCommand(1)="Button bAltFire | AltFire"
	ActionCommand(2)="Jump | Axis aUp Speed=+300.0"
	ActionCommand(3)="Button bDuck | Axis aUp Speed=-300.0"
	ActionCommand(4)="ActivateItem"
	ActionCommand(5)="NextItem"
	ActionCommand(6)="PrevItem"
	ActionCommand(7)="NextWeapon"
	ActionCommand(8)="PrevWeapon"
	ActionCommand(9)="ReloadWeapon"
	ActionCommand(10)="ShowScores"
	ActionName(0)="FIRE"
	ActionName(1)="ALT FIRE"
	ActionName(2)="JUMP"
	ActionName(3)="DUCK"
	ActionName(4)="USE ITEM"
	ActionName(5)="NEXT ITEM"
	ActionName(6)="PREVIOUS ITEM"
	ActionName(7)="NEXT WEAPON"
	ActionName(8)="PREVIOUS WEAPON"
	ActionName(9)="RELOAD"
	ActionName(10)="SCORES"
	ActionName(11)="MENU"
	ActionName(12)="MENU SELECT"
	ActionName(13)="MENU BACK"
	ControlName(0)="BUTTON 1"
	ControlName(1)="BUTTON 2"
	ControlName(2)="BUTTON 3"
	ControlName(3)="BUTTON 4"
	ControlName(4)="BUTTON 5"
	ControlName(5)="BUTTON 6"
	ControlName(6)="BUTTON 7"
	ControlName(7)="BUTTON 8"
	ControlName(8)="BUTTON 9"
	ControlName(9)="BUTTON 10"
	ControlName(10)="BUTTON 11"
	ControlName(11)="BUTTON 12"
	ControlName(12)="BUTTON 13"
	ControlName(13)="BUTTON 14"
	ControlName(14)="BUTTON 15"
	ControlName(15)="BUTTON 16"
	ControlName(16)="D-PAD UP"
	ControlName(17)="D-PAD DOWN"
	ControlName(18)="D-PAD LEFT"
	ControlName(19)="D-PAD RIGHT"
	ControlName(20)="LEFT TRIGGER"
	ControlName(21)="RIGHT TRIGGER"
	AndroidButtons="R2,A,L2,B,R1,L1,X,Y,SELECT,START,L3,R3"
	LinuxButtons="A,B,X,Y,LB,RB,BACK,START,GUIDE,LS,RS"
	WindowsButtons="A,B,X,Y,LB,RB,BACK,START,LS,RS"
	NoneText="NONE"
	Priority=100
	bKeyEvent=True
	bPlayerTick=True
	SlowFactor=1.0
}
