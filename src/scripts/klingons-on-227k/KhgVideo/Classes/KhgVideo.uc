//=============================================================================
// KhgVideo: one video, decoded by the native module KhgVideo (src/native/KhgVideo: pl_mpeg). The game's AVI files
// (Indeo 5) are converted at install time into <name>.mpg (MPEG-1 video) and <name>.ogg (its sound) in the Videos folder
// (scripts/convert-videos.sh). Frames go into Frame, a realtime BGRA texture with the picture at its top left,
// timed by the wall clock, so a video plays on while the game is paused.
//=============================================================================
class KhgVideo extends Object
	native
	transient;

var const Texture Frame;      // the picture: Width x Height at the top left of a power-of-two texture
var const Sound Audio;        // the video's sound (<name>.ogg), None when the file is missing
var const int Width, Height;  // the video's size in pixels
var const float Duration;     // seconds
var const float Time;         // seconds played
var const transient int Decoder[2];   // the native decoder (a pointer)

// Opens <name>.mpg (and <name>.ogg) in Folder; false when the video cannot be read. Mode, as WinDrv.dll's player drew:
//   1 (keyed): the clip is drawn over the picture already in Frame, without its transparent pixels. The comm screen's
//     briefings are Indeo 5 with transparency; WinDrv.dll took the colour of their first frame (transparent as a whole) as the
//     colour key of a DirectDraw blit and so drew them over buildup.avi's last frame. The conversion keeps the transparent
//     area of each frame in <name>.key (tools/video_key.py); a clip without one is drawn opaque.
//   2 (keep): Frame keeps the previous clip's last picture instead of starting black.
native final function bool Open( string Folder, string Name, optional int Mode );
// Decodes up to the wall clock since Open; false once the video has ended.
native final function bool Advance();
native final function Close();
// The Ogg file File as a Music (227k's audio plays Ogg music), named Name in the transient package and kept for the session:
// the game's CD tracks (KhgCDMusic). None when the file cannot be read.
native static final function Music LoadMusic( string File, string Name );
