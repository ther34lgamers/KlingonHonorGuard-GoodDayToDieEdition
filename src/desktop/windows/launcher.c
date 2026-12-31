/*
 * "Klingon Honor Guard.exe": the launcher of the Windows release zips (scripts/package-release.sh), built twice: for the 32-bit
 * engine (windows-x86) and, with KHG_X64, for the 64-bit one (windows-x64). The zip holds our files only (payload\ and Kit\), none of
 * OldUnreal's and none of the game's.
 *
 * The first start (packaging/setup/ousetup.c, OuEnsure) downloads OldUnreal's 227k_15 patch from github.com/OldUnreal, checks its SHA-256,
 * unpacks it beside this program, lays payload\ over it and runs Kit\games\khg\tools\ou_patch.py (OpenGLDrv out, the font name), deleting
 * the download afterwards, in a window that shows each step. Then it asks for the player's own Klingon Honor Guard folder with a folder
 * browser (remembered in %LOCALAPPDATA%\KlingonHonorGuard-227) and runs Kit\games\khg\tools\launch_windows.py, which makes the game's part
 * from that install on the first start (its steps shown in the same window) and starts the engine.
 *
 * RecompLauncher (recomplauncher.json): everything goes into the folder it names, RECOMPLAUNCHER_DATA (the engine and the game's part in its
 * "game"; Kit\ stays beside this program). Its setup step is --prepare --game-dir=<folder> --fetch-oldunreal: no window and no question,
 * "progress <0-1> <text>" lines, and the download only with the last one, the player's tick (ousetup.h). Play then never sets anything up,
 * and this program stays until the game has ended, also when the game starts itself again for another renderer.
 */
#define WIN32_LEAN_AND_MEAN
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ousetup.h"
#include "ou-manifest.h"
#ifndef PORT_ID
#define PORT_ID L"dev"
#endif
#define TITLE L"Klingon Honor Guard"
#ifdef KHG_X64
#define BINDIR L"System64"
#else
#define BINDIR L"System"
#endif

static WCHAR gSelf[MAX_PATH];      /* this program's folder: Kit is here */

static int Fail(const WCHAR* Text) { OuError(TITLE, Text); return 1; }

/* a Klingon Honor Guard install: System\Klingons.u, Maps, Textures, Sounds */
static BOOL IsGameFolder(const WCHAR* Dir)
{
	WCHAR S[MAX_PATH];
	OuJoin(S, Dir, L"System");
	return S[0] && OuExists(S, L"Klingons.u") && OuExists(Dir, L"Maps") && OuExists(Dir, L"Textures") && OuExists(Dir, L"Sounds");
}

static BOOL StartsWithI(const WCHAR* S, const WCHAR* P) { return !_wcsnicmp(S, P, lstrlenW(P)); }
static BOOL EndsWithI(const WCHAR* S, const WCHAR* P) { int a = lstrlenW(S), b = lstrlenW(P); return a >= b && !_wcsicmp(S + a - b, P); }

/* the game's part is there, made by this release (the program's own payload names it) and, when Game is given, from that install: the stamp of
 * launch_windows.py, "<KHGRelease.txt's line> <install>" */
static BOOL Made(const WCHAR* Root, const WCHAR* Game)
{
	WCHAR P[MAX_PATH], Sys[MAX_PATH], File[MAX_PATH], W[MAX_PATH], Full[MAX_PATH]; char Want[400], Have[400 + MAX_PATH * 3]; int L;
	OuJoin(P, gSelf, L"payload"); OuJoin(File, P, L"KHGRelease.txt"); if (!File[0] || !OuReadText(File, Want, sizeof(Want)) || !Want[0]) return FALSE;
	OuJoin(File, Root, L"KHGRelease.txt"); if (!File[0] || !OuReadText(File, Have, sizeof(Have)) || lstrcmpA(Have, Want)) return FALSE;
	OuJoin(Sys, Root, L"System"); OuJoin(File, Sys, L"KHGData.txt"); L = lstrlenA(Want);
	if (!File[0] || !OuReadText(File, Have, sizeof(Have)) || strncmp(Have, Want, L) || Have[L] != ' ' || !OuExists(Sys, L"Klingons.u") || !OuExists(Sys, L"KhgAVI.u")) return FALSE;
	if (!Game[0]) return TRUE;
	if (!MultiByteToWideChar(CP_UTF8, 0, Have + L + 1, -1, W, MAX_PATH) || !GetFullPathNameW(Game, MAX_PATH, Full, NULL)) return FALSE;
	L = lstrlenW(Full); if (L > 3 && Full[L - 1] == L'\\') Full[L - 1] = 0;
	return !lstrcmpiW(Full, W);
}

/* What of the patch is unpacked: the engine, the packages, the text and the few textures, sounds and help files 227k's engine needs; not
 * the other engine, not OpenGLDrv (XOpenGLDrv takes its place), not UnrealEd's resources, nor 227k's maps and music (the game's come
 * from the player's install). */
static const WCHAR* MapEntry(const WCHAR* Name, void* User, WCHAR* Buf)
{
	const WCHAR* Base = wcsrchr(Name, L'/'); Base = Base ? Base + 1 : Name;
	(void)User; (void)Buf;
	if (StartsWithI(Base, L"OpenGLDrv.")) return NULL;
	if (StartsWithI(Name, L"System/editorres/") || StartsWithI(Name, L"System64/editorres/")) return NULL;
	if (!(StartsWithI(Name, L"System/") || StartsWithI(Name, L"System64/") || StartsWithI(Name, L"SystemLocalized/") || StartsWithI(Name, L"Textures/")
	      || StartsWithI(Name, L"Sounds/") || StartsWithI(Name, L"Help/"))) return NULL;
#ifdef KHG_X64
	/* System keeps the packages and texts: its 32-bit engine (the programs and libraries beside them) is not wanted */
	if (StartsWithI(Name, L"System/") && !wcschr(Name + 7, L'/') && (EndsWithI(Name, L".exe") || EndsWithI(Name, L".dll"))) return NULL;
#else
	if (StartsWithI(Name, L"System64/")) return NULL;
#endif
	return Name;
}

/* after the engine and our files: Kit\games\khg\tools\ou_patch.py with the Kit's own Python */
static BOOL Patch(const WCHAR* Target, WCHAR* Err)
{
	static WCHAR Cmd[2000]; int Code;
	wsprintfW(Cmd, L"\"%s\\Kit\\python\\python.exe\" -I \"%s\\Kit\\games\\khg\\tools\\ou_patch.py\" \"%s\"", gSelf, gSelf, Target);
	OuUiProgress(-1, NULL);
	Code = OuRun(Cmd, Target, NULL, NULL);
	if (Code != 0) { wsprintfW(Err, L"The step that takes OpenGLDrv out of the engine's files failed (code %d). Is Kit\\python missing, or a virus scanner in the way?", Code); return FALSE; }
	return TRUE;
}

/* the arguments after this program's name, as the player typed them */
static const WCHAR* ExtraArgs(void)
{
	const WCHAR* C = GetCommandLineW();
	if (*C == L'"') { C++; while (*C && *C != L'"') C++; if (*C) C++; } else while (*C && *C != L' ') C++;
	while (*C == L' ') C++;
	return C;
}

/* The game is still running in the job: itself, or its new start after a change of the renderer. By name, since helpers that Windows or
   Wine starts beside it (a console host, Wine's desktop) are in the job too and can outlive it. */
static BOOL GameRuns(HANDLE Job)
{
	static struct { JOBOBJECT_BASIC_PROCESS_ID_LIST L; ULONG_PTR More[255]; } B; DWORD i;
	if (!QueryInformationJobObject(Job, JobObjectBasicProcessIdList, &B, sizeof(B), NULL)) return FALSE;
	for (i = 0; i < B.L.NumberOfProcessIdsInList; i++)
	{
		WCHAR Name[MAX_PATH]; DWORD n = MAX_PATH; BOOL Ok; HANDLE P = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)B.L.ProcessIdList[i]);
		if (!P) continue;
		Ok = QueryFullProcessImageNameW(P, 0, Name, &n); CloseHandle(P);
		if (Ok && n > 11 && !lstrcmpiW(Name + n - 11, L"\\Unreal.exe")) return TRUE;
	}
	return FALSE;
}

int WINAPI wWinMain(HINSTANCE Inst, HINSTANCE Prev, LPWSTR CmdLine, int Show)
{
	static WCHAR Cmd[32768]; WCHAR Root[MAX_PATH], Game[MAX_PATH], Data[MAX_PATH]; char Last[600]; OuGame G; int Code; BOOL Prepare, Launcher; HANDLE Job = NULL;
	(void)Inst; (void)Prev; (void)CmdLine; (void)Show;
	ZeroMemory(&G, sizeof(G));
	G.AppName = TITLE; G.AppId = L"KlingonHonorGuard-227"; G.Engine = OuFind(L"227k-windows"); G.EngineWhat = L"OldUnreal's Unreal 227k_15 patch";
	G.Map = MapEntry; G.OwnFolder = TRUE; G.IsGameFolder = IsGameFolder; G.GameHint = L"the one with System, Maps, Textures, Sounds and Avi";
	G.PayloadDir = L"payload"; G.PayloadId = PORT_ID; G.Patch = Patch; G.StampFile = L"OldUnreal-port-setup.txt";
	if (!G.Engine) return Fail(L"This program has no download for 227k.");
	Launcher = OuLauncherData(Data); Prepare = OuHasArg(L"--prepare"); Game[0] = 0;
	if (!OuSelfDir(gSelf)) return Fail(L"Could not find the program's folder.");
	if (Prepare)
	{
		WCHAR Sys[MAX_PATH], Stamp[MAX_PATH];
		OuPrepareMode(OuHasArg(L"--fetch-oldunreal"));
		OuPrint(L"progress 0.01 Checking your copy");
		if (Launcher) OuJoin(Root, Data, L"game"); else lstrcpyW(Root, gSelf);
		if (!Root[0]) return Fail(L"This folder's path is too long: move the game to a shorter one.");
		OuArgValue(L"--game-dir=", Game);
		if (Made(Root, Game)) { OuPrint(L"progress 1 Already built"); return 0; }
		if (!OuChooseGame(TITLE, G.AppId, IsGameFolder, G.GameHint, Game)) return 1;      /* (before the download) */
		OuJoin(Sys, Root, L"System"); OuJoin(Stamp, Sys, L"KHGData.txt"); if (Stamp[0]) DeleteFileW(Stamp);      /* (a run that is cut short must not look finished) */
		OuPrepareRange(2, 25, 1);
	}
	else if (Launcher)
	{
		OuJoin(Root, Data, L"game");
		if (!Root[0] || !Made(Root, Game)) return Fail(L"Klingon Honor Guard is not set up yet, or was updated: run its setup in RecompLauncher.");
	}
	if ((Prepare || !Launcher) && !OuEnsure(&G, Root)) return 1;
	if (!OuExists(gSelf, L"Kit")) return Fail(L"The Kit folder next to this program was not found: extract the whole zip and start again.");
	if (Prepare)
	{
		OuPrepareRange(25, 99, 8);      /* (the "== " steps of make_game_data.py) */
		_snwprintf(Cmd, 32768, L"\"%s\\Kit\\python\\python.exe\" -I -B \"%s\\Kit\\games\\khg\\tools\\launch_windows.py\" \"--root=%s\" --prepare \"--game-dir=%s\"", gSelf, gSelf, Root, Game);
	}
	else if (Launcher)
	{
		_snwprintf(Cmd, 32768, L"\"%s\\Kit\\python\\python.exe\" -I -B \"%s\\Kit\\games\\khg\\tools\\launch_windows.py\" \"--root=%s\" --wait %s", gSelf, gSelf, Root, ExtraArgs());
		Job = CreateJobObjectW(NULL, NULL);      /* (what the game starts, itself again among it, is counted in it) */
		if (Job && !AssignProcessToJobObject(Job, GetCurrentProcess())) { CloseHandle(Job); Job = NULL; }
	}
	else
	{
		if (!OuChooseGame(TITLE, G.AppId, IsGameFolder, G.GameHint, Game)) return 1;
		wsprintfW(Cmd, L"\"%s\\Kit\\python\\python.exe\" -I \"%s\\Kit\\games\\khg\\tools\\launch_windows.py\" \"--game-dir=%s\" %s", Root, Root, Game, ExtraArgs());
	}
	Last[0] = 0;
	Code = OuRunSteps(Cmd, Root, L"Klingon Honor Guard: making the game's part from your install", Last, sizeof(Last));
	if (Code == -1) return Fail(L"Could not start Kit\\python\\python.exe.");
	if (Prepare)
	{
		static WCHAR W[700];
		if (!Code) { OuPrint(L"progress 1 Ready to play"); return 0; }
		MultiByteToWideChar(CP_UTF8, 0, Last, -1, W, 700); return Fail(W[0] ? W : L"Making the game's part failed: see System\\KHGData.log.");
	}
	while (Job && GameRuns(Job)) Sleep(500);

	return Code ? 1 : 0;      /* (launch_windows.py tells the player itself what went wrong) */
}
