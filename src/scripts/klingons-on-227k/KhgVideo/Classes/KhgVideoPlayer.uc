//=============================================================================
// KhgVideoPlayer: the game's `playavi` console command on 227k. KlingonPlayer.PlayAVI spawns this, sets Args and triggers it
// (src/scripts/klingons-on-227k/edits.py). Args is what the game's scripts send to its WinDrv.dll: up to five pairs
// "<file> <flag>". The order of clips follows WinDrv.dll's UWindowsViewport::PlayAVI (docs/PHASE0_RESULTS.md, "Native code"):
//   flag Y or C: the communicator screen opens if it is not open: buffer.avi, then buildup.avi unless the flag is C;
//   flag N or T: the communicator screen is closed;
//   the file plays unless it is "None";
//   after an entry whose flag is not C, with the communicator screen open: breakdn.avi.
// The entry's own clip is colour-keyed when its flag is Y or T (RenderStreamToSurface's mode 0): drawn over the comm screen
// (Y; the comm screen's last picture is kept) or over black (T: the comm screen closed). The others are opaque.
// The clips play in a KhgVideoScreen (a PlayerInteraction: drawn over the view, the game paused meanwhile).
//=============================================================================
class KhgVideoPlayer extends Info;

var string Args;
var bool bCommOpen;

function Trigger( Actor Other, Pawn EventInstigator )
{
	local PlayerPawn P;
	local KhgVideoScreen S;
	local string Clips[24], File, Flag, Rest;
	local int Modes[24];
	local int i, n;

	P = PlayerPawn(Owner);
	if ( P == None )
		P = PlayerPawn(EventInstigator);
	Rest = Args;
	for ( i = 0; i < 5; i++ )
	{
		File = NextWord(Rest); Flag = Caps(NextWord(Rest));
		if ( File == "" )
			break;
		if ( (Flag == "Y" || Flag == "C") && !bCommOpen )
		{
			Clips[n++] = "buffer";
			if ( Flag != "C" )
				Clips[n++] = "buildup";
			bCommOpen = true;
		}
		else if ( Flag == "N" || Flag == "T" )
			bCommOpen = false;
		if ( !(File ~= "None") )
		{
			if ( Flag == "Y" || Flag == "T" )
				Modes[n] = 1;
			if ( bCommOpen )
				Modes[n] += 2;
			Clips[n++] = BaseName(File);
		}
		if ( Flag != "C" && bCommOpen )
			Clips[n++] = "breakdn";
	}
	if ( P != None && n > 0 )
	{
		// transient: a PlayerInteraction made with `new(Outer)` is written into savegames
		S = new(P.Outer, 'None', RF_Transient) class'KhgVideoScreen';
		S.Start(P, Clips, Modes, n);
	}
	Destroy();
}

static function string NextWord( out string S )
{
	local int i;
	local string W;

	while ( Left(S, 1) == " " )
		S = Mid(S, 1);
	i = InStr(S, " ");
	if ( i < 0 ) { W = S; S = ""; }
	else { W = Left(S, i); S = Mid(S, i + 1); }
	return W;
}

// "Avi\Brief03a.avi" -> "brief03a" (the converted files are named in lower case)
static function string BaseName( string F )
{
	local int i;

	F = Locs(F);
	for ( i = InStr(F, "\\"); i >= 0; i = InStr(F, "\\") ) F = Mid(F, i + 1);
	for ( i = InStr(F, "/"); i >= 0; i = InStr(F, "/") ) F = Mid(F, i + 1);
	if ( Right(F, 4) == ".avi" )
		F = Left(F, Len(F) - 4);
	return F;
}

defaultproperties
{
	RemoteRole=ROLE_None
}
