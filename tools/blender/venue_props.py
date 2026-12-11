# T006 — venue props for SpinRally. Headless:
#   Blender --background --factory-startup --python tools/blender/venue_props.py [-- --only=palm,spectator]
# Output: godot/assets/venues/<prop>.glb, assets/blender/venue_props.blend
#
# Every prop is exported as ONE mesh with ONE material ("VenuePart"). The part a face belongs
# to is encoded in its UVs: U = part_index + local_u (local_u in 0..0.999), V = local_v.
# Godot shaders (godot/assets/venues/shaders/prop_parts.gdshader, crowd.gdshader) read
# floor(UV.x) to pick the colour / emission of that part, so a MultiMesh of a prop is a single
# draw call and colours are set per venue without re-exporting.
# Spectator: V is the arm weight (0 body .. 1 hand) used by the crowd shader to raise the arms.
# Blender axes: X right, -Y = front of the prop (glTF +Z), Z up.
import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix

ROOT = os.path.expanduser('~/Projects/SpinRally')
OUT = os.path.join(ROOT, 'godot/assets/venues')
BLEND = os.path.join(ROOT, 'assets/blender')
os.makedirs(OUT, exist_ok=True)

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
ONLY = None
for a in argv:
    if a.startswith('--only='):
        ONLY = set(a[7:].split(','))


def clean():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials):
        for b in list(coll):
            coll.remove(b)


class PartMesh:
    """bmesh wrapper that writes part-encoded UVs on every face it adds."""

    def __init__(self):
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new('UVMap')

    def face(self, verts_co, part, uvs=None, v_fn=None):
        vs = [self.bm.verts.new(c) for c in verts_co]
        f = self.bm.faces.new(vs)
        for i, l in enumerate(f.loops):
            lu, lv = (uvs[i] if uvs else (0.5, 0.5))
            if v_fn:
                lv = v_fn(l.vert.co)
            l[self.uv].uv = (part + min(max(lu, 0.0), 0.999), lv)
        return f

    def box(self, c, s, part, v_fn=None, rot=None):
        """Axis box centre c, size s; optional rotation matrix (3x3) about c."""
        hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
        corners = [Vector((x, y, z)) for x, y, z in (
            (-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz),
            (-hx, -hy, hz), (hx, -hy, hz), (hx, hy, hz), (-hx, hy, hz))]
        if rot is not None:
            corners = [rot @ p for p in corners]
        corners = [Vector(c) + p for p in corners]
        quads = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        uvq = [(0, 0), (1, 0), (1, 1), (0, 1)]
        for q in quads:
            self.face([corners[i] for i in q], part, uvq, v_fn)

    def tube(self, path, radii, sides, part, cap_top=True, cap_bottom=True, v_fn=None, twist=0.0):
        """Generalised cylinder along a list of points with per-ring radius."""
        rings = []
        n = len(path)
        for i, p in enumerate(path):
            p = Vector(p)
            t = (Vector(path[min(i + 1, n - 1)]) - Vector(path[max(i - 1, 0)])).normalized()
            ref = Vector((0, 0, 1)) if abs(t.z) < 0.95 else Vector((1, 0, 0))
            a = t.cross(ref).normalized()
            b = t.cross(a).normalized()
            ring = []
            for k in range(sides):
                ang = 2 * math.pi * k / sides + twist * i
                ring.append(p + radii[i] * (math.cos(ang) * a + math.sin(ang) * b))
            rings.append(ring)
        for i in range(n - 1):
            for k in range(sides):
                k2 = (k + 1) % sides
                self.face([rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]], part,
                          [(k / sides, i / (n - 1)), ((k + 1) / sides, i / (n - 1)),
                           ((k + 1) / sides, (i + 1) / (n - 1)), (k / sides, (i + 1) / (n - 1))], v_fn)
        if cap_bottom:
            self.face(list(reversed(rings[0])), part, None, v_fn)
        if cap_top:
            self.face(rings[-1], part, None, v_fn)

    def sphere(self, c, r, part, seg=8, rings=6, part_fn=None, scale=(1, 1, 1), v_fn=None):
        c = Vector(c)
        pts = []
        for j in range(rings + 1):
            th = math.pi * j / rings
            row = []
            for k in range(seg):
                ph = 2 * math.pi * k / seg
                row.append(c + Vector((r * scale[0] * math.sin(th) * math.cos(ph),
                                       r * scale[1] * math.sin(th) * math.sin(ph),
                                       r * scale[2] * math.cos(th))))
            pts.append(row)
        for j in range(rings):
            for k in range(seg):
                k2 = (k + 1) % seg
                if j == 0:
                    q = [pts[0][k], pts[1][k2], pts[1][k]]
                elif j == rings - 1:
                    q = [pts[j][k], pts[j][k2], pts[j + 1][k]]
                else:
                    q = [pts[j][k], pts[j][k2], pts[j + 1][k2], pts[j + 1][k]]
                # reverse for outward normals (theta from +Z down)
                q = list(reversed(q))
                cen = sum(q, Vector()) / len(q)
                p = part_fn(cen - c) if part_fn else part
                self.face(q, p, None, v_fn)

    def finish(self, name, smooth_angle=40):
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method='BEAUTY', ngon_method='BEAUTY')
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        mat = bpy.data.materials.get('VenuePart') or bpy.data.materials.new('VenuePart')
        me.materials.append(mat)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        bpy.context.view_layer.objects.active = ob
        for o in bpy.context.scene.objects:
            o.select_set(o == ob)
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(smooth_angle))
        return ob


def export(ob, name):
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    path = os.path.join(OUT, name + '.glb')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
                              export_apply=True, export_yup=True, export_materials='PLACEHOLDER')
    tris = len(ob.data.polygons)
    d = ob.dimensions
    print('PROP %-16s tris %5d  dims %.2f x %.2f x %.2f  -> %s' % (name, tris, d.x, d.y, d.z, path))
    return path


def want(n):
    return ONLY is None or n in ONLY


# ------------------------------------------------------------------ fan paddle (crowd)
# User decision 2026-12-10 (AGENTS.md rule 11): no characters, figures or arms anywhere. The
# crowd is a sea of floating fan paddles (mini bats, like the floating-bat players).
# Parts: 0 face (per-instance colour), 1 rim, 2 handle, 3 emblem (ball mark).
# V = normalised height (0 handle end .. 1 top) for the crowd shader's wave.
FP_TOP = 0.72


def fan_paddle():
    pm = PartMesh()
    hv = lambda co: max(0.0, min(1.0, co.z / FP_TOP))
    cz, rx, rz, t = 0.47, 0.22, 0.245, 0.024
    n = 18
    ring_f = [Vector((rx * math.cos(2 * math.pi * k / n), -t / 2, cz + rz * math.sin(2 * math.pi * k / n))) for k in range(n)]
    ring_b = [Vector((p.x, t / 2, p.z)) for p in ring_f]
    pm.face(list(reversed(ring_f)), 0, None, hv)          # front (-Y)
    pm.face(ring_b, 0, None, hv)                          # back
    for k in range(n):
        k2 = (k + 1) % n
        pm.face([ring_f[k], ring_f[k2], ring_b[k2], ring_b[k]], 1, None, hv)
    # emblem: white ball mark on the front, slightly proud
    m = 12
    em = [Vector((0.075 * math.cos(2 * math.pi * k / m), -t / 2 - 0.003, cz + 0.06 + 0.075 * math.sin(2 * math.pi * k / m)))
          for k in range(m)]
    pm.face(list(reversed(em)), 3, None, hv)
    # handle
    pm.tube([(0, 0, 0.0), (0, 0, cz - rz + 0.02)], [0.03, 0.026], 6, 2, v_fn=hv)
    return pm.finish('FanPaddle', smooth_angle=30)


# ------------------------------------------------------------------ palm
# Parts: 0 trunk, 1 fronds, 2 coconuts.
def palm():
    pm = PartMesh()
    n = 14
    path, radii = [], []
    for i in range(n + 1):
        t = i / n
        x = 0.9 * t * t
        z = 6.2 * t
        path.append((x, 0.1 * math.sin(t * 3), z))
        radii.append((0.2 - 0.07 * t) * (1.08 if i % 2 == 0 else 0.97))
    pm.tube(path, radii, 8, 0, cap_top=True)
    top = Vector(path[-1])
    for i in range(3):
        a = i * 2.1
        pm.sphere(top + Vector((0.16 * math.cos(a), 0.16 * math.sin(a), -0.12)), 0.1, 2, seg=6, rings=4)
    fronds = 11
    for f in range(fronds):
        ang = 2 * math.pi * f / fronds + 0.3 * math.sin(f * 7.3)
        length = 2.4 + 0.5 * math.sin(f * 2.7)
        rise = 0.6 + 0.3 * math.cos(f * 1.9)
        d = Vector((math.cos(ang), math.sin(ang), 0))
        side = Vector((-d.y, d.x, 0))
        seg = 7
        spine = []
        for k in range(seg + 1):
            t = k / seg
            spine.append(top + d * (length * t) + Vector((0, 0, rise * math.sin(t * math.pi * 0.8) - 1.6 * t * t)))
        for k in range(seg):
            t0, t1 = k / seg, (k + 1) / seg
            w0 = 0.5 * math.sin(math.pi * min(1.0, t0 * 1.15 + 0.05)) + 0.04
            w1 = 0.5 * math.sin(math.pi * min(1.0, t1 * 1.15 + 0.05)) + 0.04
            a0, a1 = spine[k], spine[k + 1]
            fold = Vector((0, 0, -0.12))
            for sgn in (-1, 1):
                # leaflet edge with a saw-tooth outline for the frond silhouette
                e0 = a0 + side * sgn * w0 + fold * (w0 / 0.5)
                e1 = a1 + side * sgn * w1 * 0.75 + fold * (w1 / 0.5) + d * 0.12
                q = [a0, e0, e1, a1] if sgn > 0 else [a0, a1, e1, e0]
                pm.face(q, 1, [(t0, 0.5), (t0, sgn * 0.5 + 0.5), (t1, sgn * 0.5 + 0.5), (t1, 0.5)])
    # fronds are double-sided in Godot (cull_disabled in prop shader for part 1)
    return pm.finish('Palm', smooth_angle=50)


# ------------------------------------------------------------------ arcade cabinet
# Parts: 0 side panels (per-instance colour), 1 black body, 2 screen (local UV), 3 marquee
# (local UV, emissive), 4 control panel, 5 buttons (emissive), 6 trim (T-molding, emissive tint).
def arcade_cabinet():
    pm = PartMesh()
    W = 0.72
    # side profile (y, z), front is -Y
    prof = [(-0.30, 0.0), (0.34, 0.0), (0.34, 1.86), (-0.26, 1.86), (-0.30, 1.56), (-0.20, 1.52),
            (-0.20, 1.10), (-0.44, 0.98), (-0.44, 0.88), (-0.30, 0.84)]
    for s in (-1, 1):
        x0 = s * W / 2
        x1 = x0 - s * 0.035
        outer = [Vector((x0, y, z)) for y, z in prof]
        inner = [Vector((x1, y, z)) for y, z in prof]
        pm.face(outer if s > 0 else list(reversed(outer)), 0)
        pm.face(list(reversed(inner)) if s > 0 else inner, 0)
        # T-molding edge strip around the profile (part 6)
        for i in range(len(prof)):
            k = (i + 1) % len(prof)
            q = [outer[i], outer[k], inner[k], inner[i]]
            pm.face(q if s < 0 else list(reversed(q)), 6)
    iw = W - 0.07
    # body front panels and back
    pm.box((0, -0.29, 0.42), (iw, 0.02, 0.84), 1)
    pm.box((0, 0.335, 0.93), (iw, 0.02, 1.86), 1)
    pm.box((0, 0.02, 1.855), (iw, 0.64, 0.02), 1)
    # control panel slab, tilted
    rot = Matrix.Rotation(math.radians(-16), 3, 'X')
    pm.box((0, -0.33, 0.95), (iw, 0.3, 0.05), 4, rot=rot)
    # buttons and joystick
    for i, bx in enumerate((0.02, 0.1, 0.18, -0.16)):
        h = 0.06 if i == 3 else 0.025
        pm.tube([(bx, -0.36, 0.975), (bx, -0.36, 0.975 + h)], [0.022, 0.022], 6, 5)
    pm.sphere((-0.16, -0.36, 1.05), 0.03, 5, seg=6, rings=4)
    # bezel and screen (angled back)
    tilt = math.atan2(0.10, 0.42)
    rot = Matrix.Rotation(-tilt, 3, 'X')
    pm.box((0, -0.15, 1.31), (iw, 0.04, 0.44), 1, rot=rot)
    sc = [Vector((-0.27, -0.03, -0.19)), Vector((0.27, -0.03, -0.19)), Vector((0.27, -0.03, 0.19)),
          Vector((-0.27, -0.03, 0.19))]
    sc = [Vector((0, -0.15, 1.31)) + rot @ p for p in sc]
    pm.face(sc, 2, [(0, 0), (1, 0), (1, 1), (0, 1)])
    # marquee box with an emissive front
    pm.box((0, -0.12, 1.71), (iw, 0.26, 0.27), 1)
    mq = [Vector((-iw / 2 + 0.01, -0.255, 1.59)), Vector((iw / 2 - 0.01, -0.255, 1.59)),
          Vector((iw / 2 - 0.01, -0.278, 1.83)), Vector((-iw / 2 + 0.01, -0.278, 1.83))]
    pm.face(mq, 3, [(0, 0), (1, 0), (1, 1), (0, 1)])
    return pm.finish('ArcadeCabinet', smooth_angle=20)


# ------------------------------------------------------------------ water tower (rooftop)
# Parts: 0 wood staves, 1 steel (legs, hoops), 2 roof.
def water_tower():
    pm = PartMesh()
    R, H, base = 1.5, 2.6, 3.2
    n = 18
    pm.tube([(0, 0, base), (0, 0, base + H)], [R, R * 0.97], n, 0)
    for z in (0.3, 1.0, 1.7, 2.35):
        pm.tube([(0, 0, base + z), (0, 0, base + z + 0.06)], [R + 0.03, R + 0.03], n, 1)
    pm.tube([(0, 0, base + H), (0, 0, base + H + 1.0), (0, 0, base + H + 1.15)], [R + 0.12, 0.25, 0.05], n, 2,
            cap_top=False)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        p0 = Vector((1.25 * math.cos(a), 1.25 * math.sin(a), 0))
        p1 = Vector((1.0 * math.cos(a), 1.0 * math.sin(a), base))
        pm.tube([p0, p1], [0.09, 0.08], 6, 1)
    for z in (1.2, 2.4):
        pm.tube([(0, 0, z), (0, 0, z + 0.08)], [1.16 - z * 0.05, 1.16 - z * 0.05], 4, 1, cap_top=False,
                cap_bottom=False, twist=0)
    pm.box((0, 0, base - 0.05), (2.6, 2.6, 0.12), 1)
    return pm.finish('WaterTower', smooth_angle=35)


# ------------------------------------------------------------------ lamp post (boardwalk)
# Parts: 0 painted iron, 1 globe (emissive).
def lamp_post():
    pm = PartMesh()
    pm.tube([(0, 0, 0), (0, 0, 0.12), (0, 0, 0.35)], [0.16, 0.12, 0.08], 10, 0)
    pm.tube([(0, 0, 0.35), (0, 0, 3.1)], [0.06, 0.045], 8, 0)
    for s in (-1, 1):
        pm.tube([(0, 0, 3.0), (s * 0.25, 0, 3.15), (s * 0.42, 0, 3.12)], [0.03, 0.03, 0.03], 6, 0)
        pm.tube([(s * 0.42, 0, 3.12), (s * 0.42, 0, 3.05)], [0.07, 0.05], 8, 0, cap_bottom=False)
        pm.sphere((s * 0.42, 0, 2.9), 0.15, 1, seg=10, rings=7)
    pm.sphere((0, 0, 3.15), 0.06, 0, seg=8, rings=5)
    return pm.finish('LampPost', smooth_angle=50)


# ------------------------------------------------------------------ pendant lamp (lodge)
# Parts: 0 shade (enamel), 1 bulb / inner glow (emissive), 2 cord.
def pendant_lamp():
    pm = PartMesh()
    pm.tube([(0, 0, 0.0), (0, 0, 0.04), (0, 0, 0.22), (0, 0, 0.3)], [0.38, 0.36, 0.14, 0.05], 16, 0,
            cap_bottom=False)
    # inner face of the shade, glowing
    pm.tube([(0, 0, 0.21), (0, 0, 0.035)], [0.13, 0.35], 16, 1, cap_bottom=False, cap_top=False)
    pm.sphere((0, 0, 0.06), 0.08, 1, seg=8, rings=6)
    pm.tube([(0, 0, 0.3), (0, 0, 2.5)], [0.012, 0.012], 5, 2)
    return pm.finish('PendantLamp', smooth_angle=50)


# ------------------------------------------------------------------ stage fixture (dome/arcade)
# Parts: 0 black housing, 1 lens (emissive). Aims along -Z (down) by default.
def stage_fixture():
    pm = PartMesh()
    pm.tube([(0, 0, 0.0), (0, 0, -0.42)], [0.2, 0.22], 14, 0)
    pm.tube([(0, 0, -0.42), (0, 0, -0.44)], [0.19, 0.19], 14, 1, cap_top=False)
    for s in (-1, 1):
        pm.box((s * 0.25, 0, -0.1), (0.03, 0.06, 0.4), 0)
    pm.box((0, 0, 0.12), (0.53, 0.06, 0.03), 0)
    return pm.finish('StageFixture', smooth_angle=40)


# ------------------------------------------------------------------ main
clean()
built = []
for name, fn in (('fan_paddle', fan_paddle), ('palm', palm), ('arcade_cabinet', arcade_cabinet),
                 ('water_tower', water_tower), ('lamp_post', lamp_post), ('pendant_lamp', pendant_lamp),
                 ('stage_fixture', stage_fixture)):
    if want(name):
        ob = fn()
        export(ob, name)
        built.append(ob)
# lay them out side by side in the .blend for inspection
x = 0.0
for ob in built:
    ob.location.x = x
    x += max(ob.dimensions.x, 1.0) + 0.8
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(BLEND, 'venue_props.blend'))
print('VENUE_PROPS done', len(built))
