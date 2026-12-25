//=============================================================================
// KlingonMenuGamepad (KHG on 227k): Options > Gamepad, in the game's own menu style. The settings are KhgPad's (the player's ini,
// [Klingons.KhgPad]); BUTTONS opens KlingonMenuGamepadButtons. Left and right change a value, Enter toggles or opens.
//=============================================================================
class KlingonMenuGamepad extends KlingonMenu;

var KhgPad Pad;
var localized string LayoutName[3];
var localized string AimName[4];
var localized string YesText, NoText, OpenText;

function PostBeginPlay()
{
	Super.PostBeginPlay();
	Selection = 1;
}

function KhgPad GetPad()
{
	if (Pad == None)
		Pad = class'KhgPad'.static.Attach(PlayerOwner);
	return Pad;
}

function int AimLevel()
{
	if (!Pad.bAimAssist || Pad.AimStrength <= 0)
		return 0;
	if (Pad.AimStrength < 0.45)
		return 1;
	if (Pad.AimStrength < 0.8)
		return 2;
	return 3;
}

function SetAimLevel(int L)
{
	L = Clamp(L, 0, 3);
	Pad.bAimAssist = L > 0;
	if (L == 1)
		Pad.AimStrength = 0.3;
	else if (L == 2)
		Pad.AimStrength = 0.6;
	else if (L == 3)
		Pad.AimStrength = 1.0;
}

function bool Change(int D)
{
	if (GetPad() == None)
		return false;
	switch (Selection)
	{
		case 1: Pad.bEnabled = !Pad.bEnabled; break;
		case 2: Pad.Layout = (Pad.Layout + 3 + D) % 3; Pad.StickScale = Pad.PlatformScale(); break;
		case 3: Pad.LookSpeedX = FClamp(Pad.LookSpeedX + 0.25 * D, 0.25, 4.0); break;
		case 4: Pad.LookSpeedY = FClamp(Pad.LookSpeedY + 0.25 * D, 0.25, 4.0); break;
		case 5: Pad.bInvertLook = !Pad.bInvertLook; break;
		case 6: Pad.LookDeadZone = FClamp(Pad.LookDeadZone + 0.05 * D, 0.0, 0.5); break;
		case 7: Pad.MoveDeadZone = FClamp(Pad.MoveDeadZone + 0.05 * D, 0.0, 0.5); break;
		case 8: Pad.LookCurve = FClamp(Pad.LookCurve + 0.25 * D, 1.0, 3.0); break;
		case 9: SetAimLevel(AimLevel() + D); break;
		default: return false;
	}
	Pad.SaveConfig();
	return true;
}

function bool ProcessLeft()
{
	return Change(-1);
}

function bool ProcessRight()
{
	return Change(1);
}

function bool ProcessSelection()
{
	local Menu ChildMenu;

	if (GetPad() == None)
		return false;
	if (Selection == 10)
	{
		ChildMenu = spawn(class'KlingonMenuGamepadButtons', owner);
		HUD(Owner).MainMenu = ChildMenu;
		ChildMenu.ParentMenu = self;
		ChildMenu.PlayerOwner = PlayerOwner;
		return true;
	}
	if (Selection == 11)
	{
		Pad.SetDefaults();
		return true;
	}
	if (Selection == 1 || Selection == 5)
		return Change(1);
	return false;
}

function string Num(float F)
{
	local string S;

	S = string(int(F * 100 + 0.5));
	while (Len(S) < 3)
		S = "0" $ S;
	return Left(S, Len(S) - 2) $ "." $ Right(S, 2);
}

function string YesNo(bool B)
{
	if (B)
		return YesText;
	return NoText;
}

function DrawMenu(canvas Canvas)
{
	DrawBackGround(Canvas, false);
	if (GetPad() != None)
	{
		MenuValues[1] = YesNo(Pad.bEnabled);
		MenuValues[2] = LayoutName[Min(Pad.Layout, 2)];
		MenuValues[3] = Num(Pad.LookSpeedX);
		MenuValues[4] = Num(Pad.LookSpeedY);
		MenuValues[5] = YesNo(Pad.bInvertLook);
		MenuValues[6] = string(int(Pad.LookDeadZone * 100 + 0.5)) $ "%";
		MenuValues[7] = string(int(Pad.MoveDeadZone * 100 + 0.5)) $ "%";
		MenuValues[8] = Num(Pad.LookCurve);
		MenuValues[9] = AimName[AimLevel()];
		MenuValues[10] = OpenText;
		MenuValues[11] = "";
	}
	KDrawList(Canvas, 0, 0);
	KDrawChangeList(Canvas, 400, 0);
	KDrawHelpPanel(Canvas);
}

defaultproperties
{
	MenuLength=11
	MenuTitle="GAMEPAD"
	MenuList(1)="GAMEPAD"
	MenuList(2)="CONTROLLER"
	MenuList(3)="LOOK SPEED"
	MenuList(4)="LOOK UP/DOWN SPEED"
	MenuList(5)="INVERT LOOK"
	MenuList(6)="LOOK DEAD ZONE"
	MenuList(7)="MOVE DEAD ZONE"
	MenuList(8)="LOOK CURVE"
	MenuList(9)="AIM ASSIST"
	MenuList(10)="BUTTONS"
	MenuList(11)="DEFAULTS"
	HelpMessage(1)="USE A GAMEPAD: THE LEFT STICK MOVES, THE RIGHT STICK LOOKS, ITS BUTTONS AS SET UNDER BUTTONS. NO: THE PAD GOES TO THE KEY BINDINGS."
	HelpMessage(2)="HOW THIS SYSTEM REPORTS THE PAD'S STICKS AND TRIGGERS. CHANGE IT IF LOOKING OR THE TRIGGERS DO NOT WORK."
	HelpMessage(3)="HOW FAST THE RIGHT STICK TURNS YOU."
	HelpMessage(4)="HOW FAST THE RIGHT STICK LOOKS UP AND DOWN."
	HelpMessage(5)="PUSHING THE RIGHT STICK UP LOOKS DOWN."
	HelpMessage(6)="HOW FAR THE RIGHT STICK MOVES BEFORE YOU LOOK (FOR A STICK THAT DRIFTS)."
	HelpMessage(7)="HOW FAR THE LEFT STICK MOVES BEFORE YOU WALK."
	HelpMessage(8)="1.00: LOOKING FOLLOWS THE STICK EVENLY. HIGHER: FINER AIM NEAR THE CENTER, FAST TURNS AT THE EDGE."
	HelpMessage(9)="SLOWS AND GUIDES THE VIEW ON ENEMIES WHILE YOU AIM WITH THE STICK. SINGLE PLAYER ONLY."
	HelpMessage(10)="CHOOSE WHICH PAD BUTTON DOES WHAT."
	HelpMessage(11)="HIT ENTER TO RESET ALL GAMEPAD SETTINGS AND BUTTONS."
	LayoutName(0)="RETROID / ANDROID"
	LayoutName(1)="LINUX"
	LayoutName(2)="WINDOWS"
	AimName(0)="OFF"
	AimName(1)="LOW"
	AimName(2)="MEDIUM"
	AimName(3)="HIGH"
	YesText="YES"
	NoText="NO"
	OpenText="ENTER"
}
