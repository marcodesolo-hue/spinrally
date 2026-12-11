# T002 — SpinRally table + net. Headless:
#   Blender --background --factory-startup --python tools/blender/table.py
# Output: assets/blender/table.blend, godot/assets/models/table.glb, godot/assets/models/net.glb
# Blender space: X = table width (1.525), Y = table length (2.74; glTF Z), Z = up (glTF Y).
# Table top surface exactly at Z = 0.76, centred on the origin. Original design: two separate
# tapered pedestals with a venue-colour waist band and a plinth foot, gap under the net.
import bpy, bmesh, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_common import *

clean_scene()

TOP = 0.76
HW, HL = 1.525 / 2, 2.74 / 2       # half width / half length
T_TOP = 0.025
LINE = 0.02                          # side and end lines (ITTF 2 cm)
CLINE = 0.006                        # centre line (ITTF 3 mm, widened for readability)

M_TOP = material('TableTop', color=srgb('#331a73'), rough=0.42, coat=0.15, coat_rough=0.2)
M_LINES = material('TableLines', color=srgb('#f4f6fb'), rough=0.3)
M_EDGE = material('TableEdge', color=srgb('#eef0f6'), rough=0.35)
M_BASE = material('TableBase', color=srgb('#262a35'), rough=0.45, coat=0.2)
M_APRON = material('TableApron', color=srgb('#6a3cff'), rough=0.35, coat=0.3)


def new_obj(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def bevel(ob, width, segments, mat_index=-1, angle=40):
    b = ob.modifiers.new('Bevel', 'BEVEL')
    b.width = width
    b.segments = segments
    b.limit_method = 'ANGLE'
    b.angle_limit = math.radians(angle)
    b.material = mat_index
    b.harden_normals = False
    return b


# ---------------------------------------------------------------- top slab with painted lines
# The top face is split into cells at the line boundaries; line cells use TableLines, so the
# top stays a single plane at exactly Z = 0.76 and venues can recolour TableTop alone.
xs = [-HW, -HW + LINE, -CLINE / 2, CLINE / 2, HW - LINE, HW]
ys = [-HL, -HL + LINE, HL - LINE, HL]
bm = bmesh.new()
uv = bm.loops.layers.uv.new('UVMap')
grid = [[bm.verts.new((x, y, TOP)) for x in xs] for y in ys]
for j in range(len(ys) - 1):
    for i in range(len(xs) - 1):
        f = bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
        is_line = i in (0, 2, 4) or j in (0, 2)
        f.material_index = 1 if is_line else 0
        for l in f.loops:
            l[uv].uv = ((l.vert.co.x + HW) / (2 * HW), (l.vert.co.y + HL) / (2 * HL))
# perimeter ring of the top, then the slab sides and underside
ring_top = [grid[0][i] for i in range(len(xs))] + [grid[j][-1] for j in range(1, len(ys))] + \
           [grid[-1][i] for i in range(len(xs) - 2, -1, -1)] + [grid[j][0] for j in range(len(ys) - 2, 0, -1)]
ring_bot = [bm.verts.new((v.co.x, v.co.y, TOP - T_TOP)) for v in ring_top]
n = len(ring_top)
for i in range(n):
    k = (i + 1) % n
    f = bm.faces.new((ring_top[k], ring_top[i], ring_bot[i], ring_bot[k]))
    f.material_index = 2
    for l in f.loops:
        l[uv].uv = (0.5, 0.5)
fb = bm.faces.new(list(reversed(ring_bot)))
fb.material_index = 3
bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
for l in fb.loops:
    l[uv].uv = (0.5, 0.5)
top = new_obj('TableTop', bm, [M_TOP, M_LINES, M_EDGE, M_BASE])
bevel(top, 0.004, 2, mat_index=2, angle=60)

# ---------------------------------------------------------------- apron (venue colour skirt)
AP_IN = 0.05
AP_H = 0.085
AP_T = 0.018


def box(bm, x0, x1, y0, y1, z0, z1, mat, uv_scale=1.0):
    vs = [bm.verts.new(c) for c in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                                    (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    uvl = bm.loops.layers.uv.active
    out = []
    for fi in faces:
        f = bm.faces.new([vs[i] for i in fi])
        f.material_index = mat
        for l in f.loops:
            c = l.vert.co
            # planar UV on the dominant axis, in metres (for decals / venue name later)
            nrm = f.normal
            if abs(nrm.y) > 0.5:
                l[uvl].uv = (c.x * uv_scale, c.z * uv_scale)
            elif abs(nrm.x) > 0.5:
                l[uvl].uv = (c.y * uv_scale, c.z * uv_scale)
            else:
                l[uvl].uv = (c.x * uv_scale, c.y * uv_scale)
        out.append(f)
    return out


bm = bmesh.new()
bm.loops.layers.uv.new('UVMap')
x0, x1 = -HW + AP_IN, HW - AP_IN
y0, y1 = -HL + AP_IN, HL - AP_IN
zt, zb = TOP - T_TOP, TOP - T_TOP - AP_H
box(bm, x0, x1, y0, y0 + AP_T, zb, zt, 0)          # player end
box(bm, x0, x1, y1 - AP_T, y1, zb, zt, 0)          # far end
box(bm, x0, x0 + AP_T, y0 + AP_T, y1 - AP_T, zb, zt, 0)
box(bm, x1 - AP_T, x1, y0 + AP_T, y1 - AP_T, zb, zt, 0)
bm.normal_update()
apron = new_obj('Apron', bm, [M_APRON])
bevel(apron, 0.004, 2)

# ---------------------------------------------------------------- pedestals
FOOT_Z = 0.045
BAND = (0.36, 0.47)


def pedestal(sign):
    """Tapered block: wide under the top, narrower at the floor, venue band at the waist."""
    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new('UVMap')

    def rect(z, hx, ya, yb):
        ya, yb = sign * ya, sign * yb
        lo, hi = min(ya, yb), max(ya, yb)
        return [bm.verts.new(c) for c in ((-hx, lo, z), (hx, lo, z), (hx, hi, z), (-hx, hi, z))]

    def at(z):
        t = (z - FOOT_Z) / (TOP - T_TOP - FOOT_Z)      # 0 floor .. 1 top
        s = t ** 1.6                                    # flared: most of the taper near the top
        return (0.33 + 0.19 * s, 0.30 - 0.06 * s, 0.96 + 0.18 * s)

    zs = [FOOT_Z, BAND[0], BAND[1], TOP - T_TOP]
    rings = [rect(z, *at(z)) for z in zs]
    for r in range(len(rings) - 1):
        a, b = rings[r], rings[r + 1]
        for i in range(4):
            k = (i + 1) % 4
            f = bm.faces.new((a[i], a[k], b[k], b[i]))
            f.material_index = 1 if r == 1 else 0
            for l in f.loops:
                c = l.vert.co
                l[uvl].uv = ((c.x + c.y) * 0.5, c.z * 0.5)
    fb = bm.faces.new(list(reversed(rings[0])))
    ft = bm.faces.new(rings[-1])
    for f in (fb, ft):
        f.material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    body = new_obj('Pedestal', bm, [M_BASE, M_APRON])
    bevel(body, 0.022, 3, angle=30)
    # plinth foot
    bm = bmesh.new()
    bm.loops.layers.uv.new('UVMap')
    ya, yb = sorted((sign * 0.25, sign * 1.02))
    box(bm, -0.39, 0.39, ya, yb, 0.0, FOOT_Z, 0)
    bm.normal_update()
    foot = new_obj('Foot', bm, [M_BASE])
    bevel(foot, 0.012, 2)
    return [body, foot]


parts = [top, apron] + pedestal(1) + pedestal(-1)
table = bake_objects('Table', parts)
bpy.context.view_layer.objects.active = table
table.select_set(True)
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35), keep_sharp_edges=True)
zmax = max((table.matrix_world @ v.co).z for v in table.data.vertices)
print('TABLE tris', tri_count(table), 'dims', [round(d, 4) for d in table.dimensions], 'zmax', round(zmax, 5),
      'mats', [m.name for m in table.data.materials])

# ---------------------------------------------------------------- net assembly
NET_H = 0.1525
NET_X = HW + 0.1525                 # net overhang 15.25 cm beyond each side line
TAPE = 0.015
M_NET = material('NetMesh', img='net_mesh.png', alpha_img=True, rough=0.7)
M_NET.use_backface_culling = False
M_TAPE = material('NetTape', color=srgb('#f6f7fb'), rough=0.5)
M_POST = material('NetPost', color=srgb('#2b2f3a'), metal=0.6, rough=0.35)
M_NET.use_backface_culling = False

bm = bmesh.new()
uvl = bm.loops.layers.uv.new('UVMap')
CELL_TILE = 0.06                      # one texture tile = 4 cells of 1.5 cm
quad = [bm.verts.new(c) for c in ((-NET_X, 0, TOP + 0.001), (NET_X, 0, TOP + 0.001),
                                  (NET_X, 0, TOP + NET_H - TAPE), (-NET_X, 0, TOP + NET_H - TAPE))]
f = bm.faces.new(quad)
f.material_index = 0
for l in f.loops:
    l[uvl].uv = (l.vert.co.x / CELL_TILE, (l.vert.co.z - TOP) / CELL_TILE)
mesh_ob = new_obj('NetMesh', bm, [M_NET])

bm = bmesh.new()
bm.loops.layers.uv.new('UVMap')
box(bm, -NET_X, NET_X, -0.003, 0.003, TOP + NET_H - TAPE, TOP + NET_H, 0)
bm.normal_update()
tape = new_obj('NetTape', bm, [M_TAPE])
bevel(tape, 0.0015, 2)

net_parts = [mesh_ob, tape]
for s in (1, -1):
    bm = bmesh.new()
    bm.loops.layers.uv.new('UVMap')
    px = s * (NET_X + 0.010)
    box(bm, px - 0.010, px + 0.010, -0.010, 0.010, TOP - 0.03, TOP + NET_H + 0.004, 0)   # post
    ax0, ax1 = sorted((s * (HW - 0.06), s * (NET_X + 0.004)))
    box(bm, ax0, ax1, -0.016, 0.016, TOP, TOP + 0.016, 0)                              # arm over the edge
    cx0, cx1 = sorted((s * (HW - 0.002), s * (HW + 0.024)))
    box(bm, cx0, cx1, -0.018, 0.018, TOP - T_TOP - 0.022, TOP + 0.016, 0)               # clamp jaw
    bx0, bx1 = sorted((s * (HW - 0.06), s * (HW + 0.002)))
    box(bm, bx0, bx1, -0.016, 0.016, TOP - T_TOP - 0.022, TOP - T_TOP - 0.002, 0)       # lower jaw
    bm.normal_update()
    post = new_obj('NetPost', bm, [M_POST])
    bevel(post, 0.003, 2)
    net_parts.append(post)
net = bake_objects('Net', net_parts)
print('NET tris', tri_count(net), 'dims', [round(d, 4) for d in net.dimensions],
      'mats', [m.name for m in net.data.materials])

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(BLEND, 'table.blend'))
print('GLB', export_glb([table], 'table.glb'))
print('GLB', export_glb([net], 'net.glb'))
