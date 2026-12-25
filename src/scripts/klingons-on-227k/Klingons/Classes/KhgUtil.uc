//=============================================================================
// KhgUtil: Unreal 219 engine functions Klingon Honor Guard calls, rebuilt on OldUnreal 227k (KHG-on-227k).
//=============================================================================
class KhgUtil expands Object
	abstract;

// Unreal 219: Canvas.StrLen(Text, NumChars, StartIndex, out int XL, out int YL) measured NumChars characters of Text
// from StartIndex, in whole pixels. 227k's StrLen measures a whole string, in floats.
static final function StrLen( Canvas C, coerce string Text, int NumChars, int StartIndex, out int XL, out int YL )
{
	local float X, Y;

	C.StrLen(Mid(Text, StartIndex, NumChars), X, Y);
	XL = X;
	YL = Y;
}

// An actor that destroys itself in a begin-play event or in its initial state's BeginState crashes 227k while the level
// starts (ULevel::InitializeLevel flags Actors[i] after the event without a null check); Unreal 219 did not mind. While
// the level starts (227k sets bBegunPlay before those events, so the clock is what tells: no tick has run yet) the actor
// goes on its first tick; afterwards at once, as before.
static final function DestroySoon( Actor A )
{
	if ( A == None )
		return;
	if ( A.Level.bBegunPlay && A.Level.TimeSeconds > 0 )
		A.Destroy();
	else
		A.LifeSpan = 0.001;
}

// Unreal 219: Actor.GetNextSkin returned the next skin's name; 227k's fills it (and a description) into out parameters.
static final function string GetNextSkin( string Prefix, string CurrentSkin, int Dir )
{
	local string SkinName, SkinDesc;

	class'Actor'.static.GetNextSkin(Prefix, CurrentSkin, Dir, SkinName, SkinDesc);
	return SkinName;
}

// Unreal 219: PlayerPawn.ChangeNetSpeed (the Join menu's connection choice). 227k keeps NetSpeed; the console command
// applies it to a running connection as well.
static final function ChangeNetSpeed( PlayerPawn P, int NewSpeed )
{
	if ( P == None )
		return;
	if ( NewSpeed > 1000 )
		P.NetSpeed = NewSpeed;
	else if ( NewSpeed == 0 )
		P.NetSpeed = 2600; // 28.8 modem
	else if ( NewSpeed == 1 )
		P.NetSpeed = 3600; // 56K modem
	else
		P.NetSpeed = 20000; // LAN
	P.ConsoleCommand("NETSPEED" @ P.NetSpeed);
}
