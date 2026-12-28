"""Render the desk animation's scene: the closed case next to a laptop, one frame per case pose.

Run it through Scripts/desk-demo/make.sh. After "--": MOTION.json OUT_DIR [--frames 0,40,...] [--preview]
The camera and lights never move, so the laptop's screen is left blank here and drawn by compose.py, and frames in which
the case lies still are rendered once. Units: 1 = 2 cm, the size Apple's model has in render-closed-case.py.
"""
import bpy
import json
import math
import sys
import time
from pathlib import Path
from mathutils import Matrix, Vector
from bpy_extras.object_utils import world_to_camera_view

arguments = sys.argv[sys.argv.index('--') + 1:]
motion = json.loads(Path(arguments[0]).read_text())
folder = Path(arguments[1])
folder.mkdir(parents=True, exist_ok=True)
preview = '--preview' in arguments
wanted = [int(f) for f in arguments[arguments.index('--frames') + 1].split(',')] if '--frames' in arguments else None

# The case itself: Apple's model, its lid closed and its status light, as render-closed-case.py sets them up.
case_script = Path(__file__).resolve().parent.parent / 'render-closed-case.py'
setup = case_script.read_text().split('# ---------------------------------------------------------------- scene ----')[0]
own_arguments, sys.argv = sys.argv, [sys.argv[0], '--', '--only', 'none']
model = {'__file__': str(case_script), '__name__': 'case'}
exec(compile(setup, str(case_script), 'exec'), model)
sys.argv = own_arguments
model['set_lid'](0)
model['set_led'](1.0)
model['strength'].inputs[1].default_value = 4.0     # the light is small and the desk is brightly lit
for name in ('BLvfImZvTRtJYtd', 'bqtvQbjelRVbbzz'):   # the earbuds can't be seen in the closed case
    for o in [bpy.data.objects[name], *bpy.data.objects[name].children_recursive]:
        o.hide_render = True

scene = bpy.context.scene
METRE = 50.0
CASE_HOME = Vector((9.4, -6.0, 0))
WIDTH, HEIGHT = 1200, 800
MOVING = (700, 535, 1200, 800)      # the pixels the case, its shadow and its reflection stay within


def material(name, color, roughness, metallic=0.0, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*color, 1)
    b.inputs['Roughness'].default_value = roughness
    b.inputs['Metallic'].default_value = metallic
    for key, value in inputs.items():
        b.inputs[key.replace('_', ' ')].default_value = value
    return m


def slab(name, size, radius, mat, parent=None, at=(0, 0, 0), edge=0.04):
    """A box with round corners seen from above and a small soft edge, its bottom at `at`."""
    w, d, h = size
    points = []
    for cx, cy, start in ((w / 2 - radius, d / 2 - radius, 0), (-w / 2 + radius, d / 2 - radius, 90),
                          (-w / 2 + radius, -d / 2 + radius, 180), (w / 2 - radius, -d / 2 + radius, 270)):
        for k in range(13):
            a = math.radians(start + 90 * k / 12)
            points.append((cx + radius * math.cos(a), cy + radius * math.sin(a)))
    n = len(points)
    verts = [(x, y, 0) for x, y in points] + [(x, y, h) for x, y in points]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    o = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(o)
    o.location = at
    o.parent = parent
    if edge:
        bevel = o.modifiers.new('Edge', 'BEVEL')
        bevel.width, bevel.segments, bevel.limit_method, bevel.angle_limit = edge, 3, 'ANGLE', math.radians(50)
        for p in mesh.polygons:
            p.use_smooth = len(p.vertices) == 4
    return o


# ------------------------------------------------------------------ desk and laptop
desk = material('Desk', (0.016, 0.016, 0.0175), 0.62)
bpy.ops.mesh.primitive_plane_add(size=400)
bpy.context.object.data.materials.append(desk)
metal = material('Aluminium', (0.36, 0.36, 0.375), 0.34, 1.0)
well = material('Key well', (0.012, 0.012, 0.013), 0.6)
key = material('Keys', (0.02, 0.02, 0.022), 0.5)
glass = material('Bezel', (0.004, 0.004, 0.004), 0.25)

laptop = bpy.data.objects.new('Laptop', None)
scene.collection.objects.link(laptop)
laptop.location = (-1.6, 1.2, 0)
laptop.rotation_euler = (0, 0, math.radians(5))
W, D = 15.6, 11.05
slab('Base', (W, D, 0.5), 0.62, metal, laptop, (0, 0, 0.08), 0.06)
slab('Well', (13.7, 5.6, 0.012), 0.22, well, laptop, (0, 1.75, 0.575), 0)
slab('Trackpad', (6.6, 3.9, 0.012), 0.28, material('Trackpad', (0.30, 0.30, 0.312), 0.42, 1.0), laptop, (0, -3.35, 0.575), 0.004)
rows = [[1] * 14, [1] * 13 + [1.5], [1.5] + [1] * 13, [1.8] + [1] * 11 + [1.8], [2.35] + [1] * 10 + [2.35],
        [1, 1, 1, 1.25, 5.2, 1.25, 1, 1, 1, 1]]
for r, row in enumerate(rows):
    gap, unit = 0.13, (13.4 - 0.13 * (len(row) - 1)) / sum(row)
    x = -6.7
    for k in row:
        slab('Key', (k * unit, 0.76, 0.05), 0.1, key, laptop, (x + k * unit / 2, 4.05 - r * 0.9, 0.585), 0.015)
        x += k * unit + gap
hinge = bpy.data.objects.new('Hinge', None)
scene.collection.objects.link(hinge)
hinge.parent = laptop
hinge.location = (0, D / 2 - 0.12, 0.5)
hinge.rotation_euler = (math.radians(74), 0, 0)      # the lid stands 106° open
slab('Lid', (W, 10.75, 0.2), 0.62, metal, hinge, (0, 5.4, -0.2), 0.05)
slab('Glass', (W - 0.12, 10.6, 0.012), 0.56, glass, hinge, (0, 5.4, 0.0), 0)
SCREEN_W = 15.0
SCREEN_H = SCREEN_W * motion['screen'][1] / motion['screen'][0]
glow = bpy.data.materials.new('Screen')
glow.use_nodes = True
nodes = glow.node_tree.nodes
nodes.clear()
emission, output = nodes.new('ShaderNodeEmission'), nodes.new('ShaderNodeOutputMaterial')
emission.inputs['Color'].default_value = (0.80, 0.88, 1.0, 1)
emission.inputs['Strength'].default_value = 0.55
glow.node_tree.links.new(emission.outputs[0], output.inputs['Surface'])
screen = slab('Screen', (SCREEN_W, SCREEN_H, 0.004), 0.3, glow, hinge, (0, 5.52, 0.013), 0)

# ------------------------------------------------------------------ the case, lying on its back, front up, lid away
bpy.context.view_layer.update()
roots = [o for o in model['model_roots']]
holder = bpy.data.objects.new('Case', None)
scene.collection.objects.link(holder)
middle = Vector((0, 0, -0.48))
lay = Matrix.Rotation(math.radians(-90), 4, 'X') @ Matrix.Translation(-middle)
for o in roots:
    o.matrix_world = lay @ o.matrix_world
bpy.context.view_layer.update()
shell = []
for root in roots:
    for o in [root, *root.children_recursive]:
        if o.type == 'MESH' and not o.hide_render:
            shell += [o.matrix_world @ v.co for v in o.data.vertices]
step = max(1, len(shell) // 40000)
hull = shell[::step]
low = min(v.z for v in shell)
half = Vector((max(v.x for v in shell), max(v.y for v in shell), 0))
top = max(v.z for v in shell) - low
print('CASE size in cm', [round(2 * c, 2) for c in (2 * half.x, 2 * half.y, top)])
laid = {o: o.matrix_world.copy() for o in roots}


def place(frame):
    """The case at one frame: tipped about the edge it rests on, its lowest point on the desk."""
    at = CASE_HOME + Vector((frame['x'], frame['y'], 0)) * METRE
    axis, angle = frame['axis'], math.radians(frame['angle'])
    pivot = Vector((0, 0, 0))
    if axis == 'x':
        pivot.y = (-half.y if angle > 0 else half.y) * 0.72
    elif axis == 'y':
        pivot.x = (half.x if angle > 0 else -half.x) * 0.72
    turn = Matrix.Translation(pivot) @ Matrix.Rotation(angle, 4, 'Y' if axis == 'y' else 'X') @ Matrix.Translation(-pivot)
    drop = min((turn @ v).z for v in hull)
    pose = Matrix.Translation(at - Vector((0, 0, drop))) @ turn
    for o in roots:
        o.matrix_world = pose @ laid[o]
    bpy.context.view_layer.update()
    return pose


# ------------------------------------------------------------------ light and camera
scene.render.engine = 'CYCLES'
settings = bpy.context.preferences.addons['cycles'].preferences
settings.compute_device_type = 'METAL'
settings.get_devices()
for d in settings.devices:
    d.use = d.type == 'METAL'
scene.cycles.device = 'GPU'
scene.cycles.samples = 24 if preview else 96
scene.cycles.use_denoising = True
scene.cycles.seed = 3
scene.cycles.max_bounces = 6
scene.render.use_persistent_data = True
scene.render.resolution_x, scene.render.resolution_y = WIDTH, HEIGHT
scene.render.resolution_percentage = 60 if preview else 100
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGB'
scene.view_settings.view_transform = 'AgX'
scene.view_settings.look = 'AgX - Medium High Contrast'
scene.view_settings.exposure = 0.3
scene.world = scene.world or bpy.data.worlds.new('World')
scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.02, 0.02, 0.022, 1)


def softbox(name, location, target, power, width, height):
    data = bpy.data.lights.new(name, 'AREA')
    data.energy, data.shape, data.size, data.size_y = power, 'RECTANGLE', width, height
    o = bpy.data.objects.new(name, data)
    scene.collection.objects.link(o)
    o.location = location
    o.rotation_euler = (Vector(target) - o.location).to_track_quat('-Z', 'Y').to_euler()


middle_of_case = CASE_HOME + Vector((1.6, 1.0, 0.5))
softbox('Key', (17, -4, 17), middle_of_case, 1900, 5, 5)
softbox('Fill', (-8, -22, 16), (2, -4, 0), 1300, 10, 8)
softbox('Rim', (9, 13, 11), middle_of_case, 1500, 12, 1.2)

camera = bpy.data.objects.new('CAM_Desk', bpy.data.cameras.new('CAM_Desk'))
scene.collection.objects.link(camera)
camera.location = (8.5, -27, 14)
camera.data.lens = 39
camera.data.shift_y = 0.025
target = Vector((3.55, -1, 3.2))
camera.rotation_euler = (target - camera.location).to_track_quat('-Z', 'Y').to_euler()
scene.camera = camera
bpy.context.view_layer.update()


def project(point):
    p = world_to_camera_view(scene, camera, point)
    return [round(p.x * WIDTH, 2), round((1 - p.y) * HEIGHT, 2)]


corners = [project(screen.matrix_world @ Vector((sx * SCREEN_W / 2, sy * SCREEN_H / 2, 0.004)))
           for sx, sy in ((-1, 1), (1, 1), (1, -1), (-1, -1))]

# ------------------------------------------------------------------ frames
# Where a finger holds the case, drawn by compose.py: its top, or the edge that comes up (shares of its half sizes and height).
touch = {'none': (0, -0.05, 1), 'back': (0, -0.96, 0.62), 'front': (0, 0.8, 0.9), 'right': (-0.9, 0, 0.75), 'left': (0.9, 0, 0.75)}
poses, layout = {}, {'size': [WIDTH, HEIGHT], 'moving': MOVING, 'screen': corners, 'frames': []}
for index, frame in enumerate(motion['frames']):
    name = 'case-%.5f-%.5f-%s-%.2f' % (frame['x'], frame['y'], frame['axis'], frame['angle'])
    pose = place(frame)
    tx, ty, tz = touch[frame['tip']]
    finger = project(pose @ Vector((tx * half.x, ty * half.y, low + top * tz)))
    layout['frames'].append({'image': poses.setdefault(name, 'case-%03d.png' % index), 'touch': finger})
(folder / 'layout.json').write_text(json.dumps(layout))
print('POSES', len(poses), 'of', len(motion['frames']), 'frames; screen', corners)
began = time.time()


def shoot(index, path, samples):
    place(motion['frames'][index])
    scene.cycles.samples = 24 if preview else samples
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


if not (folder / 'desk.png').exists():
    shoot(0, folder / 'desk.png', 256)               # the whole picture once, then only where the case is
scene.render.use_border = True
scene.render.border_min_x, scene.render.border_max_x = MOVING[0] / WIDTH, MOVING[2] / WIDTH
scene.render.border_min_y, scene.render.border_max_y = 1 - MOVING[3] / HEIGHT, 1 - MOVING[1] / HEIGHT
for index in wanted if wanted is not None else range(len(motion['frames'])):
    path = folder / layout['frames'][index]['image']
    if not path.exists():
        shoot(index, path, 128)
print('RENDERED in %.1f s' % (time.time() - began))
