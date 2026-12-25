//=============================================================================
// KhgMaterials (KHG on 227k): gives the level textures the normal maps and reflection values generated from the player's own
// install (tools/gen_materials.py -> packages NabNrm_<texture package>, made at the first start by make_game_data.py's
// materials step). After Unreal Gold's UGoldMaterials: a PlayerInteraction that KlingonHUD gives the local player on every map
// (transient, never in saved games); Audio/Video > MATERIALS turns it on and off.
//
// Once per map it looks at the loaded textures: texture P.Group.Name gets NabNrm_P.Group.Name as its BumpMap (DynamicLoadObject:
// only that object), the values from NabNrm_P.int ([Materials] Group.Name=<reflection>;<gloss>;<metal tint>;<class>) stored as
// NAB RePumped's materials layer does (Specular = reflection, Diffuse = gloss / 16, Alpha = 1 - metal). Renderers:
//   XOpenGLDrv (227k, the desktop default): its own bump mapping, driven by lights with a NormalLightRadius; the game's maps have
//     none, so static lights get LightRadiusScale x their world radius (at the full radius lit floors wash out to white)
//   NabGpuDrv (the Android app): NAB's material shading for NabNrm normal maps
// Nothing is replicated; the texture packages are not in saved games.
//=============================================================================
class KhgMaterials extends PlayerInteraction
	config(User);

var() config bool bEnabled;
var() config bool bLightRadius;
var() config float LightRadiusScale;
var() config float SpecularScale;
var config bool bDebug;

var transient bool bApplied;
var transient float LightScaleGiven;     // the LightRadiusScale the lights were last given (RELIEF changes it: they are given the new one)
var transient string Missing, Present;   // ",P," of texture packages without / with a NabNrm_P (looked up once per map)

static function KhgMaterials Attach(PlayerPawn P)
{
	local KhgMaterials N;
	local PlayerInteraction I;

	if (P == None || P.Player == None || Viewport(P.Player) == None)
		return None;
	N = KhgMaterials(P.FindInteraction(class'KhgMaterials'));
	if (N != None)
		return N;
	N = new(P.Outer, 'None', RF_Transient) class'KhgMaterials';
	N.PlayerOwner = P;
	if (P.LocalInteractions == None || P.LocalInteractions.Priority <= N.Priority)
	{
		N.NextInteraction = P.LocalInteractions;
		P.LocalInteractions = N;
	}
	else
	{
		for (I = P.LocalInteractions; I != None; I = I.NextInteraction)
			if (I.NextInteraction == None || I.NextInteraction.Priority <= N.Priority)
			{
				N.NextInteraction = I.NextInteraction;
				I.NextInteraction = N;
				break;
			}
	}
	N.Initialized();
	return N;
}

// Audio/Video > MATERIALS
static function bool Toggle(PlayerPawn P)
{
	local KhgMaterials M;

	M = Attach(P);
	if (M == None)
		return false;
	M.bEnabled = !M.bEnabled;
	M.SaveConfig();
	M.Apply();
	return true;
}

// Audio/Video > RELIEF and REFLECTIONS, as Unreal Gold's Materials page has them, applied at once and kept:
// RELIEF (Which 0) is the active render device's BumpIntensity (NabGpuDrv and SoftDrv: 0% to 300% in steps of 10%, 150% their default;
// XOpenGLDrvEX: 100% its default; 227's stock XOpenGL has none and answers with an error text), else, for XOpenGL, LightRadiusScale (10% to 100%, default 40%: how far the
// static lights' bump light reaches); REFLECTIONS (Which 1) is SpecularScale (0% to 200% in steps of 25%).
static function float DeviceRelief(PlayerPawn P)
{
	local string S;

	S = P.ConsoleCommand("get ini:Engine.Engine.GameRenderDevice BumpIntensity");
	if (S == "" || InStr("0123456789.", Left(S, 1)) < 0)
		return -1.0;
	return float(S);
}

static function bool Adjust(PlayerPawn P, int Which, int Dir)
{
	local KhgMaterials M;
	local float V;

	M = Attach(P);
	if (M == None)
		return false;
	if (Which == 0)
	{
		V = DeviceRelief(P);
		if (V >= 0.0)
		{
			V = FClamp(float(int(V * 10.0 + 0.5) + Dir) / 10.0, 0.0, 3.0);
			P.ConsoleCommand("set ini:Engine.Engine.GameRenderDevice BumpIntensity " $ V);      // the renderer takes it at once
			return true;
		}
		V = FClamp(float(int(M.LightRadiusScale * 10.0 + 0.5) + Dir) / 10.0, 0.1, 1.0);
		M.LightRadiusScale = V;
		default.LightRadiusScale = V;
	}
	else
	{
		V = FClamp(float(int(M.SpecularScale * 4.0 + 0.5) + Dir) / 4.0, 0.0, 2.0);
		M.SpecularScale = V;
		default.SpecularScale = V;
	}
	M.SaveConfig();
	M.Apply();
	return true;
}

static function string ValueText(PlayerPawn P, int Which)
{
	local float V;

	if (Which == 0)
	{
		V = DeviceRelief(P);
		if (V < 0.0)
			V = default.LightRadiusScale;
		return string(int(V * 100.0 + 0.5)) $ "%";
	}
	return string(int(default.SpecularScale * 100.0 + 0.5)) $ "%";
}

static function string StateText()
{
	if (default.bEnabled)
		return "ON";
	return "OFF";
}

event bool PlayerTick(float DeltaTime)
{
	if (!bApplied)
		Apply();
	return False;
}

static function string TopPackage(Object O)
{
	while (O.Outer != None)
		O = O.Outer;
	return string(O.Name);
}

function bool HasPackage(string P)
{
	local string K;

	K = "," $ Caps(P) $ ",";
	if (InStr(Present, K) >= 0)
		return True;
	if (InStr(Missing, K) >= 0)
		return False;
	if (DynamicLoadObject("NabNrm_" $ P $ ".NabNrm_" $ P, class'Class', True) != None)
	{
		Present = Present $ K;
		return True;
	}
	Missing = Missing $ K;
	return False;
}

static function float NextValue(out string S)
{
	local int i;
	local string V;

	i = InStr(S, ";");
	if (i < 0)
	{
		V = S;
		S = "";
	}
	else
	{
		V = Left(S, i);
		S = Mid(S, i + 1);
	}
	return float(V);
}

function Apply()
{
	local Texture T, N, NoMap;          // NoMap stays None ("T.BumpMap = None" crashed 227's compiler)
	local string P, Path, Rest, V;
	local int Given, Removed, Lights;
	local float Spec, Gloss, Metal;
	local Actor A;

	bApplied = True;
	if (Missing == "")
		Missing = ",";
	if (Present == "")
		Present = ",";
	foreach AllObjects(class'Texture', T)
	{
		P = TopPackage(T);
		if (Left(P, 7) ~= "NabNrm_")
			continue;
		if (!bEnabled)
		{
			if (T.BumpMap != None && Left(TopPackage(T.BumpMap), 7) ~= "NabNrm_")
			{
				T.BumpMap = NoMap;
				Removed++;
			}
			continue;
		}
		if (T.BumpMap != None && !(Left(TopPackage(T.BumpMap), 7) ~= "NabNrm_"))
			continue;                   // the level's own normal map
		if (!HasPackage(P))
			continue;
		Path = string(T);               // P.Group.Name
		Rest = Mid(Path, Len(P) + 1);
		N = Texture(DynamicLoadObject("NabNrm_" $ P $ "." $ Rest, class'Texture', True));
		if (N == None)
			continue;
		V = Localize("Materials", Rest, "NabNrm_" $ P);
		Spec = NextValue(V);
		Gloss = NextValue(V);
		Metal = NextValue(V);
		if (Gloss <= 0)
		{
			Spec = 0.15;
			Gloss = 24;
			Metal = 0.2;
		}
		N.Specular = Spec * SpecularScale;
		N.Diffuse = Gloss / 16.0;
		N.Alpha = 1.0 - Metal;
		T.BumpMap = N;
		Given++;
	}
	if (bEnabled && bLightRadius && PlayerOwner != None)
		foreach AllObjects(class'Actor', A)
			if (A.Level == PlayerOwner.Level && !A.bDeleteMe && A.LightType != 0 && A.LightRadius > 0 && A.LightBrightness > 0
				&& (A.bStatic || !A.bMovable)
				&& (A.NormalLightRadius <= 0 || (LightScaleGiven > 0 && Abs(A.NormalLightRadius - 25.0 * (A.LightRadius + 1) * LightScaleGiven) < 0.01)))
			{
				A.NormalLightRadius = 25.0 * (A.LightRadius + 1) * LightRadiusScale;
				Lights++;
			}
	LightScaleGiven = LightRadiusScale;
	if (bDebug || Given > 0 || Removed > 0)
		Log("KhgMaterials:" @ Given @ "textures with normal maps," @ Removed @ "removed," @ Lights @ "lights given a NormalLightRadius");
}

defaultproperties
{
	bEnabled=True
	bLightRadius=True
	LightRadiusScale=0.4
	SpecularScale=1.0
	bPlayerTick=True
	Priority=10
}
