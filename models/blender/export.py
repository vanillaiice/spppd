"""Runs in Blender (bin/blender-export): the cars as .glb files for other engines. Metres, up is
+y and the nose is +z, as glTF has it. A car is an empty with a body and four wheels under it, and
whatever can break off it: wing, mirrors, lamps, exhausts... (kit.label), each turning about its own
middle. car.glb is the whole model, car-low.glb a light copy, which a car that's light already goes
without, and car-collision.glb a few simple solids round it. Each is read back, measured and, with
$SHOTS, pictured."""
import importlib
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import kit
import points
from model import mark_sharp
from paint import COLORS

COLORS = dict(COLORS, paint=(.13, .42, .80), seam=(.05, .05, .07))
# How metallic and how rough; the rest are plain plastic.
GLOSS = {"paint": (0, .32), "glass": (0, .08), "lens": (0, .12), "red": (0, .2), "amber": (0, .2), "chrome": (1, .18),
         "rim": (.7, .35), "alloy": (.3, .45), "gold": (.5, .35), "helmet": (0, .3), "tyre": (0, .9), "black": (0, .7)}
LOW, LOW_WHEEL = .30, .55
# Decals too coarse to be seen from close by, cut finer here only: the car, axis and material, and
# what decal() is told instead. nose: no further forward than this.
FINER = {("baja_beast", "top", "lens"): dict(grid=.012, far=.5, nose=2.835), ("apex", "top", "glass"): dict(grid=.02, lift=.012)}
LAMPS = {"headlight", "tail_light", "brake_light", "turn_front", "turn_rear", "reverse", "fog", "marker", "lights_grille", "lights_roof"}
SIDED = {"mirror", "exhaust", "headlight", "tail_light", "turn_front", "turn_rear", "reverse", "fog", "marker", "popup",
         "door", "door_front", "door_rear"}  # one each side is two parts
PARTS = SIDED | {"wing", "wing_front", "splitter", "diffuser", "bumper_front", "bumper_rear", "radiator", "spare", "rack",
                 "snorkel", "driver", "lights_grille", "lights_roof", "brake_light", "bonnet", "boot", "tailgate"}
CORNERS = 48  # in a collision solid, at most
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


def center(o):
    return sum((Vector(c) for c in o.bound_box), Vector()) / 8


def part(o):
    """Which part of the car a piece is, or "body"."""
    c = center(o)
    name = o["label"]
    if not name and o["mat"] in ("lens", "red", "amber") and abs(c.x) > 1:
        front = c.x > 0
        name = {"amber": "turn_front" if front else "turn_rear", "lens": "headlight" if front else "reverse",
                "red": "" if front else "tail_light"}[o["mat"]]
    if not name:
        return "body"
    assert name in PARTS, name
    if name in SIDED and abs(c.y) > .12:
        name += "_left" if c.y > 0 else "_right"
    return name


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


def build(name, collision=False):
    """The root of the car, its body and wheels under it."""
    car = importlib.import_module("cars." + name)
    kit.reset()
    plain = kit.decal

    def finer(poly, axis, mat, **k):
        k.update(FINER.get((name, axis, mat), {}))
        nose = k.pop("nose", 99)
        return plain([(min(a, nose), b) for a, b in poly], axis, mat, **k)
    kit.decal, kit.apart = finer, True
    try:
        car.build()
    finally:
        kit.decal, kit.apart = plain, False
    materials()
    for o in kit.parts:
        mark_sharp(o)
        for k in list(o.keys()):
            if k not in ("wheel", "mat", "label", "decal", "hull", "hinge", "angle", "lit"):
                del o[k]
    # A wheel's pieces sit round its tyre. Which tyre is nearest says whose they are.
    faults = flaws() if kit.solids else []
    turning = [o for o in kit.parts if o["wheel"]]
    hubs = {}
    for o in turning:
        if o["mat"] == "tyre":
            c = center(o)
            hubs[("front" if c.x > 0 else "rear") + "_" + ("left" if c.y > 0 else "right")] = c
    assert len(hubs) == 4, hubs
    groups = {k: [] for k in hubs}
    for o in turning:
        groups[min(hubs, key=lambda k: (hubs[k] - center(o)).length)].append(o)
    solids = hulls([o for o in kit.parts if not o["wheel"] and not o["decal"]]) if collision else []
    loose = {}
    for o in kit.parts:
        if not o["wheel"]:
            loose.setdefault(part(o), []).append(o)
    made = [(join(loose.pop("body"), "body"), Vector())]
    opens, ends = {}, {}
    for k, v in sorted(loose.items()):
        hinge = next((Vector(o["hinge"]) for o in v if o.get("hinge")), None)
        angle = next((o["angle"] for o in v if o.get("angle")), None)
        if k.startswith("exhaust"):
            ends[k] = points.pipe_ends(v)
        o = join(v, k)
        made.append((o, hinge or center(o)))
        if angle:
            opens[k] = angle
    made += [(join(v, "wheel_" + k), hubs[k]) for k, v in groups.items()]
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    for o, at in made:
        for k in list(o.keys()):
            del o[k]
        o.data.transform(TURN @ Matrix.Translation(-at))
        o.location = TURN @ at
        o.parent = root
    by = {o.name: o for o, _ in made}
    for k, v in ends.items():
        points.add_ends(by[k], v, TURN)
    for k, angle in opens.items():  # a pop-up carries its lamp, and says how far it opens
        lamp = by[k.replace("popup", "headlight")]
        by[k]["opens"] = angle
        lamp.location -= by[k].location
        lamp.parent = by[k]
    for o in solids:
        o.data.transform(TURN)
    if faults:
        print("MADE %s: %s" % (name, "; ".join(faults)), flush=True)
    return [o for o, _ in made], solids


def flaws():
    """What's wrong with a car cut into panels: a hole in a part, a decal in shreds, something in mid air."""
    bad, trees = list(kit.faults), []
    for o in kit.parts:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bm.verts.ensure_lookup_table()
        if o.get("lit"):
            n = sum(len(e.link_faces) < 2 for e in bm.edges)
            if n:
                at = next(e for e in bm.edges if len(e.link_faces) < 2).verts[0].co
                bad.append("%s has %d open edges, one at %.3f %.3f %.3f" % (o.name, n, *at))
        elif o["decal"]:
            left, n = set(bm.verts), 0
            while left:
                n, todo = n + 1, [left.pop()]
                while todo:
                    for e in todo.pop().link_edges:
                        for v in e.verts:
                            if v in left:
                                left.remove(v)
                                todo.append(v)
            if n > 1:
                bad.append("a %s decal on %s is in %d pieces" % (o["mat"], o["label"] or "body", n))
        trees.append((o, BVHTree.FromBMesh(bm)))
        bm.free()
    # From the skin outwards, whatever touches something held is held too.
    held = [k for k in trees if k[0].get("lit") or k[0]["wheel"]]
    loose = [k for k in trees if k not in held and not k[0]["decal"]]
    touches = lambda a, b: a[1].overlap(b[1]) or any((b[1].find_nearest(v.co)[3] or 0) < .004 for v in a[0].data.vertices)
    found = True
    while found and loose:
        found = [k for k in loose if any(touches(k, h) for h in held)]
        held += found
        loose = [k for k in loose if k not in found]
    return bad + ["%s (%s) in mid air at %.2f %.2f %.2f" % (o["label"] or o.name, o["mat"], *center(o)) for o, _ in loose]


def hulls(pieces):
    """A solid for each shell and one for the cabin, for a game to bump into. The chassis takes in whatever
    is big and stays on, such as a truck's bed. Wings and the like aren't in it."""
    points = {}
    shells = 0
    for kind, at in kit.solids:
        points.setdefault(kind, []).extend(at)
        shells += kind == "chassis"
    for o in pieces:
        kind = o.get("hull")
        if o["label"] or o.get("lit") or not (kind or (o.dimensions.x > 1 and o.dimensions.z > .3)):
            continue
        if kind == "chassis":
            shells += 1
            kind = "chassis" if shells == 1 else "chassis_%d" % shells
        points.setdefault(kind or "chassis", []).extend(v.co.copy() for v in o.data.vertices)
    made = []
    ways = []
    for i in range(CORNERS):  # evenly round a ball
        up, turn = 1 - (2 * i + 1) / CORNERS, i * math.pi * (3 - 5 ** .5)
        ways.append(Vector((math.sqrt(1 - up * up) * math.cos(turn), math.sqrt(1 - up * up) * math.sin(turn), up)))
    for name, at in points.items():
        bm = bmesh.new()
        for p in {tuple(max(at, key=way.dot)) for way in ways}:  # the furthest point each way
            bm.verts.new(p)
        bmesh.ops.convex_hull(bm, input=bm.verts)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        # Godot makes a node with this ending a collision shape when it imports the file.
        o = bpy.data.objects.new(name + "-convcolonly", me)
        bpy.context.scene.collection.objects.link(o)
        made.append(o)
    return made


def lighten(o):
    """Fewer triangles. Wheels keep more of theirs, or they stop being round."""
    kit.modify(o, "DECIMATE", decimate_type="COLLAPSE", ratio=LOW_WHEEL if o.name.startswith("wheel") else LOW, use_collapse_triangulate=True)
    kit.apply(o)
    if o.data.has_custom_normals:  # thinned, a panel's own would take in some of its edge's
        o.data.attributes.remove(o.data.attributes["custom_normal"])
        o.data.set_sharp_from_angle(angle=math.radians(38))


def triangles(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)


def write(path, only=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in only or [o for o in bpy.data.objects if not o.name.endswith("colonly")]:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_yup=True, export_apply=True,
                              export_animations=False, export_cameras=False, export_lights=False, export_extras=True)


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
    known = lambda n: n in PARTS or n.rsplit("_", 1)[0] in SIDED
    bad = [] if want <= named and all(map(known, named - want)) else ["parts %s" % sorted(named)]
    if abs(d.y - size[0]) > .16 or not -.05 < d.x - size[1] < .50:  # mirrors stick out
        bad.append("size, wanted %.2f x %.2f" % size)
    if abs(lo.z) > .02:
        bad.append("floor at %.3f" % lo.z)
    tips = [o for o in bpy.data.objects if o.name.startswith("exhaust_tip")]
    for o in meshes:
        if o.name.startswith("exhaust"):  # +y is the back here
            mine, end = [t for t in tips if t.parent == o], max((o.matrix_world @ v.co).y for v in o.data.vertices)
            if not mine or any(abs(t.matrix_world.translation.y - end) > .02 for t in mine):
                bad.append(o.name + "'s tips aren't at its end")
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
        meshes, solids = build(name, True)
        whole, low = [os.path.join(folder, name + end + ".glb") for end in ("", "-low")]
        write(whole)
        write(os.path.join(folder, name + "-collision.glb"), solids)
        print("MADE %s: %s. Collision: %s" % (name, " ".join(sorted(o.name for o in meshes if not o.name.startswith("wheel_"))),
              ", ".join("%s %d corners" % (o.name.split("-")[0], len(o.data.vertices)) for o in solids)), flush=True)
        made = [whole]
        if sum(triangles(o) for o in meshes) > LIGHT:
            for o in meshes:
                if triangles(o) > 200:  # a wing is a few flat blades already
                    lighten(o)
            write(low)
            made.append(low)
        for path in made:
            check(name, path, size)
            if shots != "-":
                pictures(path, os.path.join(shots, os.path.basename(path)[:-4]))
        print("MADE", name, "%.1fs" % (time.time() - t), flush=True)
