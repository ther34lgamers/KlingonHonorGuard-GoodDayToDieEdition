#!/usr/bin/env bash
# ffmpeg.exe and ffprobe.exe for the Windows releases: the first start converts the game's videos and the CD music with them
# (tools/make_game_data.py, video_key.py). A small LGPL build with only what that needs, static (no DLLs):
#   demuxers avi, ogg, wav, flac, mp3; decoders indeo5, adpcm_ms, pcm, vorbis, flac, mp3 (the player's CD rips); encoders
#   mpeg1video, libvorbis (libogg and libvorbis, BSD), rawvideo; muxers mpeg (MPEG-1 system), ogg, rawvideo; the filters for
#   pixel and sample formats and frame rates.
#
#   scripts/build-ffmpeg-windows.sh [x86|x64 ...]     (default both)
#   -> build/khg/ffmpeg/windows-<arch>/{ffmpeg.exe, ffprobe.exe, LICENSE-LGPL-2.1.txt, BUILD.txt, source/*.tar.xz}
#
# Sources: ffmpeg 8.0.1 (signed by FFmpeg's release key FCF986EA15E6E293A5644F10B4322F04D67658D8; checked when it was pinned),
# libogg 1.3.6 and libvorbis 1.3.7 (xiph.org's SHA256SUMS), downloaded to build/dl/ffmpeg-windows and checked against the sums
# below. The release zips carry the three tarballs and BUILD.txt (this configuration): the source of the binaries (LGPL 2.1).
# Needs i686-w64-mingw32-gcc / x86_64-w64-mingw32-gcc, nasm, make, curl.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
dl="$repo/build/dl/ffmpeg-windows"; mkdir -p "$dl"
deps=(
  "https://ffmpeg.org/releases/ffmpeg-8.0.1.tar.xz 05ee0b03119b45c0bdb4df654b96802e909e0a752f72e4fe3794f487229e5a41"
  "https://downloads.xiph.org/releases/ogg/libogg-1.3.6.tar.xz 5c8253428e181840cd20d41f3ca16557a9cc04bad4a3d04cce84808677fa1061"
  "https://downloads.xiph.org/releases/vorbis/libvorbis-1.3.7.tar.xz b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b"
)
for d in "${deps[@]}"; do
  read -r url sum <<< "$d"; f="$dl/$(basename "$url")"
  [[ -f "$f" ]] || { curl -sSfL -o "$f.part" "$url"; mv "$f.part" "$f"; }
  echo "$sum  $f" | sha256sum -c --quiet - || { echo "checksum mismatch: $f (delete it and run again)" >&2; exit 1; }
done
archs=("$@"); [[ ${#archs[@]} -gt 0 ]] || archs=(x86 x64)
jobs="$(nproc)"
for arch in "${archs[@]}"; do
  case "$arch" in
    x86) host=i686-w64-mingw32; farch=x86 ;;
    x64) host=x86_64-w64-mingw32; farch=x86_64 ;;
    *) echo "unknown arch $arch (x86, x64)" >&2; exit 2 ;;
  esac
  command -v "$host-gcc" > /dev/null || { echo "$host-gcc is needed (mingw-w64)" >&2; exit 2; }
  work="$repo/build/khg/ffmpeg/work-$arch"; pfx="$work/prefix"; out="$repo/build/khg/ffmpeg/windows-$arch"
  rm -rf "$work" "$out"; mkdir -p "$work" "$pfx" "$out/source"
  for t in libogg-1.3.6 libvorbis-1.3.7 ffmpeg-8.0.1; do tar -xf "$dl/$t.tar.xz" -C "$work"; done
  echo "== $arch: libogg, libvorbis"
  ( cd "$work/libogg-1.3.6" && ./configure -q --host="$host" --prefix="$pfx" --disable-shared --enable-static CFLAGS="-O2" > /dev/null &&
    make -s -j"$jobs" > /dev/null && make -s install > /dev/null )
  ( cd "$work/libvorbis-1.3.7" && PKG_CONFIG_PATH="$pfx/lib/pkgconfig" PKG_CONFIG_LIBDIR="$pfx/lib/pkgconfig" ./configure -q --host="$host" --prefix="$pfx" --disable-shared --enable-static --disable-docs \
      --disable-examples --disable-oggtest --with-ogg="$pfx" CFLAGS="-O2" > /dev/null && make -s -j"$jobs" > /dev/null && make -s install > /dev/null )
  echo "== $arch: ffmpeg"
  # Its configure line goes into the binaries (ffmpeg -version prints it): the libraries' folder relative to ffmpeg's own, where it is
  # configured and made, and a --prefix that is no folder of this machine (nothing is installed there)
  conf=(--target-os=mingw32 --arch="$farch" --cross-prefix="$host-" --enable-cross-compile --pkg-config=pkg-config
    --prefix=/ffmpeg --disable-shared --enable-static --disable-debug --disable-doc --disable-ffplay --disable-network
    --disable-autodetect --enable-w32threads --disable-everything
    --enable-protocol=file,pipe
    --enable-demuxer=avi,ogg,wav,flac,mp3,mpegps,rawvideo
    --enable-decoder=indeo5,adpcm_ms,adpcm_ima_wav,pcm_s16le,pcm_u8,vorbis,flac,mp3,mp3float,mpeg1video,rawvideo
    --enable-encoder=mpeg1video,libvorbis,rawvideo
    --enable-muxer=mpeg1system,mpeg1video,ogg,rawvideo,null
    --enable-parser=mpegvideo,vorbis,flac,mpegaudio
    --enable-filter=scale,format,aformat,aresample,fps,null,anull,setpts,asetpts,trim,atrim,copy,anullsink,nullsink
    --enable-libvorbis --extra-cflags="-I../prefix/include" --extra-ldflags="-L../prefix/lib -static" --pkg-config-flags=--static)
  ( cd "$work/ffmpeg-8.0.1" && PKG_CONFIG_PATH="$pfx/lib/pkgconfig" PKG_CONFIG_LIBDIR="$pfx/lib/pkgconfig" ./configure "${conf[@]}" > "$work/configure.log" &&
    make -s -j"$jobs" ffmpeg.exe ffprobe.exe > "$work/make.log" 2>&1 ) || { echo "ffmpeg build failed: see $work/configure.log, make.log, ffmpeg-8.0.1/ffbuild/config.log" >&2; exit 1; }
  "$host-strip" -o "$out/ffmpeg.exe" "$work/ffmpeg-8.0.1/ffmpeg.exe"
  "$host-strip" -o "$out/ffprobe.exe" "$work/ffmpeg-8.0.1/ffprobe.exe"
  sed 's/$/\r/' "$work/ffmpeg-8.0.1/COPYING.LGPLv2.1" > "$out/LICENSE-LGPL-2.1.txt"
  cp "$dl/ffmpeg-8.0.1.tar.xz" "$dl/libogg-1.3.6.tar.xz" "$dl/libvorbis-1.3.7.tar.xz" "$out/source/"
  { echo "ffmpeg.exe and ffprobe.exe: FFmpeg 8.0.1 (LGPL 2.1 or later) with libvorbis 1.3.7 and libogg 1.3.6 (BSD), built for"
    echo "Windows $arch by scripts/build-ffmpeg-windows.sh with mingw-w64 ($("$host-gcc" -dumpversion))."
    echo "The sources are in source/ (as published by ffmpeg.org and xiph.org). libogg and libvorbis: ./configure --host=$host"
    echo "--disable-shared --enable-static. FFmpeg: ./configure ${conf[*]}" | sed "s|\.\./prefix|<prefix>|g"
    echo "then make ffmpeg.exe ffprobe.exe." ; } | sed 's/$/\r/' > "$out/BUILD.txt"
  file "$out/ffmpeg.exe" | cut -d: -f2; ls -la "$out" | awk '{print $5, $9}' | command grep exe
done
