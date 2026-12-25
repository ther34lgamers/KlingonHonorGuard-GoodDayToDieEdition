/*=============================================================================
	KhgVideo: Klingon Honor Guard's briefing and cutscene videos on OldUnreal 227k (the native module of package KhgVideo).

	The game's WinDrv.dll played its AVI files (Indeo 5) through DirectShow. Here they are converted at install time
	(scripts/convert-videos.sh) into <name>.mpg, MPEG-1 video, and <name>.ogg, the sound. KhgVideo.Open reads both;
	Advance decodes the video with pl_mpeg (third_party/pl_mpeg, MIT, by Dominic Szablewski) up to the wall clock since Open,
	into Frame: a realtime BGRA texture (bRealtimeChanged and RenderTag tell the render device to upload it again). The sound
	is a Sound object holding the Ogg file, played from script. KhgVideoScreen draws the frames.
	Built by scripts/build-video.sh for Linux (amd64, arm64, x86), Windows (x86, x64) and Android (arm64).
=============================================================================*/
#include "Engine.h"

#ifdef _WIN32
#define KHGVIDEO_API DLL_EXPORT
#else
#define KHGVIDEO_API DLL_EXPORT_CLASS      // (on Linux DLL_EXPORT is extern "C")
#endif
#include "KhgVideoClasses.h"

#define PL_MPEG_IMPLEMENTATION
#define PLM_NO_STDIO
#include "pl_mpeg.h"
#include "MacStaticModule.h"

IMPLEMENT_PACKAGE(KhgVideo);
IMPLEMENT_CLASS(UKhgVideo);
MAC_MODULE_CLASS(UKhgVideo);

struct FKhgDecoder
{
	TArray<BYTE> File;      // the .mpg, whole
	plm_t* Plm;
	FTime Start;
	UBOOL bKeyed;           // Mode 1 (KhgVideo.uc) with a valid <name>.key
	INT Frames;             // frames decoded
	TArray<BYTE> Scratch;   // a keyed clip's frame, BGRA, Width x Height
	// <name>.key (tools/video_key.py): the transparent pixels of each frame as runs
	TArray<BYTE> Key;
	TArray<INT> KeyFrame;   // per frame: the offset in Key of its run count
	TArray<BYTE> Mask;      // Width x Height, 1: transparent; made from the runs at MaskOffset
	INT MaskOffset;
	TArray<BYTE> Window;    // Width x Height, 1: inside the comm screen's window (empty: no comm screen under the clip)
};

// The comm screen's window: the dark area around the centre of the picture the keyed clip starts on (buildup.avi's last frame),
// bounded by the panel's yellow line. The briefings' transparency is coded in Indeo's 4x4 blocks, so their outline is a staircase
// a pixel or two over that line; drawn inside the window only, the picture has the panel's own clean edges.
#define WINDOW_DARK 32          // a window pixel: no channel above this
static void FindWindow( FKhgDecoder* D, UTexture* T, INT W, INT H )
{
	D->Window.Empty();
	const BYTE* P = &T->Mips(0).DataArray(0);
	INT Pitch = T->USize * 4;
	#define DARK(x, y) (P[(y) * Pitch + (x) * 4] <= WINDOW_DARK && P[(y) * Pitch + (x) * 4 + 1] <= WINDOW_DARK && P[(y) * Pitch + (x) * 4 + 2] <= WINDOW_DARK)
	if( !DARK(W / 2, H / 2) )
		return;
	TArray<BYTE> In; In.AddZeroed( W * H );
	TArray<INT> Todo; Todo.AddItem( (H / 2) * W + W / 2 ); In(Todo(0)) = 1;
	INT Count = 0;
	while( Todo.Num() )
	{
		INT i = Todo.Pop(), x = i % W, y = i / W;
		Count++;
		INT Next[4][2] = { {x - 1, y}, {x + 1, y}, {x, y - 1}, {x, y + 1} };
		for( INT k = 0; k < 4; k++ )
		{
			INT nx = Next[k][0], ny = Next[k][1];
			if( nx < 0 || ny < 0 || nx >= W || ny >= H || In(ny * W + nx) || !DARK(nx, ny) )
				continue;
			In(ny * W + nx) = 1;
			Todo.AddItem( ny * W + nx );
		}
	}
	#undef DARK
	if( Count * 2 > W * H )     // most of the picture is dark: no comm screen under the clip
		return;
	D->Window.ExchangeArray( &In );
}

static DWORD KeyU32( const TArray<BYTE>& K, INT At )
{
	return K(At) | (K(At + 1) << 8) | (K(At + 2) << 16) | ((DWORD)K(At + 3) << 24);
}

// Reads <name>.key: "KHGK", width, height, frames, then per frame a run count (0xFFFFFFFF: the previous frame's runs) and the
// (first pixel, count) runs. False when it is missing or does not fit the video.
static UBOOL LoadKey( FKhgDecoder* D, const FString& Path, INT W, INT H )
{
	if( !appLoadFileToArray( D->Key, *Path ) || D->Key.Num() < 16 || appMemcmp( &D->Key(0), "KHGK", 4 ) != 0 )
		return 0;
	if( (INT)KeyU32(D->Key, 4) != W || (INT)KeyU32(D->Key, 8) != H )
		return 0;
	INT N = KeyU32(D->Key, 12), At = 16, Prev = -1;
	for( INT i = 0; i < N; i++ )
	{
		if( At + 4 > D->Key.Num() )
			return 0;
		DWORD Count = KeyU32(D->Key, At);
		if( Count == 0xFFFFFFFF )
		{
			if( Prev < 0 )
				return 0;
			D->KeyFrame.AddItem( Prev );
			At += 4;
			continue;
		}
		if( At + 4 + (INT)Count * 8 > D->Key.Num() )
			return 0;
		for( DWORD r = 0; r < Count; r++ )
		{
			DWORD First = KeyU32(D->Key, At + 4 + r * 8), Num = KeyU32(D->Key, At + 8 + r * 8);
			if( First > (DWORD)(W * H) || Num > (DWORD)(W * H) - First )
				return 0;
		}
		D->KeyFrame.AddItem( At );
		Prev = At;
		At += 4 + Count * 8;
	}
	return D->KeyFrame.Num() > 0;
}

static void MakeMask( FKhgDecoder* D, INT At )
{
	appMemzero( &D->Mask(0), D->Mask.Num() );
	DWORD Count = KeyU32(D->Key, At);
	for( DWORD r = 0; r < Count; r++ )
		appMemset( &D->Mask(KeyU32(D->Key, At + 4 + r * 8)), 1, KeyU32(D->Key, At + 8 + r * 8) );
	D->MaskOffset = At;
}

static FKhgDecoder* GetDecoder( UKhgVideo* V )
{
	FKhgDecoder* D;
	appMemcpy( &D, V->Decoder, sizeof(D) );
	return D;
}
static void SetDecoder( UKhgVideo* V, FKhgDecoder* D )
{
	appMemzero( V->Decoder, sizeof(V->Decoder) );
	appMemcpy( V->Decoder, &D, sizeof(D) );
}

static INT NextPow2( INT N )
{
	INT P = 1;
	while( P < N )
		P <<= 1;
	return P;
}

void UKhgVideo::CloseVideo()
{
	FKhgDecoder* D = GetDecoder(this);
	if( D )
	{
		if( D->Plm )
			plm_destroy( D->Plm );
		delete D;
		SetDecoder( this, NULL );
	}
	Audio = NULL;
	Time = 0.f;
}

void UKhgVideo::Destroy()
{
	CloseVideo();
	Super::Destroy();
}

void UKhgVideo::execOpen( FFrame& Stack, RESULT_DECL )
{
	P_GET_STR(Folder);
	P_GET_STR(Name);
	P_GET_INT_OPTX(Mode, 0);
	P_FINISH;
	CloseVideo();
	*(UBOOL*)Result = 0;

	FKhgDecoder* D = new FKhgDecoder;
	D->Plm = NULL;
	D->bKeyed = 0;
	D->Frames = 0;
	D->MaskOffset = -1;
	FString Path = Folder + Name + TEXT(".mpg");
	if( !appLoadFileToArray( D->File, *Path ) || D->File.Num() == 0 )
	{
		debugf( TEXT("KhgVideo: cannot read %ls"), *Path );
		delete D;
		return;
	}
	D->Plm = plm_create_with_memory( &D->File(0), D->File.Num(), 0 );
	if( !D->Plm || !plm_probe( D->Plm, 5000 * 1024 ) || plm_get_width(D->Plm) <= 0 )
	{
		debugf( TEXT("KhgVideo: no MPEG-1 video in %ls"), *Path );
		if( D->Plm )
			plm_destroy( D->Plm );
		delete D;
		return;
	}
	plm_set_audio_enabled( D->Plm, 0 );
	plm_set_loop( D->Plm, 0 );
	Width = plm_get_width( D->Plm );
	Height = plm_get_height( D->Plm );
	Duration = (FLOAT)plm_get_duration( D->Plm );

	// a texture of the next power-of-two size, kept while the sizes allow (the clips of a sequence share one)
	INT USize = NextPow2(Width), VSize = NextPow2(Height);
	UBOOL bKeep = (Mode & 2) != 0 && Frame && Frame->USize == USize && Frame->VSize == VSize;
	if( !Frame || Frame->USize != USize || Frame->VSize != VSize )
	{
		Frame = new( UObject::GetTransientPackage(), NAME_None, RF_Transient ) UTexture( TEXF_BGRA8, USize, VSize );
		Frame->bRealtime = 1;
		Frame->Palette = NULL;
		if( Frame->Mips.Num() == 0 )
			new( Frame->Mips ) FMipmap( Frame->UBits, Frame->VBits, USize * VSize * 4 );
		if( Frame->Mips(0).DataArray.Num() < USize * VSize * 4 )
		{
			Frame->Mips(0).DataArray.Empty();
			Frame->Mips(0).DataArray.Add( USize * VSize * 4 );
		}
	}
	// opaque black (pl_mpeg writes B, G, R and leaves the fourth byte alone), or the previous clip's picture (Mode 2)
	if( !bKeep )
	{
		DWORD* Px = (DWORD*)&Frame->Mips(0).DataArray(0);
		for( INT i = 0; i < Frame->Mips(0).DataArray.Num() / 4; i++ )
			Px[i] = 0xFF000000;
	}
	// keyed (Mode 1): drawn without the transparent pixels <name>.key gives; opaque without one (the cutscenes)
	if( (Mode & 1) && LoadKey( D, Folder + Name + TEXT(".key"), Width, Height ) )
	{
		D->bKeyed = 1;
		D->Scratch.Add( Width * Height * 4 );
		D->Mask.Add( Width * Height );
		if( bKeep )
			FindWindow( D, Frame, Width, Height );
	}
	else if( Mode & 1 )
		debugf( TEXT("KhgVideo: %ls plays opaque (no transparency in %ls%ls.key)"), *Name, *Folder, *Name );
	Frame->bRealtimeChanged = 1;
	Frame->RenderTag++;

	// the sound, if there is one: an Ogg file held by a Sound (227's audio subsystems decode it)
	FString SoundPath = Folder + Name + TEXT(".ogg");
	USound* S = new( UObject::GetTransientPackage(), NAME_None, RF_Transient ) USound;
	TArray<BYTE> Ogg;
	if( appLoadFileToArray( Ogg, *SoundPath ) && Ogg.Num() > 0 )
	{
		S->Data.Add( Ogg.Num() );
		appMemcpy( &S->Data(0), &Ogg(0), Ogg.Num() );
		S->FileType = FName( TEXT("ogg") );
		S->OriginalSize = Ogg.Num();
		Audio = S;
	}

	D->Start = appSeconds();
	SetDecoder( this, D );
	*(UBOOL*)Result = 1;
}

void UKhgVideo::execAdvance( FFrame& Stack, RESULT_DECL )
{
	P_FINISH;
	FKhgDecoder* D = GetDecoder(this);
	if( !D || !D->Plm )
	{
		*(UBOOL*)Result = 0;
		return;
	}
	FLOAT Now = appSeconds() - D->Start;
	plm_frame_t* Last = NULL;
	UBOOL bChanged = 0;
	while( !plm_has_ended(D->Plm) && plm_get_time(D->Plm) <= Now )
	{
		plm_frame_t* F = plm_decode_video( D->Plm );
		if( !F )
			break;
		D->Frames++;
		if( !D->bKeyed )
		{
			Last = F;
			continue;
		}
		// keyed: every frame counts (transparent pixels keep what earlier frames drew, as on WinDrv.dll's surface)
		INT At = D->KeyFrame( Min(D->Frames, D->KeyFrame.Num()) - 1 );
		if( At != D->MaskOffset )
			MakeMask( D, At );
		BYTE* S = &D->Scratch(0);
		plm_frame_to_bgra( F, S, Width * 4 );
		const BYTE* M = &D->Mask(0);
		const BYTE* Win = D->Window.Num() ? &D->Window(0) : NULL;
		for( INT y = 0; y < Height; y++ )
		{
			const BYTE* Src = S + y * Width * 4;
			BYTE* Dst = &Frame->Mips(0).DataArray(y * Frame->USize * 4);
			for( INT x = 0; x < Width; x++, Src += 4, Dst += 4, M++ )
				if( !*M && (!Win || Win[y * Width + x]) )
				{
					Dst[0] = Src[0]; Dst[1] = Src[1]; Dst[2] = Src[2]; Dst[3] = 0xFF;
				}
		}
		bChanged = 1;
	}
	if( Last && Frame && Frame->Mips.Num() )
	{
		plm_frame_to_bgra( Last, &Frame->Mips(0).DataArray(0), Frame->USize * 4 );
		bChanged = 1;
	}
	if( bChanged )
	{
		Frame->bRealtimeChanged = 1;
		Frame->RenderTag++;
	}
	Time = Now;
	*(UBOOL*)Result = !plm_has_ended(D->Plm) || Now < Duration;
}

void UKhgVideo::execClose( FFrame& Stack, RESULT_DECL )
{
	P_FINISH;
	CloseVideo();
}

// The game's CD music (KhgCDMusic): an Ogg file as a Music, kept (RF_Standalone) so that the track playing outlives level changes
void UKhgVideo::execLoadMusic( FFrame& Stack, RESULT_DECL )
{
	P_GET_STR(File);
	P_GET_STR(Name);
	P_FINISH;
	UMusic* M = FindObject<UMusic>( UObject::GetTransientPackage(), *Name, 1 );
	if( !M )
	{
		TArray<BYTE> Ogg;
		if( appLoadFileToArray( Ogg, *File ) && Ogg.Num() > 0 )
		{
			M = new( UObject::GetTransientPackage(), FName(*Name), RF_Transient | RF_Standalone ) UMusic;
			M->Data.Add( Ogg.Num() );
			appMemcpy( &M->Data(0), &Ogg(0), Ogg.Num() );
			M->FileType = FName( TEXT("ogg") );
			M->OriginalSize = Ogg.Num();
		}
	}
	*(UMusic**)Result = M;
}
IMPLEMENT_FUNCTION( UKhgVideo, -1, execLoadMusic );
IMPLEMENT_FUNCTION( UKhgVideo, -1, execOpen );
IMPLEMENT_FUNCTION( UKhgVideo, -1, execAdvance );
IMPLEMENT_FUNCTION( UKhgVideo, -1, execClose );
