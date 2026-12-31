#!/usr/bin/env bash
# ffmpeg and ffprobe for the macOS app (Contents/Resources/ffmpeg): the first start converts the game's videos and the CD music
# with them (tools/make_game_data.py, video_key.py); DS9 The Fallen's Mac app carries it too, for its sounds (raw PCM
# in, Ogg Vorbis out: tools/ds9_sounds.py, hence the pcm_s16le demuxer). The Windows build's sources and configuration
# (build-ffmpeg-windows.sh: LGPL, only what that needs, static), built on a Mac with Apple's clang for arm64 and x86_64 and
# joined with lipo. The x86_64 slice has no x86 assembly (--disable-x86asm: a Mac has no nasm); the videos are short.
#
#   scripts/build-ffmpeg-macos.sh
#   -> build/macos/khg/ffmpeg/{ffmpeg, ffprobe, LICENSE-LGPL-2.1.txt, BUILD.txt, source/*.tar.xz}
#
# On Linux it downloads and checks the sources (the Windows build's folder, build/dl/ffmpeg-windows) and runs on the Mac over
# SSH (scripts/macos/remote.sh), from where the result comes back. Needs Xcode's command line tools there (clang, make, lipo).
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
dl="$repo/build/dl/ffmpeg-windows"
deps=(
  "https://ffmpeg.org/releases/ffmpeg-8.0.1.tar.xz 05ee0b03119b45c0bdb4df654b96802e909e0a752f72e4fe3794f487229e5a41"
  "https://downloads.xiph.org/releases/ogg/libogg-1.3.6.tar.xz 5c8253428e181840cd20d41f3ca16557a9cc04bad4a3d04cce84808677fa1061"
  "https://downloads.xiph.org/releases/vorbis/libvorbis-1.3.7.tar.xz b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b"
)
sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
mkdir -p "$dl"
for d in "${deps[@]}"; do
  read -r url sum <<< "$d"; f="$dl/$(basename "$url")"
  [[ -f "$f" ]] || { curl -sSfL -o "$f.part" "$url"; mv "$f.part" "$f"; }
  [[ "$(sha "$f")" == "$sum" ]] || { echo "checksum mismatch: $f (delete it and run again)" >&2; exit 1; }
done
if [[ $(uname) != Darwin ]]; then
  exec env MAC_SYNC="build/dl/ffmpeg-windows" "$repo/scripts/macos/remote.sh" scripts/build-ffmpeg-macos.sh "$@"
fi

top="$repo/build/macos/khg/ffmpeg"; base="$repo/build/macos/khg/ffmpeg-work"; jobs="$(sysctl -n hw.ncpu)"; min=11.0
rm -rf "$top" "$base"; mkdir -p "$top/source" "$base"
for arch in arm64 x86_64; do
  work="$base/$arch"; pfx="$work/prefix"; mkdir -p "$pfx/bin"
  for t in libogg-1.3.6 libvorbis-1.3.7 ffmpeg-8.0.1; do tar -xf "$dl/$t.tar.xz" -C "$work"; done
  cflags="-arch $arch -mmacosx-version-min=$min -O2"; host="$arch-apple-darwin"; [[ $arch == arm64 ]] && host=aarch64-apple-darwin
  echo "== $arch: libogg, libvorbis"
  ( cd "$work/libogg-1.3.6" && ./configure -q --host="$host" --prefix="$pfx" --disable-shared --enable-static CFLAGS="$cflags" > /dev/null &&
    make -s -j"$jobs" > /dev/null && make -s install > /dev/null )
  # (its configure adds -force_cpusubtype_ALL on Darwin, which Apple's linker no longer takes)
  sed -i '' 's/ -force_cpusubtype_ALL//g' "$work/libvorbis-1.3.7/configure"
  ( cd "$work/libvorbis-1.3.7" && ./configure -q --host="$host" --prefix="$pfx" --disable-shared --enable-static --disable-docs \
      --disable-examples --disable-oggtest --with-ogg="$pfx" CFLAGS="$cflags" > /dev/null && make -s -j"$jobs" > /dev/null && make -s install > /dev/null )
  # (no pkg-config on a Mac: what ffmpeg's configure asks of it for ogg, vorbis and vorbisenc, from the prefix)
  cat > "$pfx/bin/pkg-config" <<EOF
#!/bin/sh
mode=""; pkg=""
[ "\$1" = --version ] && { echo 0.29.2; exit 0; }
for a in "\$@"; do case "\$a" in --exists|--cflags|--libs|--modversion) mode=\$a ;; --*) ;; *) [ -z "\$pkg" ] && pkg=\$a ;; esac; done
[ -f "$pfx/lib/pkgconfig/\$pkg.pc" ] || { echo "no \$pkg" >&2; exit 1; }
case "\$mode" in
  --cflags) echo "-I$pfx/include" ;;
  --libs) case "\$pkg" in ogg) echo "-L$pfx/lib -logg" ;; vorbis) echo "-L$pfx/lib -lvorbis -logg -lm" ;;
          vorbisenc) echo "-L$pfx/lib -lvorbisenc -lvorbis -logg -lm" ;; *) echo "-L$pfx/lib -l\$pkg" ;; esac ;;
  --modversion) sed -n 's/^Version: *//p' "$pfx/lib/pkgconfig/\$pkg.pc" ;;
esac
EOF
  chmod +x "$pfx/bin/pkg-config"
  echo "== $arch: ffmpeg"
  # Its configure line goes into the binaries (ffmpeg -version prints it): the libraries' folder relative to ffmpeg's own, where it is
  # configured and made, and a --prefix that is no folder of this machine (nothing is installed there)
  conf=(--target-os=darwin --arch="$arch" --enable-cross-compile --cc="clang -arch $arch" --pkg-config=../prefix/bin/pkg-config
    --prefix=/ffmpeg --disable-shared --enable-static --disable-debug --disable-doc --disable-ffplay --disable-network
    --disable-autodetect --disable-everything
    --enable-protocol=file,pipe,fd
    --enable-demuxer=avi,ogg,wav,flac,mp3,mpegps,rawvideo,pcm_s16le
    --enable-decoder=indeo5,adpcm_ms,adpcm_ima_wav,pcm_s16le,pcm_u8,vorbis,flac,mp3,mp3float,mpeg1video,rawvideo
    --enable-encoder=mpeg1video,libvorbis,rawvideo
    --enable-muxer=mpeg1system,mpeg1video,ogg,rawvideo,null
    --enable-parser=mpegvideo,vorbis,flac,mpegaudio
    --enable-filter=scale,format,aformat,aresample,fps,null,anull,setpts,asetpts,trim,atrim,copy,anullsink,nullsink
    --enable-libvorbis --extra-cflags="-mmacosx-version-min=$min -I../prefix/include" --extra-ldflags="-mmacosx-version-min=$min -L../prefix/lib")
  [[ $arch == x86_64 ]] && conf+=(--disable-x86asm)
  ( cd "$work/ffmpeg-8.0.1" && ./configure "${conf[@]}" > "$work/configure.log" &&
    make -s -j"$jobs" ffmpeg ffprobe > "$work/make.log" 2>&1 ) || { echo "ffmpeg build failed: see $work/configure.log, make.log, ffmpeg-8.0.1/ffbuild/config.log" >&2; exit 1; }
done
for t in ffmpeg ffprobe; do
  lipo -create -output "$top/$t" "$base/arm64/ffmpeg-8.0.1/$t" "$base/x86_64/ffmpeg-8.0.1/$t"
  strip -x "$top/$t"; codesign --force -s - "$top/$t" 2>/dev/null
done
# only the system's libraries
otool -L "$top/ffmpeg" "$top/ffprobe" | awk '/:$/ { next } $1 !~ /^\/(usr\/lib|System\/Library)\// { print "not a system library: " $1; bad = 1 } END { exit bad }'
cp "$base/arm64/ffmpeg-8.0.1/COPYING.LGPLv2.1" "$top/LICENSE-LGPL-2.1.txt"
cp "$dl/ffmpeg-8.0.1.tar.xz" "$dl/libogg-1.3.6.tar.xz" "$dl/libvorbis-1.3.7.tar.xz" "$top/source/"
{ echo "ffmpeg and ffprobe: FFmpeg 8.0.1 (LGPL 2.1 or later) with libvorbis 1.3.7 and libogg 1.3.6 (BSD), built for macOS"
  echo "(arm64 and x86_64, macOS $min or newer) by build-ffmpeg-macos.sh of this repository with"
  echo "$(clang --version | head -1). The sources are in source/ (as published by ffmpeg.org and xiph.org). For each architecture:"
  echo "libvorbis's configure without -force_cpusubtype_ALL (sed 's/ -force_cpusubtype_ALL//g': Apple's linker no longer takes it)."
  echo "libogg and libvorbis: ./configure --host=<arch>-apple-darwin --disable-shared --enable-static CFLAGS=\"-arch <arch> -mmacosx-version-min=$min -O2\"."
  echo "FFmpeg: ./configure ${conf[*]}" | sed "s|\.\./prefix|<prefix>|g; s|x86_64|<arch>|g"
  echo "(x86_64 adds --disable-x86asm) then make ffmpeg ffprobe; the two architectures joined with lipo -create." ; } > "$top/BUILD.txt"
rm -rf "$base"
lipo -archs "$top/ffmpeg"; ls -la "$top" | awk '$5 > 0 {print $5, $9}'
