# Procedural textures for the T002 art kit (bat, net, ball, table).
# Runs inside headless Blender because it needs numpy (bundled with Blender):
#   /Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
#       --python tools/textures/make_kit_textures.py
# Output: godot/assets/textures/*.png|*.jpg  (all original, generated here; no downloads)
import bpy, numpy as np, os, math

ROOT = os.path.expanduser('~/Projects/SpinRally')
OUT = os.path.join(ROOT, 'godot/assets/textures')
os.makedirs(OUT, exist_ok=True)


def vnoise(h, w, n, seed, tile=True):
    """Tileable smooth value noise in 0..1 with an n x n lattice."""
    r = np.random.default_rng(seed)
    g = r.random((n, n))
    y = np.linspace(0, n, h, endpoint=False)[:, None] * np.ones((1, w))
    x = np.linspace(0, n, w, endpoint=False)[None, :] * np.ones((h, 1))
    x0 = np.floor(x).astype(int); y0 = np.floor(y).astype(int)
    fx = x - x0; fy = y - y0
    fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
    x1 = (x0 + 1) % n; y1 = (y0 + 1) % n; x0 %= n; y0 %= n
    a = g[y0, x0] * (1 - fx) + g[y0, x1] * fx
    b = g[y1, x0] * (1 - fx) + g[y1, x1] * fx
    return a * (1 - fy) + b * fy


def fbm(h, w, base, octaves, seed):
    out = np.zeros((h, w)); amp = 1.0; tot = 0.0
    for o in range(octaves):
        out += vnoise(h, w, base * 2 ** o, seed + o) * amp
        tot += amp; amp *= 0.5
    return out / tot


def save(arr, name, quality=92):
    """arr: (h, w, 3|4) floats 0..1, row 0 = TOP of the image."""
    h, w, c = arr.shape
    if c == 3:
        arr = np.concatenate([arr, np.ones((h, w, 1))], axis=2)
    arr = np.clip(arr[::-1], 0, 1).astype(np.float32)  # Blender stores bottom row first
    img = bpy.data.images.new(name, w, h, alpha=True)
    img.pixels.foreach_set(arr.ravel())
    path = os.path.join(OUT, name)
    img.filepath_raw = path
    img.file_format = 'JPEG' if name.endswith('.jpg') else 'PNG'
    scn = bpy.context.scene
    scn.render.image_settings.quality = quality
    img.save()
    print('wrote', path, w, h)


def lerp(a, b, t):
    a = np.array(a, float); b = np.array(b, float)
    return a + (b - a) * t[..., None]


def rgb(hx):
    hx = hx.lstrip('#'); return [int(hx[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def normal_from_height(hgt, strength):
    dx = (np.roll(hgt, -1, 1) - np.roll(hgt, 1, 1)) * 0.5 * strength
    dy = (np.roll(hgt, -1, 0) - np.roll(hgt, 1, 0)) * 0.5 * strength
    # image rows go down, so +v (up) is -row; OpenGL-style normal map (glTF)
    n = np.stack([-dx, dy, np.ones_like(hgt)], axis=2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return n * 0.5 + 0.5


# ------------------------------------------------------------------ rubber
S = 1024
yy, xx = np.mgrid[0:S, 0:S] / S                   # 0..1, row 0 at top
# Inverted rubber: smooth top sheet with the pimple grid faintly showing through.
cells = 112                                       # ~1.35 mm spacing on a 151 mm blade
gy = yy * cells; gx = xx * cells
row = np.floor(gy)
gx2 = gx + 0.5 * (row % 2)                         # hex offset (even cell count keeps it tileable)
dxc = gx2 - np.floor(gx2) - 0.5; dyc = gy - row - 0.5
d = np.sqrt(dxc ** 2 + dyc ** 2)
bump = np.clip(1 - d / 0.42, 0, 1) ** 2
grain = fbm(S, S, 64, 3, 11)
height = bump * 0.55 + grain * 0.6
save(normal_from_height(height, 2.2), 'bat_rubber_normal.png')
rough = 0.42 + 0.06 * (fbm(S, S, 8, 4, 21) - 0.5) + 0.06 * bump
save(np.repeat(rough[..., None], 3, 2), 'bat_rubber_rough.png')


def emblem(u0, v0):
    """Our own mark (no text): a ring with a spin swoosh crossing it. Returns 0..1 mask.
    u0,v0 in UV (v up)."""
    u = xx; v = 1 - yy
    du = (u - u0); dv = (v - v0) * (158 / 151)     # blade UV is non-square: keep it round
    r = np.sqrt(du ** 2 + dv ** 2)
    ring = np.clip(1 - np.abs(r - 0.045) / 0.0045, 0, 1)
    # swoosh: a sine-curved band through the ring
    sw_c = 0.018 * np.sin((du / 0.07) * math.pi)
    sw = np.clip(1 - np.abs(dv - sw_c) / (0.0055 * (1 - np.clip(np.abs(du) / 0.085, 0, 1)) + 1e-4), 0, 1)
    sw *= (np.abs(du) < 0.052)                     # tails end just outside the ring
    bar = np.clip(1 - np.abs(dv + 0.075) / 0.0028, 0, 1) * (np.abs(du) < 0.06)   # thin underline
    m = np.clip(ring + sw + bar, 0, 1)
    return np.clip(m * 1.6, 0, 1)


mark = emblem(0.5, 0.2)
tone = fbm(S, S, 24, 4, 31)
red = lerp(rgb('#e3161f'), rgb('#d01019'), tone)        # saturated arcade red
red = red * (0.97 + 0.03 * bump[..., None])
red = lerp(red.reshape(-1, 3), [0.98, 0.93, 0.90], (mark * 0.85).ravel()).reshape(S, S, 3)
save(red, 'bat_rubber_red.jpg')
blk = lerp(rgb('#19191c'), rgb('#131315'), tone)
blk = lerp(blk.reshape(-1, 3), [0.55, 0.56, 0.60], (mark * 0.75).ravel()).reshape(S, S, 3)
save(blk, 'bat_rubber_black.jpg')

# ------------------------------------------------------------------ handle wood (u around, v along)
H, W = 1024, 512
y, x = np.mgrid[0:H, 0:W] / np.array([H, W], float)[:, None, None]


def wood(light, dark, lines, seed):
    warp = fbm(H, W, 6, 4, seed)
    t = (x + 0.018 * warp + 0.003 * np.sin(y * 9 + seed)) * lines   # straight, even grain
    g = (np.sin(t * 2 * math.pi) * 0.5 + 0.5) ** 2.5
    fine = fbm(H, W, 96, 2, seed + 3)
    pores = (fbm(H, W, 160, 1, seed + 7) > 0.78) * 0.25
    v = np.clip(g * 0.7 + fine * 0.3 + pores, 0, 1)
    return lerp(light, dark, v)


light = wood(rgb('#e6c79a'), rgb('#b98a55'), 26, 3)
mid = wood(rgb('#c48e57'), rgb('#8d5b31'), 30, 5)
dark = wood(rgb('#5a3520'), rgb('#331c10'), 34, 7)
hw = light.copy()
# laminated strips running along the handle; u = 0 / 0.5 are the narrow sides
for a, b, src in [(0.14, 0.18, dark), (0.18, 0.32, mid), (0.32, 0.36, dark),
                  (0.64, 0.68, dark), (0.68, 0.82, mid), (0.82, 0.86, dark)]:
    hw[:, int(a * W):int(b * W)] = src[:, int(a * W):int(b * W)]
hw *= (0.95 + 0.08 * fbm(H, W, 4, 3, 41))[..., None]
save(hw, 'bat_handle_wood.jpg')

# ------------------------------------------------------------------ blade plies (u along edge, v across thickness)
H, W = 128, 1024
y, x = np.mgrid[0:H, 0:W] / np.array([H, W], float)[:, None, None]
pl = np.zeros((H, W, 3))
layers = [(0.0, 0.12, '#e2c193'), (0.12, 0.17, '#6b4127'), (0.17, 0.30, '#d1a870'), (0.30, 0.70, '#ecd3a4'),
          (0.70, 0.83, '#d1a870'), (0.83, 0.88, '#6b4127'), (0.88, 1.0, '#e2c193')]
for a, b, c in layers:
    msk = (y >= a) & (y < b)
    pl[msk] = rgb(c)
pl *= (0.88 + 0.2 * fbm(H, W, 32, 3, 51))[..., None]
save(pl, 'bat_plies.jpg')

# ------------------------------------------------------------------ net mesh (RGBA, tileable, one tile = 4 x 4 cells)
N = 128
y, x = np.mgrid[0:N, 0:N] / N
cell = 4
fx = (x * cell) % 1; fy = (y * cell) % 1
th = 0.075
line = np.maximum(np.clip(1 - np.minimum(fx, 1 - fx) / th, 0, 1), np.clip(1 - np.minimum(fy, 1 - fy) / th, 0, 1))
# T015: light blue-grey threads, see-through. Thin, half-transparent threads plus a faint veil
# in the holes, so the net reads as a pale haze over the table instead of a dark grid.
net = np.zeros((N, N, 4))
net[..., :3] = rgb('#c6d2e6')
net[..., 3] = np.maximum(np.clip(line * 1.3, 0, 1) * 0.62, 0.07)
save(net, 'net_mesh.png')

# ------------------------------------------------------------------ ball (equirect UV: u around, v pole to pole)
H, W = 256, 512
y, x = np.mgrid[0:H, 0:W] / np.array([H, W], float)[:, None, None]
lat = (0.5 - y) * math.pi                   # +pi/2 top
ball = np.ones((H, W, 3)) * np.array(rgb('#fbfaf6'))
seam = np.clip(1 - np.abs(lat) / 0.03, 0, 1)       # equator seam, faint
ball *= (1 - 0.10 * seam)[..., None]
ball *= (0.985 + 0.015 * fbm(H, W, 16, 3, 61))[..., None]
save(ball, 'ball_seam.jpg')
print('TEXTURES DONE')
