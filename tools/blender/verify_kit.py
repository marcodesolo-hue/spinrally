# T002 acceptance: re-import each GLB into an empty scene and report what Godot will get.
#   Blender --background --factory-startup --python tools/blender/verify_kit.py
# Prints bbox (in glTF axes: x, y up, z), tri count, materials, object scales, packed images,
# and the checks: table top max y = 0.76 +- 0.002, bat blade size, net height, ball radius,
# tri budgets, no default material names, no unapplied scale, no missing image data.
import bpy, os, re, sys
from mathutils import Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_common import MODELS

BUDGET = {'bat.glb': 6000, 'table.glb': 8000, 'net.glb': 2000, 'ball.glb': 600}
fails = []


def check(cond, msg):
    print(('  PASS ' if cond else '  FAIL ') + msg)
    if not cond:
        fails.append(msg)


def gl(v):          # Blender Z-up -> glTF Y-up (x, y, z) = (x, z, -y)
    return Vector((v.x, v.z, -v.y))


for name in ('bat.glb', 'table.glb', 'net.glb', 'ball.glb'):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = os.path.join(MODELS, name)
    print(f'== {name}  ({os.path.getsize(path)} bytes)')
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    pts, tris, mats = [], 0, []
    for o in meshes:
        for v in o.data.vertices:
            pts.append(gl(o.matrix_world @ v.co))
        tris += sum(len(p.vertices) - 2 for p in o.data.polygons)
        mats += [m.name for m in o.data.materials if m and m.name not in mats]
        print(f'  object {o.name}: scale {tuple(round(s, 6) for s in o.scale)} '
              f'rot {tuple(round(r, 6) for r in o.rotation_euler)} loc {tuple(round(l, 6) for l in o.location)}')
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    print(f'  bbox min {tuple(round(c, 4) for c in lo)} max {tuple(round(c, 4) for c in hi)} '
          f'size {tuple(round(c, 4) for c in hi - lo)}')
    print(f'  tris {tris}   materials {mats}')
    imgs = [i for i in bpy.data.images if i.type == 'IMAGE']
    for i in imgs:
        print(f'  image {i.name}: packed={i.packed_file is not None} size={tuple(i.size)} has_data={i.has_data}')
    print(f'  packed images: {sum(1 for i in imgs if i.packed_file is not None)} / {len(imgs)}')

    check(tris <= BUDGET[name], f'{name} tris {tris} <= {BUDGET[name]}')
    check(all(not re.match(r'^Material(\.\d+)?$', m) for m in mats), f'{name} no default material names')
    check(all(all(abs(s - 1) < 1e-6 for s in o.scale) for o in meshes), f'{name} all object scales 1.0')
    check(all(i.packed_file is not None and i.size[0] > 0 for i in imgs), f'{name} every image packed with pixel data')

    if name == 'table.glb':
        check(abs(hi.y - 0.76) <= 0.002, f'table top max y {hi.y:.5f} == 0.76 +- 0.002')
        check(abs((hi.x - lo.x) - 1.525) < 0.002 and abs((hi.z - lo.z) - 2.74) < 0.002,
              f'table top 1.525 x 2.74 (got {hi.x - lo.x:.4f} x {hi.z - lo.z:.4f}, long axis z)')
        check(abs(hi.x + lo.x) < 1e-4 and abs(hi.z + lo.z) < 1e-4, 'table centred on origin')
        check(set(['TableTop', 'TableLines', 'TableEdge', 'TableBase', 'TableApron']) <= set(mats),
              'table has TableTop/TableLines/TableEdge/TableBase/TableApron')
    if name == 'net.glb':
        top = hi.y
        o = meshes[0]
        ti = o.data.materials.find('NetTape')
        tape = [gl(o.matrix_world @ o.data.vertices[v].co) for p in o.data.polygons if p.material_index == ti for v in p.vertices]
        net_top = max(p.y for p in tape)
        print(f'  tape top {net_top:.4f}, tape x span {min(p.x for p in tape):.4f}..{max(p.x for p in tape):.4f}')
        check(abs(net_top - (0.76 + 0.1525)) < 0.001, f'net top {net_top:.4f} = 0.76 + 0.1525')
        check(abs(max(p.x for p in tape) - (0.7625 + 0.1525)) < 0.001, f'net overhang: tape ends at x = 0.915 (side line 0.7625 + 0.1525)')
        print(f'  net mesh alpha mode: {[m.blend_method if hasattr(m, "blend_method") else "-" for m in bpy.data.materials]}')
    if name == 'bat.glb':
        o = meshes[0]
        blade = {i for i, m in enumerate(o.data.materials) if m.name in ('BatRubberRed', 'BatRubberBlack')}
        bp = [gl(o.matrix_world @ o.data.vertices[v].co) for p in o.data.polygons
              if p.material_index in blade for v in p.vertices]
        bw = max(p.x for p in bp) - min(p.x for p in bp)
        bh = max(p.y for p in bp) - min(p.y for p in bp)
        print(f'  rubber (blade face) size: {bw * 1000:.1f} x {bh * 1000:.1f} mm')
        # wooden head: from the top down to where the flare narrows to the grip width (28 mm)
        allp = [gl(o.matrix_world @ v.co) for v in o.data.vertices]
        neck_y = max(p.y for p in allp if p.y < -0.06 and abs(p.x) < 0.0145 and abs(p.x) > 0.0135) if any(
            p.y < -0.06 and 0.0135 < abs(p.x) < 0.0145 for p in allp) else float('nan')
        print(f'  wooden head: width {bw * 1000:.1f} mm, top {hi.y * 1000:.1f} mm to grip-width point {neck_y * 1000:.1f} mm '
              f'= {(hi.y - neck_y) * 1000:.1f} mm tall')
        check(0.145 <= bw <= 0.152 and 0.140 <= bh <= 0.150, 'rubber face ~150 x 144 mm (ends at the shoulder)')
        check(0.150 <= hi.y - neck_y <= 0.166, 'wooden head ~158 mm tall to the grip')
        check(abs(hi.x + lo.x) < 1e-3 and abs(max(p.y for p in bp) - 0.079) < 0.002, 'bat origin at blade centre')
        red = o.data.materials.find('BatRubberRed')
        rz = [gl(o.matrix_world @ o.data.vertices[v].co).z for p in o.data.polygons if p.material_index == red for v in p.vertices]
        check(min(rz) > 0, f'red rubber on +Z (z {min(rz):.4f}..{max(rz):.4f})')
        check(lo.y < -0.17 and abs(lo.y) > hi.y, f'handle along -Y (min y {lo.y:.4f})')
        check('BatStripe' in mats, 'BatStripe material present')
    if name == 'ball.glb':
        check(abs((hi.x - lo.x) / 2 - 0.02) < 0.0005, f'ball radius {(hi.x - lo.x) / 2:.4f} ~ 0.020')

print('RESULT', 'ALL PASS' if not fails else f'{len(fails)} FAIL: {fails}')
