# T002 — SpinRally ball (optional asset). Headless:
#   Blender --background --factory-startup --python tools/blender/ball.py
# Output: assets/blender/ball.blend, godot/assets/models/ball.glb
# UV sphere r = 0.020 m, 22 x 14 (572 tris), white with a faint equator seam, slight emission
# so it never disappears (ART_BIBLE section 4).
import bpy, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_common import *

clean_scene()
bpy.ops.mesh.primitive_uv_sphere_add(segments=22, ring_count=14, radius=0.020, location=(0, 0, 0))
src = bpy.context.active_object
bpy.ops.object.shade_smooth()
m = material('BallWhite', img='ball_seam.jpg', rough=0.35, coat=0.3,
             emission=(1, 1, 1, 1), emission_strength=0.12)
src.data.materials.append(m)
ball = bake_objects('Ball', [src])
for p in ball.data.polygons:
    p.use_smooth = True
print('BALL tris', tri_count(ball), 'dims', [round(d, 4) for d in ball.dimensions])
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(BLEND, 'ball.blend'))
print('GLB', export_glb([ball], 'ball.glb'))
