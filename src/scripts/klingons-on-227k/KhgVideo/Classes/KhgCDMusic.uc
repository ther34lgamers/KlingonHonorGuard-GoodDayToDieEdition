//=============================================================================
// KhgCDMusic: the game's CD music on 227k. Klingon Honor Guard played its soundtrack from the CD's audio tracks (2 to 8):
// Klingons.CDMusicTimer steps through them and KlingonPlayer.ClientSetMusic asked Unreal 219 for the track. 227k plays no CD,
// so KlingonPlayer spawns this (src/scripts/klingons-on-227k/edits.py), gives it the track and the transition and
// triggers it: the track's Ogg file (Track<NN>.ogg in MusicFolder: the player's rip of the CD, put there by
// tools/make_game_data.py) becomes the player's Song, which 227k's audio plays at the music volume.
//=============================================================================
class KhgCDMusic extends Info
	config(KHG);

var config string MusicFolder;     // relative to the engine's folder
var int Track;
var byte Trans;                    // the EMusicTransition asked for

function Trigger( Actor Other, Pawn EventInstigator )
{
	local PlayerPawn P;
	local Music M;
	local string N;

	P = PlayerPawn(Owner);
	N = string(Track);
	if ( Track < 10 )
		N = "0" $ N;
	M = class'KhgVideo'.static.LoadMusic(MusicFolder $ "Track" $ N $ ".ogg", "KhgTrack" $ N);
	if ( M == None )
		log("KhgCDMusic: no" @ MusicFolder $ "Track" $ N $ ".ogg (the CD's music: see the README)");
	else if ( P != None )
	{
		P.Song = M;
		P.SongSection = 0;
		P.Transition = EMusicTransition(Trans);
		if ( P.Transition == MTRAN_None )
			P.Transition = MTRAN_Fade;
	}
	Destroy();
}

defaultproperties
{
	MusicFolder="../Music/"
	RemoteRole=ROLE_None
}
