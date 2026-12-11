# T006 — contact sheet / montage helper (headless Blender, numpy).
#   Blender --background --factory-startup --python tools/blender/venue_contact_sheet.py -- \
#       --out sheet.png --cols 3 --cell 720x450 img1.png img2.png ...
# Each image is scaled to the cell size and tiled left-to-right, top-to-bottom on a dark
# background with a 6 px gutter. No labels (file order is printed instead).
import bpy, sys, numpy as np

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
out, cols, cw, ch, files = 'sheet.png', 3, 480, 300, []
i = 0
while i < len(argv):
    a = argv[i]
    if a == '--out':
        out = argv[i + 1]; i += 2
    elif a == '--cols':
        cols = int(argv[i + 1]); i += 2
    elif a == '--cell':
        cw, ch = (int(v) for v in argv[i + 1].split('x')); i += 2
    else:
        files.append(a); i += 1

G = 6
rows = (len(files) + cols - 1) // cols
W, H = cols * cw + (cols + 1) * G, rows * ch + (rows + 1) * G
canvas = np.zeros((H, W, 4), dtype=np.float32)
canvas[..., :3] = 0.06
canvas[..., 3] = 1.0
for k, f in enumerate(files):
    img = bpy.data.images.load(f)
    img.scale(cw, ch)
    px = np.array(img.pixels[:], dtype=np.float32).reshape(ch, cw, 4)  # bottom-up rows
    r, c = divmod(k, cols)
    x0 = G + c * (cw + G)
    y0 = H - (G + r * (ch + G)) - ch                                  # bottom-up canvas
    canvas[y0:y0 + ch, x0:x0 + cw, :3] = px[..., :3]
    print('CELL', k, r, c, f)
    bpy.data.images.remove(img)
o = bpy.data.images.new('sheet', W, H, alpha=False)
o.pixels[:] = canvas.ravel()
o.filepath_raw = out
o.file_format = 'PNG'
o.save()
print('SHEET', out, W, H)
