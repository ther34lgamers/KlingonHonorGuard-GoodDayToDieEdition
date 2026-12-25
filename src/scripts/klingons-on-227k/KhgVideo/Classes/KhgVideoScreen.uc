//=============================================================================
// KhgVideoScreen: plays a list of clips over the view (KhgVideoPlayer makes it). The game is paused meanwhile, as WinDrv.dll's
// player stopped it; the clips are drawn from PostRender, which the engine calls while paused, scaled to fit the screen on
// black. Escape (Start on the Android app) skips the rest, Space, Enter or a pad button the current clip (the original could not be skipped; the comm screen clips
// are short). The picture comes from KhgVideo (native), the sound is the clip's Ogg played on the player.
//=============================================================================
class KhgVideoScreen extends PlayerInteraction
	config(KHG);

var config string VideoFolder;    // where convert-videos.sh put <clip>.mpg and <clip>.ogg, relative to the engine's folder
var string Clips[24];
var int Modes[24];                 // KhgVideo.Open's Mode per clip (KhgVideoPlayer)
var int NumClips, Current, SoundId;
var KhgVideo Video;
var bool bPausedByUs, bDone;
var string SavedPausedMessage;     // the console's "PAUSED", blank while a video plays
var texture Black;              // drawn in black under the picture

function Start( PlayerPawn P, string InClips[24], int InModes[24], int N )
{
	local int i;

	PlayerOwner = P;
	for ( i = 0; i < N; i++ )
	{
		Clips[i] = InClips[i];
		Modes[i] = InModes[i];
	}
	NumClips = N;
	Current = -1;
	Video = new(None) class'KhgVideo';
	// insert first, so the view and the HUD are not drawn under the video
	NextInteraction = P.LocalInteractions;
	P.LocalInteractions = self;
	if ( P.Level.Pauser == "" && P.Level.NetMode == NM_Standalone )
	{
		P.Level.Pauser = "KhgVideo";
		bPausedByUs = true;
		if ( P.Player != None && P.Player.Console != None )
		{
			SavedPausedMessage = P.Player.Console.PausedMessage;
			P.Player.Console.PausedMessage = "";
		}
	}
	NextClip();
}

function NextClip()
{
	if ( SoundId != 0 )
		PlayerOwner.StopSound(SoundId);
	SoundId = 0;
	Video.Close();
	while ( ++Current < NumClips )
	{
		if ( Video.Open(VideoFolder, Clips[Current], Modes[Current]) )
		{
			if ( Video.Audio != None )
				SoundId = PlayerOwner.PlaySound(Video.Audio, SLOT_Interface, 1.0, false, 100000.0, 1.0);
			return;
		}
		log("KhgVideo: no video" @ VideoFolder $ Clips[Current]);
	}
	Finish();
}

function Finish()
{
	local PlayerInteraction I;

	if ( bDone )
		return;
	bDone = true;
	if ( SoundId != 0 )
		PlayerOwner.StopSound(SoundId);
	Video.Close();
	if ( bPausedByUs && PlayerOwner.Level.Pauser == "KhgVideo" )
		PlayerOwner.Level.Pauser = "";
	if ( bPausedByUs && PlayerOwner.Player != None && PlayerOwner.Player.Console != None )
		PlayerOwner.Player.Console.PausedMessage = SavedPausedMessage;
	// the game's player (KlingonPlayer) makes the travel it held back meanwhile
	PlayerOwner.ConsoleCommand("KhgVideoDone");
	if ( PlayerOwner.LocalInteractions == self )
		PlayerOwner.LocalInteractions = NextInteraction;
	else
		for ( I = PlayerOwner.LocalInteractions; I != None; I = I.NextInteraction )
			if ( I.NextInteraction == self )
			{
				I.NextInteraction = NextInteraction;
				break;
			}
}

event bool PostRender( Canvas C )
{
	local float S, W, H;

	if ( bDone )
		return false;
	if ( !Video.Advance() )
		NextClip();
	if ( bDone )
		return false;
	C.Reset();
	C.SetPos(0, 0);
	C.Style = 1;
	C.DrawColor.R = 0; C.DrawColor.G = 0; C.DrawColor.B = 0;
	C.DrawTile(Black, C.ClipX, C.ClipY, 0, 0, 1, 1);
	C.DrawColor.R = 255; C.DrawColor.G = 255; C.DrawColor.B = 255;
	if ( Video.Frame != None && Video.Width > 0 && Video.Height > 0 )
	{
		S = FMin(C.ClipX / Video.Width, C.ClipY / Video.Height);
		W = Video.Width * S; H = Video.Height * S;
		C.SetPos((C.ClipX - W) / 2, (C.ClipY - H) / 2);
		C.DrawTile(Video.Frame, W, H, 0, 0, Video.Width, Video.Height);
	}
	return true;          // nothing else is drawn
}

event bool KeyEvent( Actor.EInputKey Key, Actor.EInputAction Action, float Delta )
{
	if ( bDone || Action != IST_Press )
		return false;
	if ( Key == IK_Escape )
	{
		Current = NumClips;
		NextClip();
		return true;
	}
	// Space, Enter or a pad button (Joy1..Joy16): the next clip
	if ( Key == IK_Space || Key == IK_Enter || (Key >= 200 && Key <= 215) )
	{
		NextClip();
		return true;
	}
	return true;          // the game does not see keys while a video plays
}

defaultproperties
{
	VideoFolder="../Videos/"
	bPostRender=true
	bKeyEvent=true
	Priority=255
	Black=Texture'Engine.WhiteTexture'
}
