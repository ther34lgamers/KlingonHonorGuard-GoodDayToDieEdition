# Hand edits of Klingon Honor Guard's scripts for OldUnreal 227k, applied by tools/convert_source.py after the
# mechanical conversion (fixed-length strings, art #exec lines, `localized`, ConsoleCommandResult).
# Each entry: (class, old text, new text, why[, count]). `old` must occur exactly `count` times (default 1) in the converted
# class; the build stops otherwise. Keep `why` short: what changed between Unreal 219 and 227k.

EDITS = [
    # --- signatures that changed in 227k's Engine (a subclass must declare them exactly as the parent does) ---
    ("Camera3", "simulated function Fire(optional float F)", "simulated function Fire(float F)",
     "Inventory.Fire(float Value) in 227k", 2),
    ("Camera3", "simulated function AltFire(optional float F)", "simulated function AltFire(float F)",
     "Inventory.AltFire(float Value) in 227k", 2),
    ("KlingonGameInfo", "function PlaySpawnEffect(inventory Inv)", "function float PlaySpawnEffect(inventory Inv)",
     "GameInfo.PlaySpawnEffect returns float in 227k"),
    ("KlingonPawn", "function FearThisSpot(FearSpotKHG aSpot)", "function FearThisSpot(Actor aSpot)",
     "Pawn.FearThisSpot(Actor) in 227k; only aSpot.Location is used", 6),
    ("ScriptedPawn", "function FearThisSpot(FearSpotKHG aSpot)", "function FearThisSpot(Actor aSpot)",
     "Pawn.FearThisSpot(Actor) in 227k; only aSpot.Location is used", 6),
    ("KlingonPlayer", "function PlayClimbing()", "function PlayClimbing(bool bMovement)",
     "Pawn.PlayClimbing(bool bMovement) in 227k"),
    ("KlingonPlayer", "PlayClimbing();", "PlayClimbing(false);", "the parameter is new in 227k; unused here", 3),
    ("Human", "simulated function PlayClimbing()", "simulated function PlayClimbing(bool bMovement)",
     "Pawn.PlayClimbing(bool bMovement) in 227k"),
    ("Bots", "function bool Gibbed()", "function bool Gibbed(name damageType)", "Pawn.Gibbed(name) in 227k"),
    ("Human", "simulated function bool Gibbed()", "simulated function bool Gibbed(name damageType)", "Pawn.Gibbed(name) in 227k"),
    ("ScriptedPawn", "function bool Gibbed()", "function bool Gibbed(name damageType)", "Pawn.Gibbed(name) in 227k"),
    ("KlingonPawn", "if ( !bHidden && Gibbed() )", "if ( !bHidden && Gibbed(damageType) )", "Pawn.Gibbed(name) in 227k"),
    ("ScriptedPawn", "event ClientMessage(coerce string S)",
     "event ClientMessage(coerce string S, optional name Type, optional bool bBeep)", "Pawn.ClientMessage in 227k"),
    # --- GameInfo API of 227k ---
    *[(c, f"function NavigationPoint FindPlayerStart(optional byte {t}, optional string incomingName)",
       "function NavigationPoint FindPlayerStart(byte Team, optional string incomingName)",
       "GameInfo.FindPlayerStart(byte Team, ...) in 227k")
      for c, t in [("CoopGame", "team"), ("KlingonCoopGame", "team"), ("DeathMatchGame", "Team"), ("KlingonDeathMatch", "Team"),
                   ("TeamGame", "Team"), ("KlingonTeamGame", "Team")]],
    ("DeathMatchGame", "FindPlayerStart();", "FindPlayerStart(0);", "the team was optional (0) in 219", 2),
    ("KlingonDeathMatch", "FindPlayerStart();", "FindPlayerStart(0);", "the team was optional (0) in 219"),
    ("TeamGame", "FindPlayerStart();", "FindPlayerStart(0);", "the team was optional (0) in 219"),
    ("KlingonTeamGame", "FindPlayerStart();", "FindPlayerStart(0);", "the team was optional (0) in 219"),
    *[(c, "function EndGame()", "function EndGame(string Reason)", "GameInfo.EndGame(string Reason) in 227k")
      for c in ("CoopGame", "DeathMatchGame", "KlingonDeathMatch")],
    ("DeathMatchGame", "Super.EndGame();", "Super.EndGame(Reason);", "GameInfo.EndGame(string Reason) in 227k"),
    ("KlingonDeathMatch", "Super.EndGame();", "Super.EndGame(Reason);", "GameInfo.EndGame(string Reason) in 227k"),
    ("CoopGame", "\tEndGame();", "\tEndGame(\"\");", "GameInfo.EndGame(string Reason) in 227k"),
    ("DeathMatchGame", "\tEndGame();", "\tEndGame(\"\");", "GameInfo.EndGame(string Reason) in 227k", 2),
    ("KlingonDeathMatch", "\tEndGame();", "\tEndGame(\"\");", "GameInfo.EndGame(string Reason) in 227k", 2),
    ("TeamGame", "\tEndGame();", "\tEndGame(\"\");", "GameInfo.EndGame(string Reason) in 227k"),
    ("KlingonTeamGame", "\tEndGame();", "\tEndGame(\"\");", "GameInfo.EndGame(string Reason) in 227k"),
    ("EndGameTrigger", "Level.Game.EndGame();", "Level.Game.EndGame(\"\");", "GameInfo.EndGame(string Reason) in 227k"),
    *[(c, "event GetBeaconText( out string Result )", "event string GetBeaconText()", "returns the text in 227k")
      for c in ("DeathMatchGame", "KlingonDeathMatch")],
    *[(c, "\tSuper.GetBeaconText( Result );", "\tlocal string Result;\r\n\tResult = Super.GetBeaconText();", "returns the text in 227k")
      for c in ("DeathMatchGame", "KlingonDeathMatch")],
    *[(c, '\tResult = Result $ " " $ NumPlayers $ "/" $ MaxPlayers;',
       '\tResult = Result $ " " $ NumPlayers $ "/" $ MaxPlayers;\r\n\treturn Result;', "returns the text in 227k")
      for c in ("DeathMatchGame", "KlingonDeathMatch")],
    *[(c, "event playerpawn PreLogin", "event PreLogin", "no return value in 227k (none was returned)")
      for c in ("DeathMatchGame", "KlingonDeathMatch")],
    *[(c, "function PlaySpawnEffect(inventory Inv)", "function float PlaySpawnEffect(inventory Inv)",
       "GameInfo.PlaySpawnEffect returns float in 227k") for c in ("KlingonCoopGame", "DeathMatchGame", "KlingonDeathMatch")],
    # teams: Unreal 219 named a team by a string (KHG: the skin), 227k by a number. The game's string version keeps its
    # behaviour as ChangeTeamName; 227k's callers reach it through ChangeTeam(Other, N).
    *[(c, "function bool ChangeTeam(Pawn Other, coerce string PlayerTeam)",
       "// KHG-on-227k: 227k asks with a team number\r\nfunction bool ChangeTeam(Pawn Other, int N)\r\n{\r\n"
       "\tif ( N >= 0 && N < MaxTeams && Teams[N] != None )\r\n\t\treturn ChangeTeamName(Other, Teams[N].TeamName);\r\n"
       "\treturn ChangeTeamName(Other, \"\");\r\n}\r\n\r\nfunction bool ChangeTeamName(Pawn Other, coerce string PlayerTeam)",
       "teams by number in 227k") for c in ("TeamGame", "KlingonTeamGame")],
    *[(c, "!ChangeTeam(newPlayer, InTeam)", "!ChangeTeamName(newPlayer, InTeam)", "ChangeTeamName") for c in ("TeamGame", "KlingonTeamGame")],
    *[(c, "!ChangeTeam(NewBot, DesiredTeam)", "!ChangeTeamName(NewBot, DesiredTeam)", "ChangeTeamName") for c in ("TeamGame", "KlingonTeamGame")],
    *[(c, "\tChangeTeam(NewBot, Teams[NextBotTeam].TeamName);", "\tChangeTeamName(NewBot, Teams[NextBotTeam].TeamName);", "ChangeTeamName")
      for c in ("TeamGame", "KlingonTeamGame")],
    ("KlingonMenuMesh", "PlayerOwner.ChangeTeam(", "KlingonPlayer(PlayerOwner).ChangeTeamName(", "PlayerPawn.ChangeTeam(int) in 227k", 4),
    ("KlingonMenuPlayer", "PlayerOwner.ChangeTeam(", "KlingonPlayer(PlayerOwner).ChangeTeamName(", "PlayerPawn.ChangeTeam(int) in 227k", 5),
    ("KlingonPlayer", "class KlingonPlayer expands PlayerPawn;\r\n",
     "class KlingonPlayer expands PlayerPawn;\r\n\r\n// KHG-on-227k: a travel held while a video plays (ClientTravel, KhgVideoDone)\r\n"
     "var transient bool bKhgVideoPlaying, bKhgTravelHeld, bKhgHeldItems;\r\nvar transient string KhgHeldURL;\r\nvar transient byte KhgHeldType;\r\n",
     "the video player's travel hold"),
    # KlingonPlayer: what Unreal 219's PlayerPawn did that 227k's does not (team by name, KHG's skin change, the old
    # networked scoreboard), with 219's replication
    ("KlingonPlayer", "\treliable if (Role < ROLE_Authority)\r\n\t\tServerSetCollisionSize;",
     "\treliable if (Role < ROLE_Authority)\r\n\t\tServerSetCollisionSize, ChangeTeamName, ServerChangeSkinName;",
     "client to server, as 219's ChangeTeam and ServerChangeSkin"),
    ("KlingonPlayer", "\t\tServerRequestLevelStats,ReloadWeapon;", "\t\tServerRequestLevelStats,ReloadWeapon,ServerRequestScores;",
     "client to server, unreliable as in 219"),
    ("KlingonPlayer", "\t\tClientUpdateLevelStats;\r\n}\r\n",
     "\t\tClientUpdateLevelStats,ClientRefreshScores,QuickRefreshScores;\r\n}\r\n"
     "\r\n// KHG-on-227k: Unreal 219's PlayerPawn.ChangeTeam(string): the team is named (KHG: by the skin)\r\n"
     "function ChangeTeamName( coerce string S )\r\n{\r\n\tlocal bool bOk;\r\n\r\n\tbOk = true;\r\n"
     "\tif ( TeamGame(Level.Game) != None )\r\n\t\tbOk = TeamGame(Level.Game).ChangeTeamName(self, S);\r\n"
     "\telse if ( KlingonTeamGame(Level.Game) != None )\r\n\t\tbOk = KlingonTeamGame(Level.Game).ChangeTeamName(self, S);\r\n"
     "\tif ( bOk && PlayerReplicationInfo != None )\r\n\t\tPlayerReplicationInfo.TeamName = S;\r\n}\r\n"
     "\r\n// KHG-on-227k: Unreal 219's PlayerPawn.ServerChangeSkin (227k's takes a face and team and goes through SetMultiSkin)\r\n"
     "function ServerChangeSkinName( coerce string SkinName )\r\n{\r\n\tlocal texture NewSkin;\r\n\r\n"
     "\tif ( Level.Game.bCanChangeSkin )\r\n\t{\r\n\t\tNewSkin = texture(DynamicLoadObject(SkinName, class'Texture'));\r\n"
     "\t\tif ( NewSkin != None )\r\n\t\t\tSkin = NewSkin;\r\n\t\telse\r\n\t\t{\r\n"
     "\t\t\tNewSkin = texture(DynamicLoadObject(string(Mesh)$\"Skins.\"$SkinName, class'Texture'));\r\n"
     "\t\t\tif ( NewSkin != None )\r\n\t\t\t\tSkin = NewSkin;\r\n\t\t}\r\n\t}\r\n}\r\n"
     "\r\n// KHG-on-227k: Unreal 219's PlayerPawn scoreboard calls (KlingonScoreBoard keeps the 219 scheme)\r\n"
     "function QuickRefreshScores( float NewScore, byte offset, byte NewNum )\r\n{\r\n"
     "\tif ( KlingonScoreBoard(Scoring) != None )\r\n\t\tKlingonScoreBoard(Scoring).QuickRefreshScores(NewScore, offset, NewNum);\r\n}\r\n"
     "\r\nfunction ClientRefreshScores( string NewName, float NewScore, byte offset, byte NewNum )\r\n{\r\n"
     "\tif ( KlingonScoreBoard(Scoring) != None )\r\n\t\tKlingonScoreBoard(Scoring).RefreshScores(NewName, NewScore, offset, NewNum);\r\n}\r\n"
     "\r\nfunction ServerRequestScores( string CurrentName, byte offset )\r\n{\r\n"
     "\tif ( KlingonGameInfo(Level.Game) != None && KlingonGameInfo(Level.Game).Scores != None )\r\n"
     "\t\tKlingonGameInfo(Level.Game).Scores.UpdateNext(CurrentName, offset, self);\r\n}\r\n"
     "\r\n// KHG-on-227k: the game's WinDrv.dll played the briefing and cutscene videos for the console command\r\n"
     "// `playavi <file> <Y|C|N|T>` x 5 (KhgAVI.AVITrigger, AVITeleporter, the logbook). The port's player is the optional\r\n"
     "// class KhgVideo.KhgVideoPlayer (spawned, given the arguments, triggered); without it the videos are skipped.\r\n"
     "exec function PlayAVI( string Args )\r\n{\r\n\tlocal class<Actor> PlayerClass;\r\n\tlocal Actor P;\r\n\r\n"
     "\tPlayerClass = class<Actor>(DynamicLoadObject(\"KhgVideo.KhgVideoPlayer\", class'Class', true));\r\n"
     "\tif ( PlayerClass != None )\r\n\t\tP = Spawn(PlayerClass, self);\r\n"
     "\tif ( P != None )\r\n\t{\r\n\t\tbKhgVideoPlaying = true;\r\n\t\tP.SetPropertyText(\"Args\", Args);\r\n\t\tP.Trigger(self, self);\r\n\t}\r\n"
     "\telse\r\n\t\tlog(\"playavi (no video player):\" @ Args);\r\n}\r\n"
     "\r\n// KHG-on-227k: WinDrv.dll's player held the game until the videos ended, so a travel the scripts ask for right after\r\n"
     "// `playavi` (the new game's first map, AVITeleporter's next level) came after them. The port's player runs alongside\r\n"
     "// the game: a travel asked for meanwhile is kept and made when the player is done (`KhgVideoDone`, KhgVideoScreen).\r\n"
     "event ClientTravel( string URL, ETravelType TravelType, bool bItems )\r\n{\r\n"
     "\tif ( bKhgVideoPlaying )\r\n\t{\r\n\t\tKhgHeldURL = URL;\r\n\t\tKhgHeldType = TravelType;\r\n\t\tbKhgHeldItems = bItems;\r\n"
     "\t\tbKhgTravelHeld = true;\r\n\t\treturn;\r\n\t}\r\n\tSuper.ClientTravel(URL, TravelType, bItems);\r\n}\r\n"
     "\r\nexec function KhgVideoDone()\r\n{\r\n\tbKhgVideoPlaying = false;\r\n\tif ( bKhgTravelHeld )\r\n\t{\r\n"
     "\t\tbKhgTravelHeld = false;\r\n\t\tClientTravel(KhgHeldURL, ETravelType(KhgHeldType), bKhgHeldItems);\r\n\t}\r\n}\r\n",
     "after the replication block"),
    # Unreal 219 played the soundtrack from the CD (CDMusicTimer steps through tracks 2 to 8); 227k plays no CD: the track's Ogg
    # file plays as music through the optional class KhgVideo.KhgCDMusic (spawned, given the track, triggered)
    ("KlingonPlayer", "\t\t\t\tMusicTimer.TrackNumber = NewCdTrack;\r\n",
     "\t\t\t\tMusicTimer.TrackNumber = NewCdTrack;\r\n\t\t\t\tKhgPlayCDTrack(NewCdTrack, NewTransition);\r\n", "the CD track as music"),
    ("KlingonPlayer", "function ClientSetMusic( music NewSong, byte NewSection, byte NewCdTrack, EMusicTransition NewTransition )\r\n",
     "// KHG-on-227k: the CD track NewCdTrack as music (KhgVideo.KhgCDMusic: the player's rip of the CD)\r\n"
     "function KhgPlayCDTrack( byte NewCdTrack, EMusicTransition NewTransition )\r\n{\r\n\tlocal class<Actor> MusicClass;\r\n\tlocal Actor M;\r\n\r\n"
     "\tMusicClass = class<Actor>(DynamicLoadObject(\"KhgVideo.KhgCDMusic\", class'Class', true));\r\n"
     "\tif ( MusicClass != None )\r\n\t\tM = Spawn(MusicClass, self);\r\n"
     "\tif ( M != None )\r\n\t{\r\n\t\tM.SetPropertyText(\"Track\", string(NewCdTrack));\r\n"
     "\t\tM.SetPropertyText(\"Trans\", string(int(NewTransition)));\r\n\t\tM.Trigger(self, self);\r\n\t}\r\n}\r\n\r\n"
     "function ClientSetMusic( music NewSong, byte NewSection, byte NewCdTrack, EMusicTransition NewTransition )\r\n",
     "KhgPlayCDTrack, before ClientSetMusic"),
    # KHG-on-227k: console-style gamepad (KhgPad, added class): the HUD gives the local player its pad interaction every frame
    # (it is made once per map), and the main menu gets a GAMEPAD row
    # KHG-on-227k: network clients kept the spawn and teleport effect around the player for good (a fire-textured transporter
    # mesh filling the view): Effects are bNetTemporary in 227 (sent once, then the client's own), and only the server runs the
    # state code that destroys them. The client's copy now gets a life span (the effect's time on the server: start, delay, end).
    # the same for every replicated effect (explosions, sparks, splashes, blood: their frames, timer and scale rates run in
    # server-only state code): the client's copy ends after about the server's time, at most 10 s
    ("KlingonEffects", "var KlingonEffects\t\tK;\r\n\r\nfunction DetermineOwner()\r\n{",
     "var KlingonEffects\t\tK;\r\n\r\n// KHG-on-227k: the client's copy of a replicated effect ends by itself (see edits.py)\r\n"
     "simulated event PostNetBeginPlay()\r\n{\r\n\tlocal int n;\r\n\tlocal float t;\r\n\r\n"
     "\tif ( Role == ROLE_Authority || LifeSpan != 0.0 )\r\n\t\treturn;\r\n"
     "\twhile ( n < 20 && Frames[n] != None )\r\n\t\tn++;\r\n"
     "\tif ( n > 0 )\r\n\t\tt = n * FMax(EffectTimer, 0.05);\r\n"
     "\tif ( ScaleRate < 0.0 )\r\n\t\tt = FMax(t, DrawScale / -ScaleRate * 0.05);\r\n"
     "\tif ( ScaleGlowRate < 0.0 )\r\n\t\tt = FMax(t, ScaleGlow / -ScaleGlowRate * 0.05);\r\n"
     "\tif ( t <= 0.0 )\r\n\t\tt = 2.0;\r\n\tLifeSpan = FMin(t, 10.0);\r\n}\r\n\r\n"
     "function DetermineOwner()\r\n{", "replicated effects end on network clients"),
    # projectiles: the client's copy (Projectile: bNetTemporary) hit a wall and stayed there with its light (the disruptor's
    # green glow), as Explode, which destroys it, runs on the server only; it now ends at the wall after its impact effects, and
    # within 15 s in any case
    ("KlingonProjectiles", "\t\tSpawnScorch(HitNor);\r\n\t\tSuper.HitWall(HitNor,WallAct);\r\n",
     "\t\tSpawnScorch(HitNor);\r\n\t\tSuper.HitWall(HitNor,WallAct);\r\n"
     "\t\tif ( Role < ROLE_Authority && !bDeleteMe )\r\n\t\t\tDestroy();\t\t// KHG-on-227k: the client's copy (see edits.py)\r\n",
     "projectiles end on network clients"),
    ("KlingonProjectiles", "auto state Flying\r\n{\r\n",
     "// KHG-on-227k: the client's copy of a projectile ends by itself (see edits.py)\r\nsimulated event PostNetBeginPlay()\r\n{\r\n"
     "\tif ( Role < ROLE_Authority && (LifeSpan == 0.0 || LifeSpan > 15.0) )\r\n\t\tLifeSpan = 15.0;\r\n}\r\n\r\n"
     "auto state Flying\r\n{\r\n", "projectiles end on network clients"),
    ("TeleportEffects", "var actor\t\tTriggerWhenDone;\r\n\r\nstate SpecialEffect\r\n{\r\n",
     "var actor\t\tTriggerWhenDone;\r\n\r\n// KHG-on-227k: the client's copy ends by itself (see edits.py)\r\nsimulated event PostNetBeginPlay()\r\n{\r\n"
     "\tif ( Role < ROLE_Authority && LifeSpan == 0.0 )\r\n\t\tLifeSpan = FMax(TeleportDelay, 1.0) + 2.0;\r\n}\r\n\r\n"
     "state SpecialEffect\r\n{\r\n", "teleport effects end on network clients"),
    # KHG-on-227k: the communicator panel (top left) flickered. Its frames genrbord.H_a01..H_a08 are an AnimNext chain in
    # KlingonHUD.utx; the HUD picks each frame itself (htl_genr[ComStage], 0.1 s timer), but 227's canvas plays a drawn
    # texture's AnimNext chain every rendered frame, so the resting panel H_a05 cycled through H_a05..H_a08. Break the chain
    # (the DM HUD's chain Dmh_a01..08 is not drawn: DrawDMHUD's call is commented out in the game).
    ("KlingonHUD", "\tShowKid = 0;\r\n\tSetTimer(0.1,True);\r\n",
     "\tShowKid = 0;\r\n\tKhgStillFrames();\r\n\tSetTimer(0.1,True);\r\n", "communicator frames: no texture animation"),
    ("KlingonHUD", "\r\nsimulated function Timer()\r\n",
     "\r\n// KHG-on-227k: each communicator frame drawn as itself (see edits.py)\r\nsimulated function KhgStillFrames()\r\n{\r\n"
     "\tlocal int i;\r\n\tlocal Texture NoTex;\r\n\r\n\tfor ( i = 0; i < 8; i++ )\r\n\t\tif ( htl_genr[i] != None )\r\n\t\t{\r\n"
     "\t\t\thtl_genr[i].AnimNext = NoTex;\r\n\t\t\thtl_genr[i].AnimCurrent = htl_genr[i];\r\n\t\t}\r\n}\r\n\r\n"
     "simulated function Timer()\r\n", "communicator frames: no texture animation"),
    ("KlingonHUD", "simulated function PostRender( canvas Canvas )\r\n{\r\n",
     "simulated function PostRender( canvas Canvas )\r\n{\r\n\tclass'KhgPad'.static.Attach(PlayerPawn(Owner));\r\n"
     "\tclass'KhgMaterials'.static.Attach(PlayerPawn(Owner));\r\n", "the gamepad and the materials"),
    # KHG-on-227k: the menus' size (KhgMenuScale), drawn through it by the three HUD classes
    ("KlingonMenu", "\tCanvas.SetOrigin( StartX, StartY );\r\n\tCanvas.SetClip(ClipX, ClipY);\r\n\tCanvas.SetPos(0,0);\r\n\tCanvas.Style = 1;\r\n\tSetFontBrightness(Canvas, true);\t\r\n\tif ( Selection < 20 )",
     "\t// KHG-on-227k: an enlarged menu's help: the middle font for one line, else the small one larger (two middle lines would reach the frame)\r\n"
     "\tif ( class'KhgMenuScale'.default.bScaled && Selection < 20 )\r\n\t{\r\n\t\tClipX = 430 * XRatio;\r\n"
     "\t\tCanvas.Font = Font'Klingons.hSYellowFont';\r\n\t\tif ( class'KhgMenuScale'.static.Fits(Canvas, HelpMessage[Selection], Font'Klingons.hMYellowFont', ClipX) )\r\n"
     "\t\t\tCanvas.Font = Font'Klingons.hMYellowFont';\r\n\t\telse\r\n\t\t\tCanvas.FontScale = 1.2;\r\n\t}\r\n"
     "\tCanvas.SetOrigin( StartX, StartY );\r\n\tCanvas.SetClip(ClipX, ClipY);\r\n\tCanvas.SetPos(0,0);\r\n\tCanvas.Style = 1;\r\n\tSetFontBrightness(Canvas, true);\t\r\n\tif ( Selection < 20 )", "menu size: the help line"),
    ("KlingonMenu", "\t\tCanvas.DrawText(HelpMessage[Selection], False);\t\r\n\tSetFontBrightness(Canvas, false);\r\n",
     "\t\tCanvas.DrawText(HelpMessage[Selection], False);\t\r\n\tCanvas.FontScale = 1.0;\r\n\tSetFontBrightness(Canvas, false);\r\n", "menu size: the help line"),
    ("KlingonMenu", "function DrawCreditBackGround(canvas Canvas )\r\n{\t\r\n\tlocal int StartX;\r\n\tlocal int TU;\r\n\tlocal int TV;\r\n",
     "function DrawCreditBackGround(canvas Canvas )\r\n{\t\r\n\tlocal int StartX;\r\n\tlocal float TU;\r\n\tlocal float TV;\r\n", "the menu background's tiles: no rounding (gaps at the edges and between them)"),
    ("KlingonMenu", "function DrawSetupBackGround(canvas Canvas )\r\n{\t\r\n\tlocal int StartX;\r\n\tlocal int TU;\r\n\tlocal int TV;\r\n",
     "function DrawSetupBackGround(canvas Canvas )\r\n{\t\r\n\tlocal int StartX;\r\n\tlocal float TU;\r\n\tlocal float TV;\r\n", "the menu background's tiles: no rounding (gaps at the edges and between them)"),
    ("KlingonMenu", "function DrawBackGround(canvas Canvas, bool bNoLogo)\r\n{\t\r\n\tlocal int StartX;\r\n\tlocal int TU;\r\n\tlocal int TV;\r\n",
     "function DrawBackGround(canvas Canvas, bool bNoLogo)\r\n{\t\r\n\tlocal int StartX;\r\n\tlocal float TU;\r\n\tlocal float TV;\r\n", "the menu background's tiles: no rounding (gaps at the edges and between them)"),
    ("KlingonMenu", "\tXRatio = Canvas.ClipX * 0.0015625;\r\n", "\tXRatio = class'KhgMenuScale'.static.Width(Canvas) * 0.0015625;\r\n", "menu size: the scaled canvas's width unrounded", 3),
    ("KlingonMenu", "\tTV = 330 * YRatio;\r\n", "\tTV = class'KhgMenuScale'.static.Snap(330 * YRatio);\r\n", "the background tiles meet on a whole pixel", 2),
    ("KlingonMenu", "\tTV = 325 * YRatio;\r\n", "\tTV = class'KhgMenuScale'.static.Snap(325 * YRatio);\r\n", "the background tiles meet on a whole pixel", 1),
    ("KlingonHUD", "MainMenu.DrawMenu(Canvas);", "class'KhgMenuScale'.static.Draw(MainMenu, Canvas);", "menu size"),
    # KHG-on-227k: the opening sequence's logo (bottom of the screen) is drawn masked over an animated lava fractal: its corners and
    # the insides of its letters are the mask colour. Its textures lack the masked flag in KlingonHUD.utx, and 227 draws such a
    # texture's mask colour solid (a black rectangle)
    ("KlingonHUDIntroNull", "simulated function BeginPlay()\r\n{\r\n",
     "simulated function BeginPlay()\r\n{\r\n\tKHGLogo[0].bMasked = True;\r\n\tKHGLogo[1].bMasked = True;\r\n", "the opening logo's transparency"),
    # KHG-on-227k: the start menu's HUD hides its panels with SetHUDMode(5). 219 saved HudMode per HUD class; 227's is globalconfig, so any
    # option changed in the start menu saved 5 for the game: in play the top right (inventory) panel folded away at once. The mode
    # is 5 only while this HUD draws; its setting stays the player's, and Options > HUD CONFIGURATION changes it here too. (The DM
    # HUD's mode is left alone: its drawing is commented out in the game.) A 5 saved by that is put back once (bKhgHudMode).
    ("KlingonHUDIntroNull", "\tSetHUDMode(5);\r\n\tSetDMHUDMode(5);\r\n",
     "\tKhgMode = HudMode;\r\n\tSetHUDMode(5);\r\n\tHudMode = KhgMode;\r\n", "the start menu does not save HUD mode 5"),
    ("KlingonHUDIntroNull", "var() texture KHGLogo[2];\r\n", "var() texture KHGLogo[2];\r\nvar int KhgMode;\r\n", "the start menu does not save HUD mode 5"),
    ("KlingonHUDIntroNull", "\tCanvas.Style = 1;\r\n\tSuper.PostRender(Canvas);\r\n",
     "\tCanvas.Style = 1;\r\n\tKhgMode = HudMode;\r\n\tHudMode = 5;\r\n\tSuper.PostRender(Canvas);\r\n\tHudMode = KhgMode;\r\n", "the start menu does not save HUD mode 5"),
    ("KlingonHUDIntroNull", "simulated function ChangeHud(int d)\r\n{\r\n}\r\n",
     "simulated function ChangeHud(int d)\r\n{\r\n\tHudMode = Max(HudMode, 1) + d;\r\n\tif ( HudMode > 5 )\r\n\t\tHudMode = 1;\r\n\telse if ( HudMode < 1 )\r\n\t\tHudMode = 5;\r\n}\r\n", "HUD CONFIGURATION in the start menu"),
    ("KlingonHUD", "var globalconfig bool  MusicOn;\r\n", "var globalconfig bool  MusicOn;\r\nvar globalconfig bool  bKhgHudMode;\t// KHG-on-227k: a HUD mode 5 saved by the start menu was put back (see edits.py)\r\n", "HUD mode 5 saved by the start menu: put back once"),
    ("KlingonHUD", "\tShowKid = 0;\r\n\tKhgStillFrames();\r\n",
     "\tShowKid = 0;\r\n\tif ( !bKhgHudMode )\r\n\t{\r\n\t\tbKhgHudMode = True;\r\n\t\tif ( HudMode == 5 )\r\n\t\t\tHudMode = 1;\r\n\t\tSaveConfig();\r\n\t}\r\n\tKhgStillFrames();\r\n", "HUD mode 5 saved by the start menu: put back once"),
    ("KlingonHUDIntroNull", "MainMenu.DrawMenu(Canvas);", "class'KhgMenuScale'.static.Draw(MainMenu, Canvas);", "menu size"),
    ("KlingonHUDSpectator", "MainMenu.DrawMenu(Canvas);", "class'KhgMenuScale'.static.Draw(MainMenu, Canvas);", "menu size"),
    # KHG-on-227k: Audio/Video > MATERIALS (row 8: KhgMaterials on or off) and MENU SIZE (row 9); set at run time, the original
    # defaults are merged afterwards
    ("KlingonMenuVideo", "function DrawMenu(canvas Canvas)\r\n",
     "function PostBeginPlay()\r\n{\r\n\tSuper.PostBeginPlay();\r\n\tMenuLength = 12;\r\n\tMenuList[12] = \"RENDERER\";\r\n\tHelpMessage[12] = \"CHOOSE WITH LEFT AND RIGHT, THEN HIT ENTER TWICE: THE GAME STARTS AGAIN WITH THAT RENDERER. SAVE YOUR GAME FIRST.\";\r\n\tMenuList[11] = \"MENU SIZE\";\r\n\tHelpMessage[11] = \"THE SIZE OF THE MENUS: AUTO, OR 100% (SMALLEST) UP TO THE LARGEST THAT FITS THE SCREEN.\";\r\n\tMenuList[8] = \"MATERIALS\";\r\n"
     "\tHelpMessage[8] = \"RELIEF AND REFLECTIONS ON WALLS, CHARACTERS AND WEAPONS: NORMAL MAPS MADE FROM YOUR GAME'S TEXTURES.\";\r\n"
     "\tMenuList[9] = \"RELIEF\";\r\n\tHelpMessage[9] = \"THE STRENGTH OF THE RELIEF FROM THE NORMAL MAPS: LEFT FOR FLATTER, RIGHT FOR DEEPER.\";\r\n"
     "\tMenuList[10] = \"REFLECTIONS\";\r\n\tHelpMessage[10] = \"THE STRENGTH OF THE SHINE ON METAL, STONE AND OTHER SURFACES: LEFT FOR LESS, RIGHT FOR MORE.\";\r\n}\r\n\r\n"
     "function MenuProcessInput( byte KeyNum, byte ActionNum )\r\n{\r\n"
     "\tif ( Selection == 8 && (KeyNum == EInputKey.IK_Enter || KeyNum == EInputKey.IK_Left || KeyNum == EInputKey.IK_Right) )\r\n\t{\r\n"
     "\t\tif ( class'KhgMaterials'.static.Toggle(PlayerOwner) )\r\n\t\t\tPlayerOwner.PlaySound(MenuSnd[2],,2.0);\r\n\t\treturn;\r\n\t}\r\n"
     "\tif ( (Selection == 9 || Selection == 10) && (KeyNum == EInputKey.IK_Enter || KeyNum == EInputKey.IK_Left || KeyNum == EInputKey.IK_Right) )\r\n\t{\r\n"
     "\t\tif ( KeyNum == EInputKey.IK_Left )\r\n\t\t\tclass'KhgMaterials'.static.Adjust(PlayerOwner, Selection - 9, -1);\r\n\t\telse\r\n\t\t\tclass'KhgMaterials'.static.Adjust(PlayerOwner, Selection - 9, 1);\r\n"
     "\t\tPlayerOwner.PlaySound(MenuSnd[2],,2.0);\r\n\t\treturn;\r\n\t}\r\n"
     "\tif ( Selection == 11 && (KeyNum == EInputKey.IK_Enter || KeyNum == EInputKey.IK_Left || KeyNum == EInputKey.IK_Right) )\r\n\t{\r\n"
     "\t\tif ( KeyNum == EInputKey.IK_Left )\r\n\t\t\tclass'KhgMenuScale'.static.Change(-1);\r\n\t\telse\r\n\t\t\tclass'KhgMenuScale'.static.Change(1);\r\n"
     "\t\tPlayerOwner.PlaySound(MenuSnd[2],,2.0);\r\n\t\treturn;\r\n\t}\r\n"
     "\tif ( Selection == 12 && (KeyNum == EInputKey.IK_Enter || KeyNum == EInputKey.IK_Left || KeyNum == EInputKey.IK_Right) )\r\n\t{\r\n"
     "\t\tif ( KeyNum == EInputKey.IK_Enter )\r\n\t\t\tKhgDid = class'KhgRenderer'.static.Enter(PlayerOwner);\r\n"
     "\t\telse if ( KeyNum == EInputKey.IK_Left )\r\n\t\t\tKhgDid = class'KhgRenderer'.static.Change(-1);\r\n\t\telse\r\n\t\t\tKhgDid = class'KhgRenderer'.static.Change(1);\r\n"
     "\t\tif ( KhgDid )\r\n\t\t\tPlayerOwner.PlaySound(MenuSnd[2],,2.0);\r\n\t\treturn;\r\n\t}\r\n"
     "\tSuper.MenuProcessInput(KeyNum, ActionNum);\r\n}\r\n\r\nfunction DrawMenu(canvas Canvas)\r\n", "Audio/Video > Materials, Menu size, Renderer"),
    ("KlingonMenuVideo", "var bool bSetup;\r\n", "var bool bSetup;\r\nvar bool bKhgRenderer;\t// KHG-on-227k: KhgRenderer has been asked for the renderers\r\n", "Audio/Video > Renderer"),
    ("KlingonMenuVideo", "\tKDrawChangeList(Canvas, 380, 0);",
     "\tMenuValues[8] = class'KhgMaterials'.static.StateText();\r\n\tMenuValues[9] = class'KhgMaterials'.static.ValueText(PlayerOwner, 0);\r\n\tMenuValues[10] = class'KhgMaterials'.static.ValueText(PlayerOwner, 1);\r\n\tMenuValues[11] = class'KhgMenuScale'.static.StateText();\r\n\tif ( !bKhgRenderer )\r\n\t{\r\n\t\tbKhgRenderer = true;\r\n\t\tclass'KhgRenderer'.static.Open(PlayerOwner);\r\n\t}\r\n\tif ( Selection != 12 )\r\n\t\tclass'KhgRenderer'.static.Leave();\r\n\tMenuValues[12] = class'KhgRenderer'.static.StateText();\r\n\tKDrawChangeList(Canvas, 380, 0);", "Audio/Video > Materials"),
    ("KlingonMenuMain", "\telse if ( Selection == 4 )\r\n\t\tChildMenu = spawn(class'KlingonMenuVideo', owner);\r\n"
     "\telse if ( Selection == 5 )\t\r\n\t\tChildMenu = spawn(class'KlingonMenuQuit', owner);\r\n",
     "\telse if ( Selection == 4 )\r\n\t\tChildMenu = spawn(class'KlingonMenuGamepad', owner);\r\n"
     "\telse if ( Selection == 5 )\r\n\t\tChildMenu = spawn(class'KlingonMenuVideo', owner);\r\n"
     "\telse if ( Selection == 6 )\t\r\n\t\tChildMenu = spawn(class'KlingonMenuQuit', owner);\r\n", "Main menu > Gamepad"),
    ("KlingonMenuMain", "function DrawMenu(canvas Canvas)\r\n",
     "// KHG-on-227k: GAMEPAD (KlingonMenuGamepad) between OPTIONS and AUDIO/VIDEO (set here: the original defaults are merged into\r\n"
     "// the class afterwards)\r\nfunction PostBeginPlay()\r\n{\r\n\tSuper.PostBeginPlay();\r\n\tMenuLength = 6;\r\n"
     "\tMenuList[6] = MenuList[5];\r\n\tMenuList[5] = MenuList[4];\r\n\tMenuList[4] = \"GAMEPAD\";\r\n"
     "\tHelpMessage[6] = HelpMessage[5];\r\n\tHelpMessage[5] = HelpMessage[4];\r\n"
     "\tHelpMessage[4] = \"HIT ENTER TO SET UP A GAMEPAD: STICKS, BUTTONS AND AIM ASSIST.\";\r\n}\r\n\r\nfunction DrawMenu(canvas Canvas)\r\n",
     "Main menu > Gamepad"),
    # KHG-on-227k: touch in the menus (KhgMenuTouch): where the rows are, and whether a key did anything
    ("KlingonMenu", "var string  MenuValues[24];\r\n", "var string  MenuValues[24];\r\nvar bool    KhgDid;\t// KHG-on-227k: the last Enter, Left or Right did something (KhgMenuTouch)\r\n", "touch in the menus"),
    ("KlingonMenu", "\t\tif ( ProcessSelection() )\r\n", "\t\tKhgDid = ProcessSelection();\r\n\t\tif ( KhgDid )\r\n", "touch in the menus"),
    ("KlingonMenu", "\t\tif ( ProcessLeft() )\r\n", "\t\tKhgDid = ProcessLeft();\r\n\t\tif ( KhgDid )\r\n", "touch in the menus"),
    ("KlingonMenu", "\t\tif ( ProcessRight() )\r\n", "\t\tKhgDid = ProcessRight();\r\n\t\tif ( KhgDid )\r\n", "touch in the menus"),
    ("KlingonMenu", "\t\tCanvas.DrawText(MenuList[i + 1], false);\r\n\t}\r\n",
     "\t\tCanvas.DrawText(MenuList[i + 1], false);\r\n\t}\r\n\tclass'KhgMenuTouch'.static.List(Canvas, StartY * YRatio, Spacing, 0, MenuLength, StartX == 320);\r\n", "touch in the menus"),
    ("KlingonMenu", "\t\tCanvas.DrawText(MenuValues[i + 1], false);\r\n\t}\r\n",
     "\t\tCanvas.DrawText(MenuValues[i + 1], false);\r\n\t}\r\n\tclass'KhgMenuTouch'.static.Values(self, Canvas, StartX * XRatio, StartY * YRatio, Spacing, 0, MenuLength, StartX == 320);\r\n", "touch in the menus"),
    ("KlingonMenu", "\tCanvas.DrawIcon(MenuSlider[2 + SliderIdx],1.0);", "\tclass'KhgMenuTouch'.static.Slider(self, Canvas, StartX * XRatio, MenuPos);\r\n\tCanvas.DrawIcon(MenuSlider[2 + SliderIdx],1.0);", "touch in the menus"),
    ("KlingonMenuKeyboard", "\t\t\tCanvas.DrawText(MenuList[i + 1], false);\r\n\t\t}\r\n\t}\r\n",
     "\t\t\tCanvas.DrawText(MenuList[i + 1], false);\r\n\t\t}\r\n\t}\r\n\tclass'KhgMenuTouch'.static.List(Canvas, StartY * YRatio, Spacing, CurPos, 12, false);\r\n", "touch in the menus"),
    ("KlingonMenuKeyboard", "\t\t\tCanvas.DrawText(MenuValues[i + 1], false);\r\n\t\t}\r\n\t}\r\n",
     "\t\t\tCanvas.DrawText(MenuValues[i + 1], false);\r\n\t\t}\r\n\t}\r\n\tclass'KhgMenuTouch'.static.Values(self, Canvas, StartX * XRatio, StartY * YRatio, Spacing, CurPos, 12, false);\r\n", "touch in the menus"),
    ("KlingonMenuAVI", "\t\t\tCanvas.DrawText(AVIList[i], false);\r\n\t\t}\r\n\t}\r\n",
     "\t\t\tCanvas.DrawText(AVIList[i], false);\r\n\t\t}\r\n\t}\r\n\tclass'KhgMenuTouch'.static.List(Canvas, StartY * YRatio, Spacing, CurPos, 12, false);\r\n", "touch in the menus"),
    ("KlingonPlayer", "\t\tSuper.QuickSave();\r\n",
     "\t\tif ( (Health > 0) && (Level.NetMode == NM_Standalone) && !Level.Game.IsA('DeathMatchGame') )\r\n\t\t{\r\n"
     "\t\t\tClientMessage(QuickSaveString);\r\n\t\t\tConsoleCommand(\"SaveGame 9\");\r\n\t\t}\r\n",
     "219's quick save is slot 9; 227k's is slot 0, the menu's first slot, so it overwrote that save"),
    ("KlingonPlayer", "\t\tSuper.QuickLoad();\r\n", "\t\tClientTravel(\"?load=9\", TRAVEL_Absolute, false);\r\n",
     "219's quick load is slot 9; 227k's is slot 0"),
    ("KlingonScoreBoard", "\t\trequester.QuickRefreshScores(", "\t\tKlingonPlayer(requester).QuickRefreshScores(", "moved to KlingonPlayer"),
    ("KlingonScoreBoard", "\t\trequester.ClientRefreshScores(", "\t\tKlingonPlayer(requester).ClientRefreshScores(", "moved to KlingonPlayer"),
    ("KlingonScoreBoard", "\t\tPlayerPawn(Owner).ServerRequestScores(", "\t\tKlingonPlayer(Owner).ServerRequestScores(", "moved to KlingonPlayer"),
    ("KlingonArmor", "\tPlayerPawn(Other).ServerChangeSkin(SkinName);", "\tKlingonPlayer(Other).ServerChangeSkinName(SkinName);",
     "219's skin change, in KlingonPlayer"),
    ("KlingonMenuMesh", "PlayerOwner.ServerChangeSkin(SkinName);", "KlingonPlayer(PlayerOwner).ServerChangeSkinName(SkinName);",
     "219's skin change, in KlingonPlayer", 2),
    ("KlingonMenuPlayer", "PlayerOwner.ServerChangeSkin(SkinName);", "KlingonPlayer(PlayerOwner).ServerChangeSkinName(SkinName);",
     "219's skin change, in KlingonPlayer", 3),
    # Unreal 219's GameInfo kept a server-side scoreboard (Scores, spawned at start, updated every second)
    ("KlingonGameInfo", "class KlingonGameInfo expands GameInfo;\r\n",
     "class KlingonGameInfo expands GameInfo;\r\n\r\nvar KlingonScoreBoard Scores;\t// KHG-on-227k: Unreal 219's GameInfo.Scores\r\n",
     "the 219 server-side scoreboard"),
    ("KlingonGameInfo", "\tSuper.PostBeginPlay();\r\n\tforeach AllActors(class 'AmbientSoundList',A) {",
     "\tif ( (ScoreBoardType != None) && (Scores == None) )\r\n\t\tScores = KlingonScoreBoard(Spawn(ScoreBoardType));\r\n"
     "\tSuper.PostBeginPlay();\r\n\tforeach AllActors(class 'AmbientSoundList',A) {", "219's GameInfo.PostBeginPlay spawned it"),
    ("KlingonGameInfo", "function PostBeginPlay()\r\n",
     "// KHG-on-227k: Unreal 219's GameInfo.Timer kept the server-side scoreboard current\r\nfunction Timer()\r\n{\r\n"
     "\tSuper.Timer();\r\n\tif ( Scores != None )\r\n\t\tScores.UpdateScores();\r\n}\r\n\r\nfunction PostBeginPlay()\r\n",
     "219's GameInfo.Timer updated it"),
    # --- PlayerPawn's dodge in 227k takes a direction; KHG's own dodge (in its own PlayerMove) keeps its name apart ---
    ("KlingonPlayer", "\tfunction Dodge(vector X,vector Y,vector Z)", "\tfunction KhgDodge(vector X,vector Y,vector Z)", "PlayerPawn.Dodge(eDodgeDir) in 227k"),
    ("KlingonPlayer", "\tDodge(X,Y,Z);", "\tKhgDodge(X,Y,Z);", "PlayerPawn.Dodge(eDodgeDir) in 227k"),
    ("Human", "simulated function PlayDodge()", "simulated function PlayDodge(eDodgeDir DodgeMove)", "PlayerPawn.PlayDodge(eDodgeDir) in 227k"),
]
