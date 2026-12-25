//=============================================================================
// KhgMenuTouch (KHG on 227k): the game's menus worked by touch. They know only keys; the Android app sends a menu touch as the
// mouse (position and left button). The menus note where they draw their rows (List, Values, Slider: edits.py), a touch moves
// the selection to the row under the finger, and lifting the finger uses that row:
//   on its name   as Enter; where Enter does nothing as Right (a value that only the arrow keys change)
//   on its value  as Left or Right, by the half touched; where they do nothing as Enter
// Lifting it beside the rows does nothing, so a wrong touch can be slid away. Only with bEnabled, which the app writes into the player's ini
// at every start: on a PC the mouse stays what it was. Everything is static, in the class defaults (as KhgMenuScale).
//=============================================================================
class KhgMenuTouch expands Object
	config(User)
	abstract;

var config bool bEnabled;
var config bool bDebug;

// the list the menu Shown drew last, in pixels of the screen
var name Shown;
var float Top, Step, ValueX, Mid, CenterX, Scaling;
var int First, Rows, MidRow;
var bool bCentered, bHeld;

// Every frame before the menu is drawn (KhgMenuScale.Draw)
static final function Begin(Menu M, Canvas C)
{
	if (!default.bEnabled)
		return;
	if (M.Name != default.Shown)
		default.bHeld = False;
	else if (default.bHeld)
		Track(M);
	default.Shown = M.Name;
	default.Rows = 0;
	default.ValueX = 0;
	default.MidRow = 0;
	default.bCentered = False;
}

// Num rows from row FirstRow + 1 on, the first at Y, Spacing apart (canvas units)
static final function List(Canvas C, float Y, float Spacing, int FirstRow, int Num, bool bCenter)
{
	if (!default.bEnabled)
		return;
	default.Scaling = C.ScaleFactor;
	default.Top = Y * C.ScaleFactor;
	default.Step = Spacing * C.ScaleFactor;
	default.First = FirstRow;
	default.Rows = Num;
	default.bCentered = bCenter;
	default.CenterX = C.ClipX * 0.5 * C.ScaleFactor;
}

// The same for the column of values, which starts at X
static final function Values(KlingonMenu M, Canvas C, float X, float Y, float Spacing, int FirstRow, int Num, bool bCenter)
{
	local float XL, YL;

	if (!default.bEnabled)
		return;
	List(C, Y, Spacing, FirstRow, Num, bCenter);
	if (bCenter)
		return;
	default.ValueX = X * C.ScaleFactor;
	if (M.Selection < 0 || M.Selection >= 24 || M.MenuValues[M.Selection] == "")
		return;
	C.TextSize(M.MenuValues[M.Selection], XL, YL);
	default.Mid = (X + 0.5 * XL) * C.ScaleFactor;
	default.MidRow = M.Selection;
}

// A slider for row MenuPos + 1 was drawn from X up to the canvas's position
static final function Slider(KlingonMenu M, Canvas C, float X, int MenuPos)
{
	if (!default.bEnabled || M.Selection != MenuPos + 1)
		return;
	default.Mid = 0.5 * (X + C.CurX) * C.ScaleFactor;
	default.MidRow = M.Selection;
}

// The row at the pointer, 0: none
static final function int RowAt(Menu M, Player P)
{
	local int i;

	if (default.Rows <= 0 || default.Step <= 0 || P.WindowsMouseY < default.Top)
		return 0;
	i = int((P.WindowsMouseY - default.Top) / default.Step);
	if (i >= default.Rows)
		return 0;
	i += default.First + 1;
	if (i > M.MenuLength)
		return 0;
	if (KlingonMenuAVI(M) == None && i < 24 && M.MenuList[i] == "" && (KlingonMenu(M) == None || KlingonMenu(M).MenuValues[i] == ""))
		return 0;
	return i;
}

static final function Track(Menu M)
{
	local int Row;

	if (M.PlayerOwner == None || M.PlayerOwner.Player == None)
		return;
	Row = RowAt(M, M.PlayerOwner.Player);
	if (Row <= 0 || Row == M.Selection)
		return;
	M.Selection = Row;
	if (KlingonMenu(M) != None)
		M.PlayerOwner.PlaySound(KlingonMenu(M).MenuSnd[5],, 2.0);
}

// The left mouse button while the menu M is up: every event of it is ours
static final function Input(Menu M, byte Action)
{
	local Console Con;

	if (M.PlayerOwner == None || M.PlayerOwner.Player == None)
		return;
	Con = M.PlayerOwner.Player.Console;
	if (default.bDebug)
		Log("KhgMenuTouch:" @ M.Class.Name @ "action" @ Action @ "at" @ M.PlayerOwner.Player.WindowsMouseX @ M.PlayerOwner.Player.WindowsMouseY
			@ "row" @ RowAt(M, M.PlayerOwner.Player) @ "top" @ default.Top @ "step" @ default.Step @ "rows" @ default.First @ default.Rows
			@ "values" @ default.ValueX @ "mid" @ default.Mid @ default.MidRow @ "shown" @ default.Shown @ Con.GetStateName());
	if (Action == 1)                        // IST_Press
	{
		// (a name being typed, a key being chosen: for the keyboard)
		default.bHeld = M.Name == default.Shown && !Con.IsInState('MenuTyping') && !Con.IsInState('KeyMenuing');
		if (default.bHeld)
			Track(M);
	}
	else if (Action == 3 && default.bHeld)  // IST_Release
	{
		default.bHeld = False;
		if (M.Name == default.Shown)
			Use(M, M.PlayerOwner.Player.WindowsMouseX, M.PlayerOwner.Player.WindowsMouseY, RowAt(M, M.PlayerOwner.Player));
	}
}

static final function Use(Menu M, float X, float Y, int Row)
{
	local KlingonMenu K;
	local float Half;

	K = KlingonMenu(M);
	if (K == None)
		return;
	if (Row <= 0)
	{
		if (KlingonMenuCredit(K) != None)
			K.MenuProcessInput(EInputKey.IK_Enter, 1);
		else if (KlingonMenuSave(K) != None && KlingonMenuSave(K).OverWrite)
			K.MenuProcessInput(EInputKey.IK_Right, 1);      // "overwrite save game?": yes or no
		else if ((KlingonMenuKeyboard(K) != None || KlingonMenuAVI(K) != None) && default.Rows > 0 && X < 100 * K.XRatio * Scale())
			Page(K, Y);
		return;
	}
	Track(M);
	Half = default.Mid;
	if (default.MidRow != K.Selection)
		Half = default.ValueX + 30 * K.XRatio * Scale();
	if (KlingonMenuQuit(K) != None && default.ValueX > 0 && X >= default.ValueX)
	{
		// [YES] NO: the one touched is the answer
		if (X < Half)
			K.MenuProcessInput(EInputKey.IK_Y, 1);
		else
			K.MenuProcessInput(EInputKey.IK_N, 1);
		K.MenuProcessInput(EInputKey.IK_Enter, 1);
		return;
	}
	if (default.ValueX > 0 && X >= default.ValueX - 8 * Scale())
	{
		if (!Press(K, X < Half))
			Enter(K);
	}
	else if (!Enter(K))
		Press(K, default.bCentered && X < default.CenterX);
}

static final function bool Enter(KlingonMenu K)
{
	K.KhgDid = True;                        // (menus that handle a key themselves say nothing)
	K.MenuProcessInput(EInputKey.IK_Enter, 1);
	return K.KhgDid;
}

static final function bool Press(KlingonMenu K, bool bLeft)
{
	K.KhgDid = True;
	if (bLeft)
		K.MenuProcessInput(EInputKey.IK_Left, 1);
	else
		K.MenuProcessInput(EInputKey.IK_Right, 1);
	return K.KhgDid;
}

// The arrows left of the two lists of several pages (12 rows each): the upper one a page back, the lower one a page on
static final function Page(KlingonMenu K, float Y)
{
	if (Y < 310 * K.YRatio * Scale())
		return;
	if (Y < 341 * K.YRatio * Scale())
		K.Selection = Max(1, default.First - 11);
	else if (default.First + 13 <= K.MenuLength)
		K.Selection = default.First + 13;
	else
		return;
	K.PlayerOwner.PlaySound(K.MenuSnd[5],, 2.0);
	K.MenuProcessInput(EInputKey.IK_None, 1);       // (these two take their page from the selection)
}

// Canvas units to pixels, as the list was drawn
static final function float Scale()
{
	return default.Scaling;
}

defaultproperties
{
	Scaling=1.0
}
