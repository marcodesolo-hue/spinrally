# T002 — SpinRally table + net. Headless:
#   Blender --background --factory-startup --python tools/blender/table.py
# Output: assets/blender/table.blend, godot/assets/models/table.glb, godot/assets/models/net.glb
# Blender space: X = table width (1.525), Y = table length (2.74; glTF Z), Z = up (glTF Y).
# Table top surface exactly at Z = 0.76, centred on the origin. T015: a thick slab (white band,
# accent trim, dark edge) on four separate white legs with black feet, an accent frame with a
# name panel at each end, open underneath; net with a light see-through mesh and angled clamps.
import bpy, bmesh, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_common import *

clean_scene()

TOP = 0.76
HW, HL = 1.525 / 2, 2.74 / 2       # half width / half length
LINE = 0.02                          # side and end lines (ITTF 2 cm)
CLINE = 0.006                        # centre line (ITTF 3 mm, widened for readability)
# Slab edge, top to bottom: white band (the line wraps over the edge), thin accent trim,
# thick dark edge. Together they make the top read as one solid slab.
CHAMFER = 0.002
W_BAND = 0.008
TRIM = 0.009
SLAB = 0.043
T_TOP = W_BAND + TRIM + SLAB         # 0.060
UNDER = TOP - T_TOP                  # underside of the slab

M_TOP = material('TableTop', color=srgb('#331a73'), rough=0.42, coat=0.15, coat_rough=0.2)
M_LINES = material('TableLines', color=srgb('#f4f6fb'), rough=0.3)
M_EDGE = material('TableEdge', color=srgb('#eef0f6'), rough=0.35)
M_SLAB = material('TableSlab', color=srgb('#121a3a'), rough=0.5, coat=0.1)      # venues: darkened top colour
M_APRON = material('TableApron', color=srgb('#d8232a'), rough=0.35, coat=0.3)   # accent: trim, frame, leg brackets
M_LEG = material('TableLeg', color=srgb('#f1f2f5'), rough=0.4, coat=0.2)
M_BASE = material('TableBase', color=srgb('#14161c'), rough=0.55)               # feet, underside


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


def box(bm, x0, x1, y0, y1, z0, z1, mat, uv_scale=1.0):
    x0, x1 = sorted((x0, x1))
    y0, y1 = sorted((y0, y1))
    vs = [bm.verts.new(c) for c in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                                    (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    uvl = bm.loops.layers.uv.active
    out = []
    for fi in faces:
        f = bm.faces.new([vs[i] for i in fi])
        f.material_index = mat
        f.normal_update()
        for l in f.loops:
            c = l.vert.co
            # planar UV on the dominant axis, in metres
            nrm = f.normal
            if abs(nrm.y) > 0.5:
                l[uvl].uv = (c.x * uv_scale, c.z * uv_scale)
            elif abs(nrm.x) > 0.5:
                l[uvl].uv = (c.y * uv_scale, c.z * uv_scale)
            else:
                l[uvl].uv = (c.x * uv_scale, c.y * uv_scale)
        out.append(f)
    return out


def prism_xz(bm, profile, y0, y1, mat):
    """Convex profile [(x, z), ...] extruded along Y from y0 to y1 (side plates, wedges)."""
    uvl = bm.loops.layers.uv.active
    a = [bm.verts.new((x, y0, z)) for x, z in profile]
    b = [bm.verts.new((x, y1, z)) for x, z in profile]
    n = len(profile)
    faces = [bm.faces.new(a), bm.faces.new(list(reversed(b)))]
    for i in range(n):
        k = (i + 1) % n
        faces.append(bm.faces.new((a[k], a[i], b[i], b[k])))
    for f in faces:
        f.material_index = mat
        for l in f.loops:
            l[uvl].uv = (l.vert.co.x, l.vert.co.z)
    return faces


# ---------------------------------------------------------------- top slab with painted lines
# The top face is split into cells at the line boundaries; line cells use TableLines, so the
# top stays a single plane at exactly Z = 0.76 and venues can recolour TableTop alone.
xs = [-HW + CHAMFER, -HW + LINE, -CLINE / 2, CLINE / 2, HW - LINE, HW - CHAMFER]
ys = [-HL + CHAMFER, -HL + LINE, HL - LINE, HL - CHAMFER]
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
# perimeter ring of the top, then the edge bands going down and the underside
ring = [grid[0][i] for i in range(len(xs))] + [grid[j][-1] for j in range(1, len(ys))] + \
       [grid[-1][i] for i in range(len(xs) - 2, -1, -1)] + [grid[j][0] for j in range(len(ys) - 2, 0, -1)]


def ring_at(src, inset, z):
    """Copy of a perimeter ring with its outline at (HW - inset, HL - inset), height z."""
    out = []
    for v in src:
        x, y = v.co.x, v.co.y
        if abs(abs(x) - (HW - CHAMFER)) < 1e-6:
            x = math.copysign(HW - inset, x)
        if abs(abs(y) - (HL - CHAMFER)) < 1e-6:
            y = math.copysign(HL - inset, y)
        out.append(bm.verts.new((x, y, z)))
    return out


# (inset, z, material of the band above this ring): 2 = white edge, 4 = accent trim, 3 = dark slab
BANDS = [(0.0, TOP - CHAMFER, 2), (0.0, TOP - W_BAND, 2), (0.0, TOP - W_BAND - TRIM, 4),
         (0.0, UNDER + 0.003, 3), (0.003, UNDER, 3)]
prev = ring
n = len(ring)
for inset, z, mat in BANDS:
    cur = ring_at(ring, inset, z)
    for i in range(n):
        k = (i + 1) % n
        f = bm.faces.new((prev[k], prev[i], cur[i], cur[k]))
        f.material_index = mat
        for l in f.loops:
            l[uv].uv = (0.5, 0.5)
    prev = cur
fb = bm.faces.new(list(reversed(prev)))
fb.material_index = 3
for l in fb.loops:
    l[uv].uv = (0.5, 0.5)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
top = new_obj('TableTop', bm, [M_TOP, M_LINES, M_EDGE, M_SLAB, M_APRON])

# ---------------------------------------------------------------- open base
# Four separate white square legs on black feet, an accent bracket above each foot, and an
# accent frame between the legs, set back under the top: a name panel at each end (the venue
# name board goes on it, venue_builder.gd) and slim rails along the sides. Nothing else under
# the table, so the floor shows through. Keep the constants below in step with venue_builder.gd.
LEG = 0.075                          # leg section
LEG_X = HW - 0.125                   # leg centre
LEG_Y = HL - 0.16 - LEG / 2          # leg centre: front face 16 cm back from the end
FOOT_H = 0.04
PANEL_Z = (0.44, 0.655)              # name panel, bottom / top
PANEL_T = 0.028
PANEL_Y = LEG_Y + 0.012              # panel centre: face 1.15 cm behind the leg faces
RIM = 0.0175                         # raised rim around the name board
RAIL_Z = (0.565, 0.655)

parts = [top]
for sx in (1, -1):
    for sy in (1, -1):
        cx, cy = sx * LEG_X, sy * LEG_Y
        h = LEG / 2
        bm = bmesh.new()
        bm.loops.layers.uv.new('UVMap')
        box(bm, cx - h, cx + h, cy - h, cy + h, FOOT_H - 0.005, UNDER + 0.002, 0)
        leg = new_obj('Leg', bm, [M_LEG])
        bevel(leg, 0.006, 2)
        bm = bmesh.new()
        bm.loops.layers.uv.new('UVMap')
        f = h + 0.012
        box(bm, cx - f, cx + f, cy - f, cy + f, 0.0, FOOT_H, 0)
        foot = new_obj('Foot', bm, [M_BASE])
        bevel(foot, 0.008, 2)
        # bracket: a socket around the leg with an angled shoulder
        bm = bmesh.new()
        uvl = bm.loops.layers.uv.new('UVMap')
        k = h + 0.009
        rings = []
        for half, z in ((k, FOOT_H), (k, 0.115), (h + 0.001, 0.15)):
            rings.append([bm.verts.new((cx + a * half, cy + b * half, z)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        for r in range(2):
            for i in range(4):
                j = (i + 1) % 4
                bm.faces.new((rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i]))
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        for fc in bm.faces:
            for l in fc.loops:
                l[uvl].uv = (l.vert.co.x + l.vert.co.y, l.vert.co.z)
        brk = new_obj('LegBracket', bm, [M_APRON])
        bevel(brk, 0.004, 2, angle=30)
        parts += [leg, foot, brk]

bm = bmesh.new()
bm.loops.layers.uv.new('UVMap')
px = LEG_X - LEG / 2                 # panels and rails butt against the leg faces
for sy in (1, -1):
    yc = sy * PANEL_Y
    box(bm, -px, px, yc - PANEL_T / 2, yc + PANEL_T / 2, PANEL_Z[0], PANEL_Z[1], 0)
    # raised rim on the outward face, around the name board
    yo0, yo1 = yc + sy * PANEL_T / 2, yc + sy * (PANEL_T / 2 + 0.006)
    box(bm, -px, px, yo0, yo1, PANEL_Z[1] - RIM, PANEL_Z[1], 0)
    box(bm, -px, px, yo0, yo1, PANEL_Z[0], PANEL_Z[0] + RIM, 0)
    for sx in (1, -1):
        box(bm, sx * (px - 0.024), sx * px, yo0, yo1, PANEL_Z[0] + RIM, PANEL_Z[1] - RIM, 0)
ry = LEG_Y - LEG / 2
for sx in (1, -1):
    box(bm, sx * LEG_X - PANEL_T / 2, sx * LEG_X + PANEL_T / 2, -ry, ry, RAIL_Z[0], RAIL_Z[1], 0)
box(bm, -LEG_X + PANEL_T / 2, LEG_X - PANEL_T / 2, -PANEL_T / 2, PANEL_T / 2, RAIL_Z[0], RAIL_Z[1], 0)   # cross rail under the net
bm.normal_update()
frame = new_obj('Frame', bm, [M_APRON])
bevel(frame, 0.003, 2)
parts.append(frame)

table = bake_objects('Table', parts)
bpy.context.view_layer.objects.active = table
table.select_set(True)
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35), keep_sharp_edges=True)
zmax = max((table.matrix_world @ v.co).z for v in table.data.vertices)
print('TABLE tris', tri_count(table), 'dims', [round(d, 4) for d in table.dimensions], 'zmax', round(zmax, 5),
      'mats', [m.name for m in table.data.materials])
print('TABLE name board: centre y %.4f (face), z %.4f, size %.3f x %.3f' % (
    PANEL_Y + PANEL_T / 2, (PANEL_Z[0] + PANEL_Z[1]) / 2, 2 * (px - 0.024), PANEL_Z[1] - PANEL_Z[0] - 2 * RIM))

# ---------------------------------------------------------------- net assembly
# Light see-through mesh, a thick off-white tape with a darker hem, chunky dark posts, and an
# angled accent clamp bracket from each post down to the table edge (NetPost: venues recolour it).
NET_H = 0.1525
NET_X = HW + 0.1525                 # net overhang 15.25 cm beyond each side line
TAPE = 0.024
HEM = 0.006
M_NET = material('NetMesh', img='net_mesh.png', alpha_img=True, rough=0.8)
M_NET.use_backface_culling = False
M_TAPE = material('NetTape', color=srgb('#ece8dc'), rough=0.6)
M_HEM = material('NetTapeHem', color=srgb('#c9c5b8'), rough=0.7)
M_POLE = material('NetPole', color=srgb('#23262e'), metal=0.5, rough=0.4)
M_POST = material('NetPost', color=srgb('#d8232a'), metal=0.3, rough=0.35)

bm = bmesh.new()
uvl = bm.loops.layers.uv.new('UVMap')
CELL_TILE = 0.048                     # one texture tile = 4 cells of 1.2 cm
quad = [bm.verts.new(c) for c in ((-NET_X, 0, TOP + 0.001), (NET_X, 0, TOP + 0.001),
                                  (NET_X, 0, TOP + NET_H - TAPE + 0.002), (-NET_X, 0, TOP + NET_H - TAPE + 0.002))]
f = bm.faces.new(quad)
f.material_index = 0
for l in f.loops:
    l[uvl].uv = (l.vert.co.x / CELL_TILE, (l.vert.co.z - TOP) / CELL_TILE)
mesh_ob = new_obj('NetMesh', bm, [M_NET])

bm = bmesh.new()
bm.loops.layers.uv.new('UVMap')
box(bm, -NET_X, NET_X, -0.006, 0.006, TOP + NET_H - TAPE + HEM, TOP + NET_H, 0)
box(bm, -NET_X, NET_X, -0.0052, 0.0052, TOP + NET_H - TAPE, TOP + NET_H - TAPE + HEM, 1)
bm.normal_update()
tape = new_obj('NetTape', bm, [M_TAPE, M_HEM])
bevel(tape, 0.003, 3)

net_parts = [mesh_ob, tape]
POLE = 0.034
for s in (1, -1):
    bm = bmesh.new()
    bm.loops.layers.uv.new('UVMap')
    px0 = s * NET_X
    box(bm, px0, px0 + s * POLE, -POLE / 2, POLE / 2, TOP - 0.05, TOP + NET_H + 0.006, 0)       # post
    box(bm, s * (HW - 0.034), s * (HW - 0.016), -0.009, 0.009, UNDER - 0.058, UNDER - 0.03, 0)  # clamp screw
    bm.normal_update()
    pole = new_obj('NetPole', bm, [M_POLE])
    bevel(pole, 0.004, 2)

    bm = bmesh.new()
    bm.loops.layers.uv.new('UVMap')
    e = HW + 0.003
    # angled side plate: tall at the table edge, rising toward the post
    prism_xz(bm, [(s * e, UNDER - 0.035), (s * NET_X, TOP - 0.045), (s * NET_X, TOP + 0.064), (s * e, TOP + 0.014)],
             -0.012, 0.012, 0)
    # upper jaw on the playing surface, lower jaw (angled underside) under the slab
    prism_xz(bm, [(s * (HW - 0.07), TOP + 0.0005), (s * e, TOP + 0.0005), (s * e, TOP + 0.014), (s * (HW - 0.07), TOP + 0.009)],
             -0.016, 0.016, 0)
    prism_xz(bm, [(s * (HW - 0.06), UNDER - 0.016), (s * e, UNDER - 0.035), (s * e, UNDER - 0.003), (s * (HW - 0.06), UNDER - 0.003)],
             -0.016, 0.016, 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    clamp = new_obj('NetClamp', bm, [M_POST])
    bevel(clamp, 0.0025, 2, angle=30)
    net_parts += [pole, clamp]
net = bake_objects('Net', net_parts)
bpy.context.view_layer.objects.active = net
net.select_set(True)
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35), keep_sharp_edges=True)
print('NET tris', tri_count(net), 'dims', [round(d, 4) for d in net.dimensions],
      'mats', [m.name for m in net.data.materials])

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(BLEND, 'table.blend'))
print('GLB', export_glb([table], 'table.glb'))
print('GLB', export_glb([net], 'net.glb'))
