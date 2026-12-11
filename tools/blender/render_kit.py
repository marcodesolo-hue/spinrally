# T002 render-compare loop: imports the exported GLBs (what Godot will get) into a clean
# scene with a 3-point rig and a neutral grey backdrop, renders with Eevee.
#   Blender --background --factory-startup --python tools/blender/render_kit.py -- <what> <tag>
#   what: bat | table | ball | kit | all     tag: v1, v2, ... or final
# Output: docs/inspection/T002/<asset>_<shot>_<tag>.png  (kit -> kit_<tag>.png)
import bpy, math, os, sys
from mathutils import Vector, Euler
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_common import MODELS, INSPECT

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
WHAT = argv[0] if argv else 'all'
TAG = argv[1] if len(argv) > 1 else 'v1'


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scn = bpy.context.scene
    scn.render.engine = 'BLENDER_EEVEE'
    scn.eevee.taa_render_samples = 64
    try:
        scn.eevee.use_raytracing = True
        scn.eevee.ray_tracing_options.resolution_scale = '1'
    except Exception:
        pass
    scn.eevee.use_shadows = True
    scn.view_settings.view_transform = 'Standard'   # close to Godot's default linear tonemap
    scn.view_settings.look = 'None'
    scn.render.resolution_percentage = 100
    w = bpy.data.worlds.new('World')
    scn.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes['Background']
    bg.inputs['Color'].default_value = (0.18, 0.18, 0.19, 1)
    bg.inputs['Strength'].default_value = 0.35
    return scn


def import_glb(name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(MODELS, name))
    return [o for o in bpy.data.objects if o not in before]


def backdrop(size, z=0.0):
    """Neutral grey sweep: floor plus a curved wall behind."""
    import bmesh
    me = bpy.data.meshes.new('Backdrop')
    bm = bmesh.new()
    prof = [(-size, 0.0), (size * 0.3, 0.0)]     # floor, then a quarter-circle up into the wall
    R = size * 0.5
    for k in range(1, 9):
        a = k / 8 * math.pi / 2
        prof.append((size * 0.3 + R * math.sin(a), R - R * math.cos(a)))
    prof.append((size * 0.3 + R, size * 1.2))
    rows = []
    for x in (-size * 1.5, size * 1.5):
        rows.append([bm.verts.new((x, py, z + pz)) for py, pz in prof])
    for i in range(len(prof) - 1):
        bm.faces.new((rows[0][i], rows[1][i], rows[1][i + 1], rows[0][i + 1]))
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new('Backdrop', me)
    bpy.context.scene.collection.objects.link(ob)
    m = bpy.data.materials.new('BackdropGrey')
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (0.16, 0.16, 0.165, 1)
    b.inputs['Roughness'].default_value = 0.8
    me.materials.append(m)
    return ob


def light(name, kind, loc, target, energy, size=1.0, color=(1, 1, 1)):
    ld = bpy.data.lights.new(name, kind)
    ld.energy = energy
    ld.color = color
    if kind == 'AREA':
        ld.size = size
    ob = bpy.data.objects.new(name, ld)
    ob.location = loc
    bpy.context.scene.collection.objects.link(ob)
    d = Vector(target) - Vector(loc)
    ob.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    return ob


def three_point(center, scale):
    c = Vector(center)
    s = scale
    if s > 1:
        # table-scale: positions chosen so each light's mirror point on the glossy top (z=0.76)
        # falls outside the table seen from the in-game camera (no blown hotspot)
        key, fill, rim = Vector((1.0, -0.6, 2.0)), Vector((-1.8, 0.3, 0.5)), Vector((-0.4, 1.6, 2.6))
    else:
        key, fill, rim = Vector((1.2, -1.4, 1.6)), Vector((-1.6, -0.9, 0.6)), Vector((-0.4, 1.6, 1.3))
    light('Key', 'AREA', c + key * s, c, 55 * s * s, size=1.0 * s, color=(1, 0.97, 0.92))
    light('Fill', 'AREA', c + fill * s, c, 18 * s * s, size=1.6 * s, color=(0.9, 0.95, 1))
    light('Rim', 'AREA', c + rim * s, c, 45 * s * s, size=0.8 * s)


def camera(loc, target, lens=50, roll=0.0):
    cd = bpy.data.cameras.new('Cam')
    cd.lens = lens
    cd.clip_start = 0.01
    ob = bpy.data.objects.new('Cam', cd)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    d = Vector(target) - Vector(loc)
    q = d.to_track_quat('-Z', 'Y')
    ob.rotation_euler = q.to_euler()
    if roll:
        ob.rotation_euler.rotate_axis('Z', math.radians(roll))
    bpy.context.scene.camera = ob
    return ob


def render(name, res=(1200, 900)):
    scn = bpy.context.scene
    scn.render.resolution_x, scn.render.resolution_y = res
    path = os.path.join(INSPECT, f'{name}_{TAG}.png' if TAG else f'{name}.png')
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print('RENDERED', path)


def place(objs, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Parent imported roots to an empty and move that."""
    e = bpy.data.objects.new('Holder', None)
    bpy.context.scene.collection.objects.link(e)
    for o in objs:
        if o.parent is None:
            o.parent = e
    e.location = loc
    e.rotation_euler = Euler([math.radians(a) for a in rot])
    return e


# Blender space of the imported GLBs: x right, -Y toward the player (glTF +Z), Z up.
TABLE_CAM = ((0.0, -(1.37 + 1.6), 0.76 + 1.3), (0.0, 0.35, 0.62))     # in-game: 1.6 m behind, 1.3 m above top


def do_bat():
    for shot in ('hero', 'back', 'ingame', 'neck', 'side'):
        reset()
        bat = import_glb('bat.glb')
        if shot == 'ingame':
            # held like a forehand in front of the player, face toward the camera, handle down-right
            place(bat, (0, 0, 0.0), (-55, 0, -25))
            backdrop(1.5, z=-0.35)
            three_point((0, 0, 0), 0.6)
            camera((0.04, -0.40, 0.28), (0.0, 0.0, -0.02), lens=40)
            render('bat_ingame', (1280, 800))
        else:
            backdrop(1.5, z=-0.25)
            three_point((0, 0, 0), 0.6)
            if shot == 'hero':
                camera((0.30, -0.40, 0.10), (0, 0, -0.035), lens=65)
            elif shot == 'side':
                camera((0.50, -0.02, -0.045), (0, 0, -0.045), lens=55)
            elif shot == 'neck':
                camera((0.10, -0.16, -0.02), (0, 0, -0.075), lens=60)
            else:
                camera((-0.26, 0.40, 0.14), (0, 0, -0.035), lens=65)
            render(f'bat_{shot}', (1000, 1000))


def do_table():
    for shot in ('hero', 'low', 'ingame'):
        reset()
        import_glb('table.glb')
        import_glb('net.glb')
        backdrop(9, z=0.0)
        three_point((0, 0, 0.6), 3.2)
        if shot == 'hero':
            camera((3.6, -3.4, 2.3), (0, 0, 0.45), lens=35)
            render('table_hero', (1280, 800))
        elif shot == 'low':
            camera((2.6, -2.2, 0.75), (0, 0.2, 0.42), lens=30)
            render('table_low', (1280, 800))
        else:
            camera(*TABLE_CAM, lens=24)
            render('table_ingame', (1280, 800))


def do_ball():
    reset()
    import_glb('ball.glb')
    backdrop(0.5, z=-0.02)
    three_point((0, 0, 0), 0.15)
    camera((0.07, -0.09, 0.05), (0, 0, 0), lens=80)
    render('ball_hero', (800, 800))


def do_kit():
    reset()
    import_glb('table.glb')
    import_glb('net.glb')
    ball = import_glb('ball.glb')
    place(ball, (0.15, 0.35, 0.98))
    bat = import_glb('bat.glb')
    cam_loc, cam_tgt = TABLE_CAM
    # bat ~0.55 m in front of the camera, lower right, like the framing references
    place(bat, (0.24, -2.42, 1.70), (-40, -35, 0))
    backdrop(9, z=0.0)
    three_point((0, 0, 0.6), 3.2)
    camera(cam_loc, cam_tgt, lens=24)
    global TAG
    t = TAG
    TAG = ''
    render('kit_final' if t == 'final' else f'kit_{t}', (1280, 800))
    TAG = t


if WHAT in ('bat', 'all'):
    do_bat()
if WHAT in ('table', 'all'):
    do_table()
if WHAT in ('ball', 'all'):
    do_ball()
if WHAT in ('kit', 'all'):
    do_kit()
