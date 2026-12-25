#!/usr/bin/env python3
"""The transparent area of the comm screen's briefings, frame by frame: <name>.key beside <name>.mpg, for KhgVideo's keyed clips.

The briefings (Brief*.avi but Brief03a, kcs4-1.avi) are Indeo 5 with transparency. The game's WinDrv.dll drew them with a DirectDraw
colour key over buildup.avi's last frame, the communicator screen (UWindowsViewport::RenderStreamToSurface, docs/PHASE0_RESULTS.md).
ffmpeg's Indeo 5 decoder does not apply the transparency: there the transparent area comes out in one exact colour per frame
(grey; it changes during a clip) and the clip's first frame, transparent as a whole, is uniform mid grey. The MPEG-1 conversion
blurs that colour into the picture, and dark picture areas lie within a level or two of it, so the area is taken here from the
lossless decode, in the source's own YUV 4:1:0: on each row, the runs of pixels with exactly the corner's luma that touch a 4x4
chroma block of exactly the corner's chroma. (The blocks along the edge mix the picture's chroma into transparent pixels; their
luma is still the corner's, and they continue a run of the surround.) Beside such a run, up to NEAR_RUN pixels of Indeo's noise
(luma and chroma within NEAR_Y and NEAR_C of the corner's) are taken too.

  video_key.py <clip.avi> <out.key>      exit 0: written; 3: not a transparency clip (no file)

A clip is a transparency clip when its first frame is uniform and not black (the cutscenes start on black). The frames are
decoded at the MPEG's 30 fps, as the conversion makes them (tools/make_game_data.py), so frame N here is frame N there.

<out.key>, little endian: "KHGK", width, height, frames (u32 each); per frame a u32 count of runs and that many (first pixel,
pixel count) pairs (u32 each) of transparent pixels, numbered row by row; a count of 0xFFFFFFFF: the previous frame's runs.
Standard library only (it runs on the player's machine at the first start).
"""
import os, re, shutil, struct, subprocess, sys

KEY_MAGIC = b"KHGK"
NEAR_Y, NEAR_C, NEAR_RUN = 4, 2, 8       # luma and chroma tolerance and the widest stretch of noise taken beside a transparent run
SAME = 0xFFFFFFFF


def size(ffprobe, src):
    out = subprocess.run([ffprobe, "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0", src],
                         capture_output=True, text=True).stdout.strip().split(",")
    return int(out[0]), int(out[1])


def frame_runs(y, u, v, w, h):
    """(first pixel, count) of the transparent runs of a YUV 4:1:0 frame (planes y, u, v), keyed on the corner pixel."""
    yk, uk, vk = y[0], u[0], v[0]; bw = w // 4
    # per chroma block: 1 where its chroma is exactly the key's (big-integer AND of the two planes' 0/1 maps: C speed)
    ut = u.translate(bytes(1 if i == uk else 0 for i in range(256))); vt = v.translate(bytes(1 if i == vk else 0 for i in range(256)))
    blocks = (int.from_bytes(ut, "big") & int.from_bytes(vt, "big")).to_bytes(len(ut), "big")
    def near(x, row):                                      # Indeo's noise in the transparent area next to the picture
        b = (row // 4) * bw + x // 4
        return abs(y[row * w + x] - yk) <= NEAR_Y and abs(u[b] - uk) <= NEAR_C and abs(v[b] - vk) <= NEAR_C
    out = []
    for m in re.finditer(re.escape(bytes([yk])) + b"+", y):
        s, e = m.start(), m.end()
        while s < e:                                       # split at the ends of rows
            row = s // w; re_ = min(e, (row + 1) * w); x0, x1 = s - row * w, re_ - row * w
            b0 = (row // 4) * bw
            if 1 in blocks[b0 + x0 // 4: b0 + (x1 - 1) // 4 + 1]:
                # widened through the noise beside it, at most NEAR_RUN pixels each way
                a0, a1 = x0, x1
                while a0 > 0 and x0 - a0 < NEAR_RUN and near(a0 - 1, row): a0 -= 1
                while a1 < w and a1 - x1 < NEAR_RUN and near(a1, row): a1 += 1
                st, ln = row * w + a0, a1 - a0
                if out and out[-1][0] + out[-1][1] >= st:      # touches or overlaps the previous run (also across rows)
                    out[-1] = (out[-1][0], max(out[-1][0] + out[-1][1], st + ln) - out[-1][0])
                else: out.append((st, ln))
            s = re_
    return out


def make_key(ffmpeg, ffprobe, src, out):
    """Writes out (the runs of each frame) and returns True when src is a transparency clip; False otherwise (no file)."""
    w, h = size(ffprobe, src)
    if w % 4 or h % 4: return False
    ny, nc = w * h, (w // 4) * (h // 4); n = ny + 2 * nc
    p = subprocess.Popen([ffmpeg, "-nostdin", "-v", "error", "-i", src, "-an", "-r", "30", "-f", "rawvideo", "-pix_fmt", "yuv410p", "-"],
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        first = p.stdout.read(n)
        if len(first) < n: return False
        y, u, v = first[:ny], first[ny:ny + nc], first[ny + nc:]
        if y != y[:1] * ny or u != u[:1] * nc or v != v[:1] * nc or y[0] <= 64:
            return False
        frames = [[(0, w * h)]]                            # the first frame: transparent as a whole (WinDrv.dll took its key from it)
        while True:
            f = p.stdout.read(n)
            if len(f) < n: break
            frames.append(frame_runs(f[:ny], f[ny:ny + nc], f[ny + nc:], w, h))
    finally:
        p.kill(); p.stdout.close(); p.wait()
    data = bytearray(KEY_MAGIC + struct.pack("<III", w, h, len(frames))); prev = None
    for fr in frames:
        if fr == prev: data += struct.pack("<I", SAME); continue
        data += struct.pack("<I", len(fr))
        for s, c in fr: data += struct.pack("<II", s, c)
        prev = fr
    with open(out + ".part", "wb") as o: o.write(data)
    os.replace(out + ".part", out)
    return True


if __name__ == "__main__":
    if len(sys.argv) != 3: sys.exit(__doc__)
    ff, fp = shutil.which("ffmpeg"), shutil.which("ffprobe")
    if not ff or not fp: sys.exit("ffmpeg and ffprobe are needed")
    sys.exit(0 if make_key(ff, fp, sys.argv[1], sys.argv[2]) else 3)
