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

static int Fail(const WCHAR* Text) { MessageBoxW(NULL, Text, TITLE, MB_OK | MB_ICONEXCLAMATION); return 1; }

/* a Klingon Honor Guard install: System\Klingons.u, Maps, Textures, Sounds */
static BOOL IsGameFolder(const WCHAR* Dir)
{
	WCHAR S[MAX_PATH];
	OuJoin(S, Dir, L"System");
	return S[0] && OuExists(S, L"Klingons.u") && OuExists(Dir, L"Maps") && OuExists(Dir, L"Textures") && OuExists(Dir, L"Sounds");
}

static BOOL StartsWithI(const WCHAR* S, const WCHAR* P) { return !_wcsnicmp(S, P, lstrlenW(P)); }
static BOOL EndsWithI(const WCHAR* S, const WCHAR* P) { int a = lstrlenW(S), b = lstrlenW(P); return a >= b && !_wcsicmp(S + a - b, P); }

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
	wsprintfW(Cmd, L"\"%s\\Kit\\python\\python.exe\" -I \"%s\\Kit\\games\\khg\\tools\\ou_patch.py\" \"%s\"", Target, Target, Target);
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

int WINAPI wWinMain(HINSTANCE Inst, HINSTANCE Prev, LPWSTR CmdLine, int Show)
{
	static WCHAR Cmd[32768]; WCHAR Root[MAX_PATH], Game[MAX_PATH]; char Last[600]; OuGame G; int Code;
	(void)Inst; (void)Prev; (void)CmdLine; (void)Show;
	ZeroMemory(&G, sizeof(G));
	G.AppName = TITLE; G.AppId = L"KlingonHonorGuard-227"; G.Engine = OuFind(L"227k-windows"); G.EngineWhat = L"OldUnreal's Unreal 227k_15 patch";
	G.Map = MapEntry; G.OwnFolder = TRUE; G.IsGameFolder = IsGameFolder; G.GameHint = L"the one with System, Maps, Textures, Sounds and Avi";
	G.PayloadDir = L"payload"; G.PayloadId = PORT_ID; G.Patch = Patch; G.StampFile = L"OldUnreal-port-setup.txt";
	if (!G.Engine) return Fail(L"This program has no download for 227k.");
	if (!OuEnsure(&G, Root)) return 1;
	if (!OuExists(Root, L"Kit")) return Fail(L"The Kit folder next to this program was not found: extract the whole zip and start again.");
	if (!OuChooseGame(TITLE, G.AppId, IsGameFolder, G.GameHint, Game)) return 1;
	wsprintfW(Cmd, L"\"%s\\Kit\\python\\python.exe\" -I \"%s\\Kit\\games\\khg\\tools\\launch_windows.py\" \"--game-dir=%s\" %s", Root, Root, Game, ExtraArgs());
	Last[0] = 0;
	Code = OuRunSteps(Cmd, Root, L"Klingon Honor Guard: making the game's part from your install", Last, sizeof(Last));
	if (Code == -1) return Fail(L"Could not start Kit\\python\\python.exe.");
	return Code ? 1 : 0;      /* (launch_windows.py tells the player itself what went wrong) */
}
