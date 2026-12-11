# T002 — SpinRally bat. Headless:
#   Blender --background --factory-startup --python tools/blender/bat.py
# Needs textures from tools/textures/make_kit_textures.py.
# Output: assets/blender/bat.blend, godot/assets/models/bat.glb
# Built in "game space" (x right, y = up the blade, z = out of the red face), then rotated
# +90 deg about X so that after glTF's Y-up conversion: red face -> +Z, handle -> -Y.
#
# Shape (v5, after review): one smooth half-width profile w(y) drives the blade, the rubber
# and the handle flare, so the outline is C1-smooth everywhere and the wood "wings" are the
# handle's own symmetric flare. Outlines are resampled by arc length + curvature, the rubber's
# bottom corners are filleted, and normals are face-area weighted (flat faces, soft bevels).
import bpy, bmesh, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_common import *

clean_scene()

# ---------------------------------------------------------------- materials
M_RED = material('BatRubberRed', img='bat_rubber_red.jpg', rough_img='bat_rubber_rough.png',
                 normal='bat_rubber_normal.png', nstrength=0.30)
M_BLACK = material('BatRubberBlack', img='bat_rubber_black.jpg', rough_img='bat_rubber_rough.png',
                   normal='bat_rubber_normal.png', nstrength=0.30)
M_SPONGE_R = material('BatSpongeRed', color=srgb('#f08a2c'), rough=0.85)
M_SPONGE_B = material('BatSpongeBlack', color=srgb('#f2cf4a'), rough=0.85)
M_PLIES = material('BatPlies', img='bat_plies.jpg', rough=0.6)
M_HANDLE = material('BatHandle', img='bat_handle_wood.jpg', rough=0.38, coat=0.6, coat_rough=0.08)
M_STRIPE = material('BatStripe', color=srgb('#22d3ff'), rough=0.3, coat=0.5)

# ---------------------------------------------------------------- the profile
W, H = 0.0750, 0.0790          # half width / half height of the head: 150 x 158 mm
E = 2.3                         # superellipse exponent (full shoulders)
NECK = -0.0655                  # rubber stops here
THROAT = 0.0125                 # half width the flare converges to (inside the grip)
FLARE_Y0 = NECK - 0.016
FLARE_A = (0.031 - THROAT) / (0.016 ** 1.6)     # profile half width ~31 mm at the rubber cut


def smin(a, b, k):
    m = min(a, b)
    return m - k * math.log(math.exp(-(a - m) / k) + math.exp(-(b - m) / k))


def smax(a, b, k):
    return -smin(-a, -b, k)


def head(y):
    s = min(1.0, abs(y) / H)
    x = W * max(0.0, 1 - s ** E) ** (1 / E)
    if y < 0:
        x *= 1 - 0.20 * s ** 2
    return x


def profile(y):
    """Half width of the blade outline at height y (C1-smooth)."""
    lim = THROAT + FLARE_A * max(0.0, y - FLARE_Y0) ** 1.6
    return smin(head(y), lim, 0.0025)


def dense_side(y0, y1, inset, n=6000):
    """Right-hand side from y0 up to the top centre, dense, finer near the top."""
    pts = []
    for i in range(n + 1):
        s = i / n
        y = y0 + (y1 - y0) * (1 - (1 - s) ** 3)
        pts.append((max(0.0, profile(y) - inset), y))
    pts[-1] = (0.0, y1)
    return pts


def plen(pts):
    return [0.0] + [math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1)]


def point_at(pts, d):
    acc = 0.0
    for i in range(len(pts) - 1):
        L = math.dist(pts[i], pts[i + 1])
        if acc + L >= d:
            t = (d - acc) / L if L else 0
            return i, (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t)
        acc += L
    return len(pts) - 2, pts[-1]


def resample(pts, m, curv=0.010):
    """Open polyline -> m+1 points spaced by arc length plus curvature (more points on bends)."""
    w = [0.0]
    for i in range(1, len(pts)):
        L = math.dist(pts[i - 1], pts[i])
        turn = 0.0
        if 0 < i < len(pts) - 1:
            a = math.atan2(pts[i][1] - pts[i - 1][1], pts[i][0] - pts[i - 1][0])
            b = math.atan2(pts[i + 1][1] - pts[i][1], pts[i + 1][0] - pts[i][0])
            turn = abs((b - a + math.pi) % (2 * math.pi) - math.pi)
        w.append(w[-1] + L + curv * turn)
    out = [pts[0]]
    j = 0
    for k in range(1, m):
        target = w[-1] * k / m
        while w[j + 1] < target:
            j += 1
        t = (target - w[j]) / (w[j + 1] - w[j])
        out.append((pts[j][0] + (pts[j + 1][0] - pts[j][0]) * t, pts[j][1] + (pts[j + 1][1] - pts[j][1]) * t))
    out.append(pts[-1])
    return out


def bezier(a, c, b, n):
    return [((1 - t) ** 2 * a[0] + 2 * (1 - t) * t * c[0] + t * t * b[0],
             (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * c[1] + t * t * b[1]) for t in (i / n for i in range(n + 1))]


def mirror_close(half):
    """half: right side from bottom centre (x=0) to top centre (x=0). Returns closed CCW loop."""
    right = half[:-1]
    left = [(-x, y) for x, y in reversed(half[1:-1])]
    return right + [half[-1]] + left


HALF_M = 92


def blade_outline():
    yb = NECK - 0.004                                   # blade ends inside the handle
    side = dense_side(yb, H, 0.0)
    half = [(0.0, yb)] + side
    return mirror_close(resample(half, HALF_M))


def rubber_outline(inset=0.0003, fillet=0.0035, arch=0.0025):
    side = dense_side(NECK, H, inset)
    xc = side[0][0]
    bottom = [(xc * i / 60, NECK + arch * (1 - (i / 60) ** 2)) for i in range(61)]   # centre -> corner
    # fillet the corner between the bottom arch and the side
    bl = sum(plen(bottom))
    ia, pa = point_at(bottom, bl - fillet)
    ib, pb = point_at(side, fillet)
    half = bottom[:ia + 1] + [pa] + bezier(pa, (xc, NECK), pb, 24)[1:-1] + [pb] + side[ib + 1:]
    return mirror_close(resample(half, HALF_M, curv=0.012))


# ---------------------------------------------------------------- slabs
def slab(name, pts, z0, z1, top_mat, side_mat, bottom=True, top=True, side_repeat=6.0, uv_flip=False):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in pts]
    tv = [bm.verts.new((x, y, z1)) for x, y in pts]
    caps = []
    if top:
        caps.append(bm.faces.new(tv))
    if bottom:
        caps.append(bm.faces.new(list(reversed(bot))))
    n = len(pts)
    sides = []
    for i in range(n):
        j = (i + 1) % n
        f = bm.faces.new((bot[i], bot[j], tv[j], tv[i]))
        f.material_index = 1
        sides.append((f, i))
    bm.normal_update()
    uv = bm.loops.layers.uv.new('UVMap')
    for f in caps:
        f.material_index = 0
        for l in f.loops:
            x, y, _ = l.vert.co
            u = (x + W) / (2 * W)
            l[uv].uv = (1 - u if uv_flip else u, (y + H) / (2 * H))
    acc = [0.0]
    for i in range(n):
        acc.append(acc[-1] + math.dist(pts[i], pts[(i + 1) % n]))
    for f, i in sides:
        for l in f.loops:
            idx = bot.index(l.vert) if l.vert in bot else tv.index(l.vert)
            if idx == 0 and i == n - 1:
                idx = n
            l[uv].uv = (acc[idx] / acc[-1] * side_repeat, 0.0 if abs(l.vert.co.z - z0) < 1e-7 else 1.0)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(top_mat)
    me.materials.append(side_mat)
    return ob


def add_bevel(ob, width, segments, angle=50):
    bv = ob.modifiers.new('Bevel', 'BEVEL')
    bv.width = width
    bv.segments = segments
    bv.limit_method = 'ANGLE'
    bv.angle_limit = math.radians(angle)
    bv.harden_normals = False
    return bv


T_BLADE = 0.0060
T_SPONGE = 0.0018
T_SHEET = 0.0005
zb = T_BLADE / 2
blade = slab('Blade', blade_outline(), -zb, zb, M_PLIES, M_PLIES, side_repeat=5.0)
add_bevel(blade, 0.00035, 1)                     # small round on the ply edge
rub = rubber_outline()
parts = [blade]
for sgn, sheet_mat, sponge_mat in ((1, M_RED, M_SPONGE_R), (-1, M_BLACK, M_SPONGE_B)):
    lo, hi = sorted((sgn * zb, sgn * (zb + T_SPONGE)))
    sp = slab('Sponge', rub, lo, hi, sponge_mat, sponge_mat, top=False, bottom=False, side_repeat=1)
    lo, hi = sorted((sgn * (zb + T_SPONGE), sgn * (zb + T_SPONGE + T_SHEET)))
    sh = slab('Sheet', rub, lo, hi, sheet_mat, sheet_mat, top=(sgn > 0), bottom=(sgn < 0),
              side_repeat=1, uv_flip=(sgn < 0))
    add_bevel(sh, 0.00045, 2)
    parts += [sp, sh]

# ---------------------------------------------------------------- handle
Y_TOP = NECK + 0.002                    # starts hidden under the rubber
BUTT_R = 0.0055
STRIPE = (-0.1140, -0.1220)
U_SCALE = 0.093                         # metres per texture width: 28 mm face = 0.30 u


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def grip_half(y):          # FL flare: 28 mm at the waist, 34 mm at the butt
    return 0.0140 + 0.0030 * smoothstep(-0.095, -0.168, y)


def handle_half(y):
    return smax(profile(y) + 0.0004, grip_half(y), 0.0012)


def handle_thick(y):
    return 0.0064 + (0.0236 - 0.0064) * smoothstep(NECK, NECK - 0.026, y)


def ring(y, w, t, n=6):
    r = max(0.0006, min(0.0065, t / 2 - 0.0002, w / 2 - 0.0002))
    pts = []
    for q, (cx, cz) in enumerate(((w / 2 - r, t / 2 - r), (-(w / 2 - r), t / 2 - r),
                                  (-(w / 2 - r), -(t / 2 - r)), (w / 2 - r, -(t / 2 - r)))):
        for k in range(n):
            a = math.radians(q * 90 + k * 90 / (n - 1))
            pts.append((cx + r * math.cos(a), y, cz + r * math.sin(a)))
    return pts, t - 2 * r


ys = [Y_TOP, NECK] + [NECK - d for d in (0.002, 0.0045, 0.0075, 0.011, 0.015, 0.020, 0.026, 0.034)] + \
     [-0.103, STRIPE[0], STRIPE[1], -0.134, -0.148, -0.160, -0.1765 + BUTT_R]
specs = [(y, 2 * handle_half(y), handle_thick(y)) for y in ys]
yl, wl, tl = specs[-1]
for k in (1, 2, 3):                                  # rounded butt: quarter-circle roll-off
    a = math.radians(30 * k)
    sh = BUTT_R * (1 - math.cos(a))
    specs.append((yl - BUTT_R * math.sin(a), wl - 2 * sh, tl - 2 * sh))
stripe_seg = ys.index(STRIPE[0])

me = bpy.data.meshes.new('Handle')
bm = bmesh.new()
uv = bm.loops.layers.uv.new('UVMap')
rings, us = [], []
for y, w, t in specs:
    pts, lx = ring(y, w, t)
    vs = [bm.verts.new(p) for p in pts]
    # u by arc length, u = 0 at the middle of the +x narrow side: stripes stay centred and straight
    s = [0.0]
    for i in range(1, len(pts)):
        s.append(s[-1] + math.dist(pts[i - 1], pts[i]))
    P = s[-1] + math.dist(pts[-1], pts[0])
    rings.append(vs)
    us.append([(si + lx / 2) / P for si in s])
m = len(rings[0])
for ri in range(len(rings) - 1):
    a, b = rings[ri], rings[ri + 1]
    for i in range(m):
        j = (i + 1) % m
        f = bm.faces.new((a[i], a[j], b[j], b[i]))
        f.material_index = 1 if ri == stripe_seg else 0
        # planar projection per face (broad faces along x, narrow sides along z): the laminate
        # stripes stay physically straight and parallel even through the flare
        cx_ = sum(v.co.x for v in f.verts) / 4
        cz_ = sum(v.co.z for v in f.verts) / 4
        wx = max(1e-6, max(abs(v.co.x) for v in a))
        tz = max(1e-6, max(abs(v.co.z) for v in a))
        broad = abs(cz_) / tz > abs(cx_) / wx * 0.9
        for l in f.loops:
            x, yv, z = l.vert.co
            if broad:
                u = 0.25 - x / U_SCALE if cz_ > 0 else 0.75 + x / U_SCALE
            else:
                u = z / U_SCALE if cx_ > 0 else 0.5 - z / U_SCALE
            l[uv].uv = (u, (Y_TOP - yv) / 0.2)
# tidy butt: a centre-fan cap in the stripe colour
c = bm.verts.new((0, specs[-1][0] - 0.0004, 0))
for i in range(m):
    j = (i + 1) % m
    f = bm.faces.new((rings[-1][j], rings[-1][i], c))
    f.material_index = 1
    for l in f.loops:
        l[uv].uv = (0.5, 0.5)
bm.normal_update()
bm.to_mesh(me)
bm.free()
handle = bpy.data.objects.new('Handle', me)
bpy.context.scene.collection.objects.link(handle)
me.materials.append(M_HANDLE)
me.materials.append(M_STRIPE)
parts.append(handle)

bat = bake_objects('Bat', parts, rotate_x=math.pi / 2)
bpy.context.view_layer.objects.active = bat
bat.select_set(True)
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(60), keep_sharp_edges=True)
# face-area weighted normals: big flat faces (rubber, blade caps) stay flat, bevels stay soft
wn = bat.modifiers.new('WeightedNormal', 'WEIGHTED_NORMAL')
wn.mode = 'FACE_AREA'
wn.keep_sharp = True
wn.weight = 100
print('BAT tris', tri_count(bat), 'dims', [round(d, 4) for d in bat.dimensions],
      'mats', [m.name for m in bat.data.materials])

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(BLEND, 'bat.blend'))
print('GLB', export_glb([bat], 'bat.glb'))
