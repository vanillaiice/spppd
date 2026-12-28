"""Runs in Blender (bin/blender-export): the cars as .glb files for other engines. Metres, up is
+y and the nose is +z, as glTF has it. A car is an empty with a body and four wheels under it, each
wheel turning about its own middle. car.glb is the whole model, car-low.glb a light copy,
which a car that's light already goes without. Each file is read back, measured and pictured."""
import importlib
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
from mathutils import Matrix, Vector

import kit
from model import mark_sharp
from paint import COLORS

COLORS = dict(COLORS, paint=(.13, .42, .80), seam=(.05, .05, .07))
# How metallic and how rough; the rest are plain plastic.
GLOSS = {"paint": (0, .32), "glass": (0, .08), "lens": (0, .12), "red": (0, .2), "amber": (0, .2), "chrome": (1, .18),
         "rim": (.7, .35), "helmet": (0, .3), "tyre": (0, .9), "black": (0, .7)}
LOW, LOW_WHEEL = .30, .55
# Decals too coarse to be seen from close by, cut finer here only: the car, axis and material, and
# what decal() is told instead. nose: no further forward than this.
FINER = {("baja_beast", "top", "lens"): dict(grid=.012, far=.5, nose=2.835), ("apex", "top", "glass"): dict(grid=.02, lift=.012)}
LIGHT = 5000  # triangles: fewer, and there is nothing to spare
TURN = Matrix.Rotation(-math.pi / 2, 4, "Z")  # the exporter makes Blender's -y the front


def linear(c):
    return tuple(v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in c)


def materials(colors=COLORS, gloss=GLOSS, solid=True):
    """solid: nothing is a bare sheet, so no face needs a back."""
    for name in kit.MATS:
        m = bpy.data.materials[name]
        m.use_nodes = True
        m.use_backface_culling = solid
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        c = (*linear(colors[name]), 1)
        b.inputs["Base Color"].default_value = m.diffuse_color = c
        b.inputs["Metallic"].default_value, b.inputs["Roughness"].default_value = gloss.get(name, (0, .55))


def join(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    o = objects[0]
    o.name = o.data.name = name
    return o


def build(name):
    """The root of the car, its body and wheels under it."""
    car = importlib.import_module("cars." + name)
    kit.reset()
    plain = kit.decal

    def finer(poly, axis, mat, **k):
        k.update(FINER.get((name, axis, mat), {}))
        nose = k.pop("nose", 99)
        return plain([(min(a, nose), b) for a, b in poly], axis, mat, **k)
    kit.decal = finer
    try:
        car.build()
    finally:
        kit.decal = plain
    materials()
    for o in kit.parts:
        mark_sharp(o)
        for k in list(o.keys()):
            if k not in ("wheel", "mat"):
                del o[k]
    # A wheel's pieces sit round its tyre. Which tyre is nearest says whose they are.
    turning = [o for o in kit.parts if o["wheel"]]
    middle = lambda o: sum((Vector(c) for c in o.bound_box), Vector()) / 8
    hubs = {}
    for o in turning:
        if o["mat"] == "tyre":
            c = middle(o)
            hubs[("front" if c.x > 0 else "rear") + "_" + ("left" if c.y > 0 else "right")] = c
    assert len(hubs) == 4, hubs
    groups = {k: [] for k in hubs}
    for o in turning:
        groups[min(hubs, key=lambda k: (hubs[k] - middle(o)).length)].append(o)
    body = join([o for o in kit.parts if not o["wheel"]], "body")
    made = [(body, Vector())] + [(join(v, "wheel_" + k), hubs[k]) for k, v in groups.items()]
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    for o, at in made:
        for k in list(o.keys()):
            del o[k]
        o.data.transform(TURN @ Matrix.Translation(-at))
        o.location = TURN @ at
        o.parent = root
    return [o for o, _ in made]


def lighten(o):
    """Fewer triangles. Wheels keep more of theirs, or they stop being round."""
    kit.modify(o, "DECIMATE", decimate_type="COLLAPSE", ratio=LOW_WHEEL if o.name.startswith("wheel") else LOW, use_collapse_triangulate=True)
    kit.apply(o)


def triangles(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)


def write(path):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
                              export_animations=False, export_cameras=False, export_lights=False, export_extras=False)


# Reading them back ----------------------------------------------------------------------
def load(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    bpy.context.view_layer.update()
    return [o for o in bpy.data.objects if o.type == "MESH"]


def check(name, path, size):
    meshes = load(path)
    named = {o.name for o in meshes}
    want = {"body", "wheel_front_left", "wheel_front_right", "wheel_rear_left", "wheel_rear_right"}
    pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    lo, hi = [Vector([f(p[i] for p in pts) for i in range(3)]) for f in (min, max)]
    d = hi - lo
    bad = [] if named == want else ["parts %s" % sorted(named)]
    if abs(d.y - size[0]) > .12 or not -.05 < d.x - size[1] < .50:  # mirrors stick out
        bad.append("size, wanted %.2f x %.2f" % size)
    if abs(lo.z) > .02:
        bad.append("floor at %.3f" % lo.z)
    for o in meshes:
        if o.name.startswith("wheel"):
            p = o.matrix_world.translation
            c = sum((o.matrix_world @ Vector(c) for c in o.bound_box), Vector()) / 8
            if abs(p.y - c.y) > .01 or abs(p.z - c.z) > .01:
                bad.append(o.name + " off its hub")
            if ("front" in o.name) != (p.y < 0) or ("left" in o.name) != (p.x > 0):
                bad.append(o.name + " in the wrong corner")
    print("MADE %s: %d triangles, %.2f long %.2f wide %.2f high, %d materials, %d kB, %s" % (
        os.path.basename(path), sum(triangles(o) for o in meshes), d.y, d.x, d.z,
        len({m.name for o in meshes for m in o.data.materials}), os.path.getsize(path) // 1024,
        "; ".join(bad) or "OK"), flush=True)


def pictures(path, out, size=None, middle=.55, views=("front", "rear", "side")):
    """As another engine would draw it: back faces missing, one sun, a plain floor. size: how many
    metres have to fit, or None for a car."""
    s = bpy.context.scene
    for m in bpy.data.materials:
        if not m.use_nodes or not m.use_backface_culling:
            continue
        n, l = m.node_tree.nodes, m.node_tree.links
        end = next(x for x in n if x.type == "OUTPUT_MATERIAL")
        shader = end.inputs[0].links[0].from_socket
        geo, clear, mix = n.new("ShaderNodeNewGeometry"), n.new("ShaderNodeBsdfTransparent"), n.new("ShaderNodeMixShader")
        l.new(geo.outputs["Backfacing"], mix.inputs[0])
        l.new(shader, mix.inputs[1])
        l.new(clear.outputs[0], mix.inputs[2])
        l.new(mix.outputs[0], end.inputs[0])
    s.render.engine = "CYCLES"
    s.cycles.device, s.cycles.samples, s.cycles.use_denoising = "CPU", 10, False
    s.cycles.max_bounces = 2
    s.cycles.transparent_max_bounces = 16
    s.render.threads_mode, s.render.threads = "FIXED", 4
    s.render.resolution_x, s.render.resolution_y = 640, 400
    s.view_settings.view_transform = "Standard"
    s.world = bpy.data.worlds.new("w")
    s.world.use_nodes = True
    s.world.node_tree.nodes["Background"].inputs[0].default_value = (.62, .70, .82, 1)
    s.world.node_tree.nodes["Background"].inputs[1].default_value = .8
    light = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    light.data.energy, light.data.angle = 3, .05
    light.rotation_euler = (math.radians(40), math.radians(25), 0)
    floor = bpy.data.objects.new("floor", bpy.data.meshes.new("floor"))
    floor.data.from_pydata([(-300, -300, 0), (300, -300, 0), (300, 300, 0), (-300, 300, 0)], [], [(0, 1, 2, 3)])
    grey = bpy.data.materials.new("floor")
    grey.use_nodes = True
    next(x for x in grey.node_tree.nodes if x.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.18, .18, .19, 1)
    floor.data.materials.append(grey)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    for o in (light, floor, cam):
        s.collection.objects.link(o)
    s.camera, cam.data.lens = cam, 50
    cam.data.clip_end = 1000
    for view, at in (("front", (4.6, -6.2, 2.0)), ("rear", (-4.6, 6.2, 2.4)), ("side", (8.0, 0, 1.0))):
        if view not in views:
            continue
        if size:
            at = tuple(k * size / 4.4 for k in at)
        cam.location = at
        cam.rotation_euler = (Vector((0, 0, middle)) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
        s.render.filepath = "%s-%s.png" % (out, view)
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    folder, shots, names = args[0], args[1], args[2:]
    os.makedirs(folder, exist_ok=True)
    for name in names:
        t = time.time()
        size = importlib.import_module("cars." + name).SIZE
        meshes = build(name)
        whole, low = [os.path.join(folder, name + end + ".glb") for end in ("", "-low")]
        write(whole)
        made = [whole]
        if sum(triangles(o) for o in meshes) > LIGHT:
            for o in meshes:
                lighten(o)
            write(low)
            made.append(low)
        for path in made:
            check(name, path, size)
            pictures(path, os.path.join(shots, os.path.basename(path)[:-4]))
        print("MADE", name, "%.1fs" % (time.time() - t), flush=True)
