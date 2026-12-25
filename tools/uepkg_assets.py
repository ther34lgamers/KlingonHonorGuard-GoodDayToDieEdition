#!/usr/bin/env python3
"""Export Texture (P8 -> PCX) and Sound (-> WAV) objects from Unreal Engine 1 packages (v60-69),
without running any game code. Validated against UCC's own export (see docs).

  uepkg_assets.py list    <pkg>
  uepkg_assets.py export  <pkg> <outdir> [--only Name,Name,...] [--kind Texture|Sound]
  uepkg_assets.py fonts   <pkg> <outdir>     # every Font as the PCX `#exec Font Import` needs (glyph cells outlined in 255)
Outputs <outdir>/<Group.>Name.pcx|wav (group omitted when the object has none); fonts: <outdir>/<FontName>.pcx.
"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uepkg

def read_props(p, r):
    """Skip the tagged-property block, returning {name: (type, objref|None)}."""
    props = {}
    while True:
        name = p.names[r.ci()]
        if name == "None": return props
        info = r.u8(); typ = info & 0x0F; code = (info >> 4) & 7; arr = info & 0x80
        if typ == 10: r.ci()                                   # struct name
        size = {0: 1, 1: 2, 2: 4, 3: 12, 4: 16}.get(code)
        if size is None: size = r.u8() if code == 5 else r.u16() if code == 6 else r.u32()
        if arr and typ != 3:                                   # array index
            b = r.u8()
            if b & 0x80:
                if b & 0x40: r.p += 3
                else: r.p += 1
        if typ == 3: size = 0
        val = None
        if typ == 5:
            val = uepkg.Reader(r.d, r.p).ci()
        props[name] = (typ, val); r.p += size

def lazy_bytes(r, version=69):
    if version >= 63: r.i32()  # skip position (file offset just past the array; absent before v63)
    n = r.ci()
    data = r.d[r.p:r.p + n]; r.p += n
    return data

def pcx(width, height, pixels, palette):
    """8-bit RLE PCX. palette = 256 (r,g,b)."""
    h = bytearray(128)
    h[0] = 10; h[1] = 5; h[2] = 1; h[3] = 8
    struct.pack_into("<HHHH", h, 4, 0, 0, width - 1, height - 1)
    struct.pack_into("<HH", h, 12, 72, 72)
    h[65] = 1; struct.pack_into("<H", h, 66, width + (width & 1)); struct.pack_into("<H", h, 68, 1)
    out = bytearray(h)
    for y in range(height):
        row = pixels[y * width:(y + 1) * width]; i = 0
        while i < len(row):
            v = row[i]; run = 1
            while i + run < len(row) and row[i + run] == v and run < 63: run += 1
            if run > 1 or v >= 0xC0: out += bytes([0xC0 | run, v])
            else: out.append(v)
            i += run
        if width & 1: out.append(0)
    out.append(12)
    for r_, g, b in palette: out += bytes([r_, g, b])
    return bytes(out)

def objects(path, kinds):
    p = uepkg.Package(path)
    for i, ex in enumerate(p.exports):
        k = p.class_name_of(ex["cls"])
        if k in kinds and ex["size"] > 0:
            outer = p.outer_path(ex)
            yield p, ex, k, (outer + "." if outer else "") + ex["name"]

def get_palette(p, ref):
    if ref <= 0: return None
    ex = p.exports[ref - 1]
    r = uepkg.Reader(p.data, ex["offset"]); read_props(p, r)
    n = r.ci(); cols = []
    for _ in range(n):
        c = r.d[r.p:r.p + 4]; r.p += 4; cols.append((c[0], c[1], c[2]))     # R,G,B,A
    return cols

def texture_image(p, ex):
    """(USize, VSize, P8 pixels of mip 0, 256-colour palette), or None if the texture is not 8-bit."""
    r = uepkg.Reader(p.data, ex["offset"]); props = read_props(p, r)
    pal = get_palette(p, props.get("Palette", (0, 0))[1] or 0)
    nm = r.ci()                                  # mip count
    mips = []
    for _ in range(nm):
        data = lazy_bytes(r, p.version); us, vs = r.i32(), r.i32(); r.u8(); r.u8()
        mips.append((data, us, vs))
    if not mips or pal is None: return None
    d, us, vs = mips[0]
    if len(d) != us * vs: return None            # not 8-bit
    return us, vs, d, pal + [(0, 0, 0)] * (256 - len(pal))

def export_texture(p, ex):
    img = texture_image(p, ex)
    return pcx(*img) if img else None

def font_pages(p, ex):
    """UFont: tagged properties, Pages (TArray of {Texture ref, TArray of (StartU, StartV, USize, VSize)}), CharactersPerPage."""
    r = uepkg.Reader(p.data, ex["offset"]); read_props(p, r)
    if p.version < 62:
        # early Unreal 1 (v61, Klingon Honor Guard): UFont is a UTexture with one page, itself; after the texture's mips
        # comes TArray<FFontCharacter> (StartU, StartV, USize, VSize)
        for _ in range(r.ci()):
            lazy_bytes(r, p.version); r.i32(); r.i32(); r.u8(); r.u8()
        chars = [(r.i32(), r.i32(), r.i32(), r.i32()) for _ in range(r.ci())]
        if r.p != ex["offset"] + ex["size"]: raise ValueError(f"font {ex['name']}: {ex['offset'] + ex['size'] - r.p} bytes left")
        return [(p.exports.index(ex) + 1, chars)]
    pages = []
    for _ in range(r.ci()):
        tex = r.ci()
        pages.append((tex, [(r.i32(), r.i32(), r.i32(), r.i32()) for _ in range(r.ci())]))
    return pages

# UFontFactory's FontRemap (469e Editor.so, global "FontRemap"): character i of an imported font is cell FONT_REMAP[i],
# i.e. Latin-1 -> CP437; 128..159 and a few others map below 32 (always empty). Identity below 128.
FONT_REMAP = list(range(128)) + [0] * 32 + [
    26, 173, 184, 156, 207, 190, 124, 245, 28, 184, 166, 174, 170, 196, 169, 238,
    248, 241, 253, 252, 239, 230, 244, 250, 247, 251, 248, 175, 172, 171, 243, 168,
    183, 181, 182, 199, 142, 143, 146, 128, 212, 144, 210, 211, 222, 214, 215, 216,
    209, 165, 227, 224, 226, 229, 153, 158, 157, 235, 233, 234, 154, 237, 231, 225,
    133, 160, 131, 196, 132, 134, 145, 135, 138, 130, 136, 137, 141, 161, 140, 139,
    208, 164, 149, 162, 147, 228, 148, 246, 155, 151, 163, 150, 129, 236, 232, 152]

def font_import_pcx(p, ex, width=256):
    """Rebuild the source image that `#exec Font Import` turns back into this font.

    Exporting a font's page texture is not enough: the importer (UFontFactory::FactoryCreateBinary) finds glyphs by
    cells outlined in palette index 255, which the stored page no longer has, so re-importing it gives a font whose
    256 characters are all 0x0 (DrawText draws nothing). The importer assigns cells to characters 32, 33, ... in
    reading order: a row of cells starts at the first 255 pixel of a scan line (x = 0 here); a cell's top border runs
    along that line, its left border down column X, its interior is the run of non-255 pixels from (X+1, Y+1) to the
    next 255 (width) and down to the next 255 (height); the right border is the next cell's left border; a row ends
    where the top border stops; the next row is searched from the bottom line of the tallest cell. Afterwards the
    importer sets the 255 pixels to 0 and takes character i from cell FONT_REMAP[i] (source bitmaps are in DOS code
    page 437 order), so the cells are written in that order.
    Single-page fonts with one glyph height (Engine's Small/Med/Large/BigFont in NAB and 469e) are supported."""
    pages = font_pages(p, ex)
    if len(pages) != 1 or pages[0][0] <= 0: return None
    tex, want = pages[0]
    img = texture_image(p, p.exports[tex - 1])
    if img is None: return None
    pw, ph, px, pal = img
    if any((c[2] or c[3]) for c in want[:32]): return None
    chars = [(0, 0, 0, 0)] * 256                      # by cell (CP437 code): the glyph of a character that maps to it
    for i in sorted(range(len(want)), key=lambda i: not (want[i][2] or want[i][3])):
        j = FONT_REMAP[i]
        if j >= 32 and not (chars[j][2] or chars[j][3]): chars[j] = want[i]
    used = [i for i, c in enumerate(chars) if c[2] or c[3]]
    if not used: return None
    last = used[-1]
    h = max(chars[i][3] for i in used)
    if any(chars[i][3] not in (0, h) for i in used): return None
    # glyph pixels must not be 255 (it would end a cell early): nearest other opaque colour
    sub = min(range(1, 255), key=lambda k: sum((a - b) ** 2 for a, b in zip(pal[k], pal[255])))
    # layout: x = left border of the next cell; a row must leave one non-255 pixel after its last right border
    rows, row, x = [], [], 0
    for i in range(32, last + 1):
        w = chars[i][2]
        if x + 1 + w + 1 >= width:
            rows.append((row, x)); row, x = [], 0
        row.append((i, x)); x += 1 + w
    rows.append((row, x))
    need = len(rows) * (h + 1) + 1
    height = 1
    while height < need: height *= 2
    out = bytearray(width * height)
    for r, (cells, xend) in enumerate(rows):
        y = r * (h + 1)
        for yy in (y, y + h + 1):                     # top border (also the previous row's bottom) and bottom border
            for xx in range(xend + 1): out[yy * width + xx] = 255
        for i, cx in cells:
            u, v, w, _ = chars[i]
            for yy in range(y + 1, y + h + 1):
                out[yy * width + cx] = 255; out[yy * width + cx + 1 + w] = 255
            for dy in range(h if w else 0):
                for dx in range(w):
                    c = px[(v + dy) * pw + u + dx] if u + dx < pw and v + dy < ph else 0
                    out[(y + 1 + dy) * width + cx + 1 + dx] = sub if c == 255 else c
    return pcx(width, height, bytes(out), pal)

def export_sound(p, ex):
    r = uepkg.Reader(p.data, ex["offset"]); read_props(p, r)
    r.ci()                                        # FileType name
    return lazy_bytes(r, p.version)

def main(a):
    if len(a) >= 3 and a[1] == "list":
        for p, ex, k, n in objects(a[2], {"Texture", "Sound", "Music", "LodMesh", "Mesh"}): print(f"{k:8} {n}  ({ex['size']} bytes)")
    elif len(a) >= 4 and a[1] == "export":
        only = None; kinds = {"Texture", "Sound"}
        if "--only" in a: only = {x.lower() for x in a[a.index("--only") + 1].split(",")}
        if "--kind" in a: kinds = {a[a.index("--kind") + 1]}
        os.makedirs(a[3], exist_ok=True); n = bad = 0
        for p, ex, k, name in objects(a[2], kinds):
            short = ex["name"]
            if only and short.lower() not in only and name.lower() not in only: continue
            try:
                data = export_texture(p, ex) if k == "Texture" else export_sound(p, ex)
            except Exception as e:
                data = None
            if data is None: bad += 1; print("skip", k, name); continue
            open(os.path.join(a[3], name + (".pcx" if k == "Texture" else ".wav")), "wb").write(data); n += 1
        print(f"exported {n}, skipped {bad}")
    elif len(a) >= 4 and a[1] == "fonts":
        os.makedirs(a[3], exist_ok=True); n = 0
        for p, ex, k, name in objects(a[2], {"Font"}):
            data = font_import_pcx(p, ex)
            if data is None: print("skip font", name); continue
            open(os.path.join(a[3], ex["name"] + ".pcx"), "wb").write(data); n += 1
        print(f"fonts rebuilt for import: {n}")
    else:
        print(__doc__); return 2
if __name__ == "__main__":
    sys.exit(main(sys.argv))
