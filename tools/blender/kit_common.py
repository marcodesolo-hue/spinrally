# Shared helpers for the T002 art-kit scripts (headless Blender 5.2).
# Imported by bat.py, table.py, ball.py, render_kit.py, verify_kit.py.
import bpy, bmesh, math, os
from mathutils import Matrix

ROOT = os.path.expanduser('~/Projects/SpinRally')
TEX = os.path.join(ROOT, 'godot/assets/textures')
MODELS = os.path.join(ROOT, 'godot/assets/models')
BLEND = os.path.join(ROOT, 'assets/blender')
INSPECT = os.path.join(ROOT, 'docs/inspection/T002')
for d in (TEX, MODELS, BLEND, INSPECT):
    os.makedirs(d, exist_ok=True)


def srgb(h):
    """'#rrggbb' -> linear RGBA tuple for Blender colour sockets."""
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    lin = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return (*lin, 1.0)


def clean_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras,
                 bpy.data.lights, bpy.data.node_groups):
        for b in list(coll):
            coll.remove(b)


def load_img(name, non_color=False):
    path = os.path.join(TEX, name)
    img = bpy.data.images.load(path, check_existing=True)
    if non_color:
        img.colorspace_settings.name = 'Non-Color'
    return img


def material(name, color=(0.8, 0.8, 0.8, 1), rough=0.5, metal=0.0, img=None, normal=None,
             nstrength=0.4, rough_img=None, coat=0.0, coat_rough=0.05, emission=None,
             emission_strength=0.0, alpha_img=False, uv_scale=None):
    """Principled material built only from nodes the glTF exporter understands."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = True       # closed meshes: export doubleSided = false
    nt = m.node_tree
    b = nt.nodes['Principled BSDF']
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Base Color'].default_value = color
    if 'Coat Weight' in b.inputs:
        b.inputs['Coat Weight'].default_value = coat
        b.inputs['Coat Roughness'].default_value = coat_rough

    def tex(image_name, non_color=False):
        t = nt.nodes.new('ShaderNodeTexImage')
        t.image = load_img(image_name, non_color)
        if uv_scale:
            mp = nt.nodes.new('ShaderNodeMapping')
            mp.inputs['Scale'].default_value = (uv_scale[0], uv_scale[1], 1)
            uvn = nt.nodes.new('ShaderNodeUVMap')
            nt.links.new(uvn.outputs['UV'], mp.inputs['Vector'])
            nt.links.new(mp.outputs['Vector'], t.inputs['Vector'])
        return t

    if img:
        t = tex(img)
        nt.links.new(t.outputs['Color'], b.inputs['Base Color'])
        if alpha_img:
            nt.links.new(t.outputs['Alpha'], b.inputs['Alpha'])
            m.surface_render_method = 'BLENDED'
    if rough_img:
        t = tex(rough_img, True)
        nt.links.new(t.outputs['Color'], b.inputs['Roughness'])
    if normal:
        t = tex(normal, True)
        nm = nt.nodes.new('ShaderNodeNormalMap')
        nm.inputs['Strength'].default_value = nstrength
        nt.links.new(t.outputs['Color'], nm.inputs['Color'])
        nt.links.new(nm.outputs['Normal'], b.inputs['Normal'])
    if emission:
        b.inputs['Emission Color'].default_value = emission
        b.inputs['Emission Strength'].default_value = emission_strength
    return m


def bake_objects(name, objects, rotate_x=0.0):
    """Evaluate modifiers, merge objects into one mesh object at identity transform."""
    dg = bpy.context.evaluated_depsgraph_get()
    all_mats = []
    bm_all = bmesh.new()
    for ob in objects:
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
        me.transform(ob.matrix_world)
        remap = []
        for mt in me.materials:
            if mt not in all_mats:
                all_mats.append(mt)
            remap.append(all_mats.index(mt))
        for p in me.polygons:
            p.material_index = remap[p.material_index] if remap else 0
        bm_all.from_mesh(me)
        bpy.data.meshes.remove(me)
    for ob in objects:
        bpy.data.objects.remove(ob, do_unlink=True)
    # triangulate here (beauty) so the exporter can compute tangents for normal maps
    bmesh.ops.triangulate(bm_all, faces=bm_all.faces[:], quad_method='BEAUTY', ngon_method='BEAUTY')
    me = bpy.data.meshes.new(name)
    bm_all.to_mesh(me)
    bm_all.free()
    for mt in all_mats:
        me.materials.append(mt)
    if rotate_x:
        me.transform(Matrix.Rotation(rotate_x, 4, 'X'))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def export_glb(objects, filename):
    path = os.path.join(MODELS, filename)
    bpy.ops.object.select_all(action='DESELECT')
    for o in objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
                              export_apply=True, export_yup=True, export_image_format='AUTO',
                              export_tangents=True)
    return path
