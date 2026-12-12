# T006 — banner atlases for the five venues (text baked with Oswald Bold, OFL).
#   Blender --background --factory-startup --python tools/blender/venue_banners.py [-- --only=grand_dome]
# Output: godot/assets/textures/venues/banners_<id>.png  (2048 x 1024, sRGB)
# Atlas rows (pixels from the top; venue_builder.gd uses the same table):
#   row 0   0..256   venue-name board       (gradient A -> B, white name)
#   row 1 256..512   SPINRALLY board        (dark, name in A, ball mark in B)
#   row 2 512..768   tagline board          (solid B, dark tagline)
#   row 3 768..896   table apron strip      (apron colour, dark repeated name; unused since T015)
#   row 4 896..1024  stand LED ribbon       (chevrons A/B on dark)
# The venue name only ever appears on barrier boards and the apron (PLAN section 2).
# T015: also godot/assets/textures/venues/name_panel_<id>.png (1280 x 200): the board on the
# table's end panels, apron colour with the venue name in big dark letters filling its height.
#   ... venue_banners.py -- --panels-only      only the name panels (atlases untouched)
import bpy, math, os, sys

ROOT = os.path.expanduser('~/Projects/SpinRally')
OUT = os.path.join(ROOT, 'godot/assets/textures/venues')
FONT = os.path.join(ROOT, 'godot/assets/fonts/Oswald-Bold.ttf')
os.makedirs(OUT, exist_ok=True)

VENUES = {
    'neon_rooftop':     dict(name='NEON ROOFTOP', tag='NIGHT SERIES', a='#ff2e88', b='#2ee6ff', apron='#2ee6ff'),
    'sunset_boardwalk': dict(name='SUNSET BOARDWALK', tag='SUMMER OPEN', a='#ff7a45', b='#1fb5a8', apron='#ff7a45'),
    'snow_lodge':       dict(name='SNOW LODGE', tag='WINTER CLASSIC', a='#7cc8ff', b='#ffb648', apron='#ffb648'),
    'grand_dome':       dict(name='GRAND DOME', tag='CHAMPIONSHIP FINALS', a='#6a3cff', b='#ffcf3f', apron='#ffcf3f'),
    'arcade_hall':      dict(name='ARCADE HALL', tag='HIGH SCORE CUP', a='#b6ff3c', b='#8a2be2', apron='#b6ff3c'),
}
DARK = '#0e1430'
W, H = 2048, 1024
PW, PH = 1280, 200   # name panel (1.152 x 0.18 m board, table.py)
S = 0.01   # scene units per pixel

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
ONLY = None
PANELS_ONLY = '--panels-only' in argv
for a in argv:
    if a.startswith('--only='):
        ONLY = set(a[7:].split(','))


def lin(h):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple([x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c] + [1.0])


def mix(a, b, t):
    return tuple(a[i] * (1 - t) + b[i] * t for i in range(4))


def clean():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.curves, bpy.data.cameras):
        for b in list(coll):
            coll.remove(b)


def emit_mat(name, col=None, grad=None, stripes=0.0):
    """Emission-only material. grad=(colA, colB) is a left->right gradient in object space."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    em = nt.nodes.new('ShaderNodeEmission')
    em.inputs['Strength'].default_value = 1.0
    nt.links.new(em.outputs['Emission'], out.inputs['Surface'])
    if grad:
        tc = nt.nodes.new('ShaderNodeTexCoord')
        sep = nt.nodes.new('ShaderNodeSeparateXYZ')
        ramp = nt.nodes.new('ShaderNodeValToRGB')
        ramp.color_ramp.elements[0].color = grad[0]
        ramp.color_ramp.elements[1].color = grad[-1]
        if len(grad) == 3:
            e = ramp.color_ramp.elements.new(0.5)
            e.color = grad[1]
        nt.links.new(tc.outputs['Generated'], sep.inputs['Vector'])
        col_socket = ramp.outputs['Color']
        nt.links.new(sep.outputs['X'], ramp.inputs['Fac'])
        if stripes > 0:
            wave = nt.nodes.new('ShaderNodeTexWave')
            wave.wave_type = 'BANDS'
            wave.bands_direction = 'DIAGONAL'
            wave.inputs['Scale'].default_value = 6.0
            wave.inputs['Distortion'].default_value = 0.0
            wave.wave_profile = 'SAW'
            nt.links.new(tc.outputs['Generated'], wave.inputs['Vector'])
            mixn = nt.nodes.new('ShaderNodeMix')
            mixn.data_type = 'RGBA'
            mixn.blend_type = 'MULTIPLY'
            mixn.inputs['Factor'].default_value = stripes
            nt.links.new(col_socket, mixn.inputs['A'])
            gm = nt.nodes.new('ShaderNodeMath')
            gm.operation = 'GREATER_THAN'
            gm.inputs[1].default_value = 0.55
            nt.links.new(wave.outputs['Fac'], gm.inputs[0])
            inv = nt.nodes.new('ShaderNodeMapRange')
            inv.inputs['To Min'].default_value = 1.0
            inv.inputs['To Max'].default_value = 0.78
            nt.links.new(gm.outputs[0], inv.inputs['Value'])
            nt.links.new(inv.outputs['Result'], mixn.inputs['B'])
            col_socket = mixn.outputs['Result']
        nt.links.new(col_socket, em.inputs['Color'])
    else:
        em.inputs['Color'].default_value = col
    return m


def rect(name, x0, y0, x1, y1, mat):
    """Rectangle in pixel coords (origin top-left), z = layer."""
    bpy.ops.mesh.primitive_plane_add(size=1)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = ((x1 - x0) * S, (y1 - y0) * S, 1)
    ob.location = ((x0 + x1) / 2 * S, -(y0 + y1) / 2 * S, 0)
    ob.data.materials.append(mat)
    return ob


def poly(name, pts, mat, z=0.001):
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x * S, -y * S, z) for x, y in pts], [], [list(range(len(pts)))])
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat)
    return ob


def text(body, cx, cy, max_w, max_h, mat, z=0.002, spacing=1.0, font=None):
    cu = bpy.data.curves.new('T_' + body[:8], 'FONT')
    cu.body = body
    cu.font = font
    cu.align_x = 'CENTER'
    cu.align_y = 'CENTER'
    cu.space_character = spacing
    cu.size = 1.0
    ob = bpy.data.objects.new('T_' + body[:8], cu)
    bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.append(mat)
    bpy.context.view_layer.update()
    dw, dh = ob.dimensions.x / S, ob.dimensions.y / S
    k = min(max_w / max(dw, 1e-6), max_h / max(dh, 1e-6))
    ob.scale = (k, k, 1)
    ob.location = (cx * S, -cy * S, z)
    bpy.context.view_layer.update()
    # align_y CENTER centres the line box (ascender..descender); for caps, shift so the cap
    # height is centred: use the evaluated bounding box.
    bb = [ob.matrix_world @ __import__('mathutils').Vector(c) for c in ob.bound_box]
    ymid = (min(v.y for v in bb) + max(v.y for v in bb)) / 2
    ob.location.y += -cy * S - ymid
    return ob


def ball_mark(cx, cy, r, mat_ball, mat_ring):
    n = 40
    poly('ballring', [(cx + (r * 1.25) * math.cos(2 * math.pi * i / n), cy + (r * 1.25) * math.sin(2 * math.pi * i / n))
                      for i in range(n)], mat_ring, z=0.002)
    poly('ball', [(cx + r * math.cos(2 * math.pi * i / n), cy + r * math.sin(2 * math.pi * i / n))
                  for i in range(n)], mat_ball, z=0.003)


def build(vid, v):
    clean()
    font = bpy.data.fonts.load(FONT, check_existing=True)
    A, B, AP, D = lin(v['a']), lin(v['b']), lin(v['apron']), lin(DARK)
    WHITE = lin('#ffffff')
    # dark readable text colour for light grounds
    ink = lin('#141a3a')

    # row 0: venue name board
    rect('r0', 0, 0, W, 256, emit_mat('g0', grad=(mix(A, D, 0.55), A, mix(A, D, 0.55)), stripes=0.3))
    for sx in (0, 1):   # slanted accent blocks in B at both ends
        for i in range(3):
            x = 40 + i * 70 if sx == 0 else W - 40 - i * 70
            d = 1 if sx == 0 else -1
            poly('acc%d%d' % (sx, i), [(x, 256), (x + d * 40, 256), (x + d * 110, 0), (x + d * 70, 0)],
                 emit_mat('accm%d%d' % (sx, i), mix(B, D, 0.25 * i)))
    rect('r0bot', 0, 244, W, 256, emit_mat('w0b', B))
    # white name on saturated A; dark ink on light A (lime, ice blue) so it stays readable
    lum_a = 0.2126 * A[0] + 0.7152 * A[1] + 0.0722 * A[2]
    light_a = lum_a > 0.35
    shadow = emit_mat('sh0', mix(D, A, 0.15) if not light_a else mix(WHITE, A, 0.4))
    text(v['name'], W / 2 + 6, 128 + 6, 1480, 150, shadow, z=0.0015, spacing=1.06, font=font)
    text(v['name'], W / 2, 128, 1480, 150, emit_mat('t0', ink if light_a else WHITE), spacing=1.06, font=font)

    # row 1: SPINRALLY board
    rect('r1', 0, 256, W, 512, emit_mat('g1', grad=(mix(D, A, 0.18), D)))
    rect('r1line', 0, 498, W, 512, emit_mat('a1', A))
    text('SPINRALLY', W / 2 + 70, 384, 1400, 150, emit_mat('t1', A), spacing=1.1, font=font)
    ball_mark(W / 2 - 700, 384, 52, emit_mat('ballw', WHITE), emit_mat('ballb', B))
    ball_mark(W / 2 + 840, 384, 52, emit_mat('ballw2', WHITE), emit_mat('ballb2', B))

    # row 2: tagline board
    rect('r2', 0, 512, W, 768, emit_mat('g2', grad=(mix(B, D, 0.08), mix(B, D, 0.3)), stripes=0.18))
    for i in range(6):   # chevrons at the ends
        x = 60 + i * 34
        poly('cl%d' % i, [(x, 560), (x + 26, 560), (x + 66, 640), (x + 26, 720), (x, 720), (x + 40, 640)],
             emit_mat('cm%d' % i, mix(ink, B, 0.15 * i)))
        x2 = W - 60 - i * 34
        poly('cr%d' % i, [(x2, 560), (x2 - 26, 560), (x2 - 66, 640), (x2 - 26, 720), (x2, 720), (x2 - 40, 640)],
             emit_mat('cn%d' % i, mix(ink, B, 0.15 * i)))
    text(v['tag'], W / 2, 640, 1340, 140, emit_mat('t2', ink), spacing=1.08, font=font)

    # row 3: apron strip (16:1). Name centred, small marks either side.
    rect('r3', 0, 768, W, 896, emit_mat('g3', AP))
    text(v['name'], W / 2, 832, 1100, 78, emit_mat('t3', ink), spacing=1.15, font=font)
    for sx in (-1, 1):
        ball_mark(W / 2 + sx * 760, 832, 20, emit_mat('b3w%d' % sx, WHITE), emit_mat('b3r%d' % sx, ink))
        text('SPINRALLY', W / 2 + sx * 900, 832, 200, 46, emit_mat('t3s%d' % sx, ink), font=font)

    # row 4: LED ribbon, chevrons alternating A / B on dark
    rect('r4', 0, 896, W, 1024, emit_mat('g4', D))
    for i in range(32):
        x = i * 64
        c = A if i % 2 == 0 else B
        poly('rb%d' % i, [(x + 8, 916), (x + 30, 916), (x + 56, 960), (x + 30, 1004), (x + 8, 1004), (x + 34, 960)],
             emit_mat('rbm%d' % i, c))

    render(os.path.join(OUT, 'banners_%s.png' % vid), W, H)
    print('BANNERS', vid)


def build_panel(vid, v):
    """Name board for the table's end panels: big dark name on the apron colour."""
    clean()
    font = bpy.data.fonts.load(FONT, check_existing=True)
    AP, D = lin(v['apron']), lin(DARK)
    ink = lin('#141a3a')
    rect('p', 0, 0, PW, PH, emit_mat('pg', grad=(mix(AP, D, 0.10), AP, mix(AP, D, 0.10))))
    text(v['name'], PW / 2, PH / 2, PW - 90, PH * 0.74, emit_mat('pt', ink), spacing=1.08, font=font)
    render(os.path.join(OUT, 'name_panel_%s.png' % vid), PW, PH)
    print('NAME PANEL', vid)


def render(path, w, h):
    cam_d = bpy.data.cameras.new('cam')
    cam_d.type = 'ORTHO'
    cam_d.ortho_scale = w * S
    cam = bpy.data.objects.new('cam', cam_d)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = (w / 2 * S, -h / 2 * S, 5)
    scn = bpy.context.scene
    scn.camera = cam
    scn.render.engine = 'CYCLES'
    scn.cycles.device = 'CPU'
    scn.cycles.samples = 24
    scn.cycles.use_denoising = False
    scn.render.resolution_x = w
    scn.render.resolution_y = h
    scn.render.resolution_percentage = 100
    scn.render.film_transparent = False
    scn.view_settings.view_transform = 'Standard'
    scn.view_settings.look = 'None'
    scn.world = bpy.data.worlds.new('w') if scn.world is None else scn.world
    scn.world.color = (0, 0, 0)
    scn.render.image_settings.file_format = 'PNG'
    scn.render.image_settings.color_mode = 'RGB'
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print('RENDERED', path)


for vid, v in VENUES.items():
    if ONLY is None or vid in ONLY:
        if not PANELS_ONLY:
            build(vid, v)
        build_panel(vid, v)
