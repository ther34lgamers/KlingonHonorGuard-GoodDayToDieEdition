//=============================================================================
// KhgRenderer (KHG on 227k): Audio/Video > RENDERER, as 227's own Preferences > Video > Video Driver (which KHG's menus do not have): the
// render devices of this engine, SETGAMERENDERDEVICE for the chosen one and a restart of the game, after a second Enter. Everything is static (class defaults, as KhgMenuScale).
//=============================================================================
class KhgRenderer expands Object
	abstract;

const MAXDEV = 16;

var string Dev[16];                     // Package.Class
var int Num, Chosen, Current;
var bool bAsk;                          // Enter was pressed once
var localized string AskText;

// When the menu opens: the devices the .int files name whose library this engine has
static final function Open(PlayerPawn P)
{
	local string Entry, Desc, Libs, L, S;
	local int i;

	default.Num = 0;
	default.Current = -1;
	default.bAsk = False;
	Libs = ";";
	foreach P.AllLibaries(L, 0)
		Libs = Libs $ Caps(L) $ ";";
	L = CurrentDevice(P);
	foreach P.IntDescIterator("Engine.RenderDevice", Entry, Desc, True)
	{
		i = InStr(Entry, ".");
		if (i <= 0 || default.Num >= MAXDEV || Entry ~= "Engine.NullRenderDevice")
			continue;
		S = Caps(Left(Entry, i));
		if (!(Entry ~= L) && InStr(Libs, (";" $ S $ ";")) < 0)
			continue;
		default.Dev[default.Num] = Entry;
		if (Entry ~= L)
			default.Current = default.Num;
		default.Num++;
	}
	if (default.Current < 0 && default.Num < MAXDEV && L != "")
	{
		default.Current = default.Num;
		default.Dev[default.Num] = L;
		default.Num++;
	}
	default.Chosen = default.Current;
	Log("KhgRenderer:" @ L @ "of" @ default.Num);
}

static final function string CurrentDevice(PlayerPawn P)
{
	local string S;
	local int i;

	S = P.ConsoleCommand("get ini:Engine.Engine.GameRenderDevice Class");      // Class'Package.Class'
	i = InStr(S, "'");
	if (i < 0)
		return "";
	S = Mid(S, i + 1);
	i = InStr(S, "'");
	if (i >= 0)
		S = Left(S, i);
	return S;
}

static final function bool Change(int Dir)
{
	default.bAsk = False;
	if (default.Num < 2)
		return False;
	default.Chosen = (default.Chosen + default.Num + Dir) % default.Num;
	return True;
}

// Enter: False where there is nothing to do (the device in use is the chosen one)
static final function bool Enter(PlayerPawn P)
{
	if (default.Chosen < 0 || default.Chosen == default.Current)
		return False;
	if (!default.bAsk)
	{
		default.bAsk = True;
		return True;
	}
	default.bAsk = False;
	Log("KhgRenderer: restarting with" @ default.Dev[default.Chosen]);
	P.SaveConfig();
	if (P.myHUD != None)
		P.myHUD.SaveConfig();
	P.ConsoleCommand("SETGAMERENDERDEVICE" @ default.Dev[default.Chosen]);
	// Windows: 227's RELAUNCH (without arguments it would start without KHG's settings; the first must begin with "-": another word would
	// be the map). Android: the app sees it and starts the game again. Linux: RELAUNCH leaves a stuck copy of the engine and starts a new
	// one without its arguments, so the game quits and its launcher, which sees another device in KHG.ini, starts it again.
	if (class'KhgMenuTouch'.default.bEnabled || InStr(Caps(string(P.Player.Class)), "WINDRV.") == 0)
		P.ConsoleCommand("RELAUNCH -ini=KHG.ini -userini=KHGUser.ini");
	else
		P.ConsoleCommand("EXIT");
	return True;
}

// Another row was selected: a half given answer is none
static final function Leave()
{
	default.bAsk = False;
}

static final function string StateText()
{
	if (default.bAsk)
		return default.AskText;
	if (default.Chosen < 0 || default.Chosen >= default.Num)
		return "";
	return DeviceName(default.Dev[default.Chosen]);
}

static final function string DeviceName(string S)
{
	local int i;

	i = InStr(S, ".");
	if (i > 0)
		S = Left(S, i);
	if (S ~= "XOpenGLDrv")
		return "XOPENGL";
	if (S ~= "OpenGLDrv")
		return "OPENGL";
	if (S ~= "SoftDrv")
		return "SOFTWARE";
	if (S ~= "NabGpuDrv")
		return "GPU";
	if (S ~= "D3D9Drv")
		return "DIRECT3D 9";
	if (S ~= "D3DDrv")
		return "DIRECT3D 7";
	if (S ~= "ICBINDx11Drv")
		return "DIRECT3D 11";
	if (S ~= "GlideDrv")
		return "GLIDE";
	return Caps(S);
}

defaultproperties
{
	Current=-1
	Chosen=-1
	AskText="RESTART? ENTER"
}
