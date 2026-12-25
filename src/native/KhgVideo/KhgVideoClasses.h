/*===========================================================================
	C++ side of KhgVideo.KhgVideo (src/scripts/klingons-on-227k/KhgVideo/Classes/KhgVideo.uc), as 227k's ucc writes
	it (KhgVideo/Inc/KhgVideoClasses.h of a build), with the native functions declared. Keep the members in the order ucc
	gives them (ints, floats, then object references) when the script class changes.
===========================================================================*/
#if ((_MSC_VER) || (HAVE_PRAGMA_PACK))
#pragma pack (push,OBJECT_ALIGNMENT)
#endif

#ifndef KHGVIDEO_API
#define KHGVIDEO_API DLL_IMPORT
#endif

class KHGVIDEO_API UKhgVideo : public UObject
{
public:
	INT Width GCC_PACK(INT_ALIGNMENT);
	INT Height;
	INT Decoder[2];
	FLOAT Duration;
	FLOAT Time;
	class UTexture* Frame;
	class USound* Audio;
	DECLARE_FUNCTION(execOpen);
	DECLARE_FUNCTION(execAdvance);
	DECLARE_FUNCTION(execClose);
	DECLARE_FUNCTION(execLoadMusic);
	DECLARE_CLASS(UKhgVideo,UObject,CLASS_Transient,KhgVideo)
	NO_DEFAULT_CONSTRUCTOR(UKhgVideo)
	void Destroy();
	void CloseVideo();
};

#if ((_MSC_VER) || (HAVE_PRAGMA_PACK))
#pragma pack (pop)
#endif
