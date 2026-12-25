//=============================================================================
// KhgMenuScale (KHG on 227k): the menus' size, Audio/Video > MENU SIZE. The game lays its menus out by the screen's size but draws
// their text, sliders and icons at one fixed pixel size, made for 640x480: small on high resolutions and on small screens. The
// HUD classes draw the menu through Draw, which scales 227's canvas (PushCanvasScale): the menu lays itself out for a smaller
// screen and everything it draws is enlarged.
//   Percent 0   AUTO: the original 640x480 proportions (screen height / 480, and no narrower than 640)
//           100 as the game draws them, unscaled
//           125 150 ... up to what leaves the menu 400 lines (with fewer the game takes its low resolution fonts)
//=============================================================================
class KhgMenuScale expands Object
	config(User)
	abstract;

var config int Percent;
var bool bScaled;                       // while an enlarged menu is being drawn, by Factor, on a screen RealX wide
var float Factor, RealX;
var int MaxPercent;                     // the largest step for the screen last drawn on (class default, set by Draw)

const STEP = 25;

// (227 hands the HUD a canvas already scaled by its HUD Scale, 2 in some of its settings templates: the screen is what counts here,
// and the menus' scale replaces the HUD's)
static final function Draw(Menu M, Canvas C)
{
	local float F, Big, Edge, RealY, OldX, OldY;

	class'KhgMenuTouch'.static.Begin(M, C);
	OldX = C.ClipX;
	OldY = C.ClipY;
	default.RealX = OldX * C.ScaleFactor;
	RealY = OldY * C.ScaleFactor;
	Big = FMin(RealY / 401.0, default.RealX / 534.0);
	default.MaxPercent = Max(100, STEP * int(Big * 100.0 / STEP));
	if (default.Percent <= 0)
		F = FMin(RealY / 480.0, default.RealX / 640.0);
	else
		F = FMin(default.Percent / 100.0, Big);
	if (F < 1.01)
	{
		if (C.ScaleFactor < 1.01)
		{
			M.DrawMenu(C);
			return;
		}
		C.PushCanvasScale(1.0, True);
		M.DrawMenu(C);
		C.PopCanvasScale();
		C.SetOrigin(0, 0);
		C.SetClip(OldX, OldY);
		return;
	}
	default.bScaled = True;
	default.Factor = F;
	C.PushCanvasScale(F, True);
	Edge = int(C.ClipX) * F;
	M.DrawMenu(C);
	C.PopCanvasScale();
	// 227 rounds the scaled width down and clips there: the last pixels at the right, beside the dark frame, black
	if (default.RealX - Edge >= 0.5 && KlingonMenu(M) != None)
	{
		C.PushCanvasScale(1.0, True);
		C.SetOrigin(0, 0);              // (the menus' help panel leaves its own origin and clip)
		C.SetClip(default.RealX, RealY);
		C.Style = 1;
		C.DrawColor.R = 0;
		C.DrawColor.G = 0;
		C.DrawColor.B = 0;
		C.SetPos(int(Edge), 0);
		C.DrawTile(KlingonMenu(M).MenuBck1[0], default.RealX - int(Edge), RealY, 0, 0, 1, 1);
		C.DrawColor = C.Default.DrawColor;
		C.PopCanvasScale();
	}
	C.SetOrigin(0, 0);
	C.SetClip(OldX, OldY);
	default.bScaled = False;
}

// The canvas's width (227 rounds a scaled canvas's ClipX down: the background would miss the right edge)
static final function float Width(Canvas C)
{
	if (default.bScaled)
		return default.RealX / default.Factor;
	return C.ClipX;
}

// V moved to the nearest whole pixel of the screen
static final function float Snap(float V)
{
	if (default.bScaled)
		return int(V * default.Factor + 0.5) / default.Factor;
	return int(V + 0.5);
}

// S in font Fo, unwrapped, is at most Width wide
static final function bool Fits(Canvas C, string S, Font Fo, float Width)
{
	local Font Old;
	local float XL, YL;

	Old = C.Font;
	C.Font = Fo;
	C.TextSize(S, XL, YL);
	C.Font = Old;
	return XL <= Width;
}

// AUTO, 100%, 125%, ... the largest, AUTO again
static final function Change(int Dir)
{
	local int P, Biggest;

	Biggest = Max(100, default.MaxPercent);
	P = Min(default.Percent, Biggest);
	if (Dir > 0)
	{
		if (P <= 0)
			P = 100;
		else if (P >= Biggest)
			P = 0;
		else
			P = Min(P + STEP, Biggest);
	}
	else
	{
		if (P <= 0)
			P = Biggest;
		else if (P <= 100)
			P = 0;
		else
			P = Max(P - STEP, 100);
	}
	default.Percent = P;
	StaticSaveConfig();
}

static final function string StateText()
{
	if (default.Percent <= 0)
		return "AUTO";
	return Min(default.Percent, Max(100, default.MaxPercent)) $ "%";
}

defaultproperties
{
	Percent=0
	MaxPercent=100
}
