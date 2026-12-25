//=============================================================================
// KlingonMenuGamepadButtons (KHG on 227k): Options > Gamepad > Buttons. One row per action with the pad control that does it;
// Enter (or the pad's MENU SELECT) waits for a pad button, trigger or D-pad direction and gives it that action (KhgPad.Assign:
// a control does one game action; MENU SELECT and MENU BACK may share one with the game's). Escape cancels the wait.
//=============================================================================
class KlingonMenuGamepadButtons extends KlingonMenu;

var KhgPad Pad;
var localized string PressText;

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

function MenuProcessInput(byte KeyNum, byte ActionNum)
{
	if (GetPad() != None && Pad.CaptureFor >= 0)
	{
		if (KeyNum == EInputKey.IK_Escape)
		{
			Pad.CaptureFor = -1;
			PlayerOwner.PlaySound(MenuSnd[1],, 2.0);
		}
		return;              // the pad's next control is the answer (KhgPad.Control)
	}
	Super.MenuProcessInput(KeyNum, ActionNum);
}

function bool ProcessSelection()
{
	if (GetPad() == None)
		return false;
	Pad.CaptureFor = Selection - 1;
	return true;
}

function ExitMenuCleanup()
{
	if (Pad != None)
		Pad.CaptureFor = -1;
}

event Destroyed()
{
	ExitMenuCleanup();
	Super.Destroyed();
}

function DrawMenu(canvas Canvas)
{
	local int i;

	DrawBackGround(Canvas, false);
	if (GetPad() != None)
		for (i = 0; i < MenuLength; i++)
		{
			if (Pad.CaptureFor == i)
				MenuValues[i + 1] = PressText;
			else
				MenuValues[i + 1] = Pad.ControlText(Pad.Ctrl[i]);
			MenuList[i + 1] = Pad.ActionName[i];
		}
	KDrawList(Canvas, 0, 0);
	KDrawChangeList(Canvas, 400, 0);
	KDrawHelpPanel(Canvas);
}

defaultproperties
{
	MenuLength=14
	MenuTitle="GAMEPAD BUTTONS"
	PressText="PRESS A PAD BUTTON..."
	HelpMessage(1)="HIT ENTER, THEN PRESS THE PAD BUTTON OR TRIGGER THAT FIRES. ESCAPE CANCELS."
	HelpMessage(2)="HIT ENTER, THEN PRESS THE PAD BUTTON OR TRIGGER FOR THE ALTERNATE FIRE."
	HelpMessage(3)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT JUMPS."
	HelpMessage(4)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT DUCKS (HOLD IT)."
	HelpMessage(5)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT USES THE SELECTED ITEM."
	HelpMessage(6)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT SELECTS THE NEXT ITEM."
	HelpMessage(7)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT SELECTS THE PREVIOUS ITEM."
	HelpMessage(8)="HIT ENTER, THEN PRESS THE PAD BUTTON FOR THE NEXT WEAPON."
	HelpMessage(9)="HIT ENTER, THEN PRESS THE PAD BUTTON FOR THE PREVIOUS WEAPON."
	HelpMessage(10)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT RELOADS."
	HelpMessage(11)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT SHOWS THE SCORES."
	HelpMessage(12)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT OPENS AND CLOSES THE MENU (START)."
	HelpMessage(13)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT CHOOSES IN MENUS."
	HelpMessage(14)="HIT ENTER, THEN PRESS THE PAD BUTTON THAT GOES BACK IN MENUS."
}
