"""What a crash can knock off a car, for paint.py to ink: the car with every piece off, and each piece alone,
as it sits on the car and lying flat with its outside up. Made from the parts export.py takes the car apart into."""
import json
import math

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import kit
import passes

# A piece, and the parts that go with it. What's in none of these stays on the body.
KINDS = {"bumper_front": ("splitter",), "bumper_rear": ("diffuser", "tail_light"), "bonnet": (), "boot": ("tailgate",),
         "wing": (), "wing_front": (), "mirror": (), "exhaust": (), "headlight": ("popup",), "door": (), "door_front": (), "door_rear": (), "spare": ()}
SMALL = ("turn_front", "turn_rear", "reverse", "fog", "marker", "tail_light", "brake_light", "headlight")
PAD = 2  # pixels clear round a piece


def split(name):
    """A part's name and its side: "door_left" is ("door", "_left")."""
    for side in ("_left", "_right"):
        if name.endswith(side):
            return name[:-len(side)], side
    return name, ""


def bounds(objects):
    pts = [o.matrix_world @ v.co for o in objects for v in o.data.vertices]
    return [Vector([f(p[i] for p in pts) for i in range(3)]) for f in (min, max)]


def cut_end(body, x, front):
    """Takes the end of the body past x off it, as an object of its own."""
    end = body.copy()
    end.data = body.data.copy()
    bpy.context.scene.collection.objects.link(end)
    at = body.matrix_world.inverted() @ Vector((x, 0, 0))
    way = (body.matrix_world.inverted().to_3x3() @ Vector((1, 0, 0))).normalized()
    for o, keep in ((body, not front), (end, front)):
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces], plane_co=at, plane_no=way, clear_inner=keep, clear_outer=not keep)
        bm.to_mesh(o.data)
        bm.free()
    return end


def groups(meshes):
    """{piece: its objects}, and what's left on the body."""
    body = next(o for o in meshes if o.name == "body")
    pieces, loose = {}, []
    for o in meshes:
        if o.name == "body" or o.name.startswith("wheel"):
            continue
        name, side = split(o.name)
        kind = next((k for k, with_it in KINDS.items() if name == k or name in with_it), None)
        if name in SMALL:
            loose.append(o)
        elif kind:
            pieces.setdefault(kind + side, []).append(o)
        else:
            pieces.setdefault("body", []).append(o)
    # Seen from above a bumper hides under the nose, so it takes the tip of the car past the bonnet or boot with it.
    cuts, (tail, nose) = {}, bounds([body])
    for front in (True, False):
        name = "bumper_front" if front else "bumper_rear"
        lid = pieces.get("bonnet" if front else "boot")
        if name not in pieces:
            continue
        low, high = bounds(lid) if lid else (tail, nose)
        x = cuts[name] = min(high.x, nose.x - .16) if front else max(low.x - .10, tail.x + .22)
        for o in [o for o in loose if o.name != "brake_light" and (sum(bounds([o]), Vector()) / 2).x * (1 if front else -1) > abs(x)]:
            loose.remove(o)
            pieces[name].append(o)
        pieces[name].append(cut_end(body, x, front))
    for o in loose:  # a small lamp goes with what it's set in; a headlight is a piece itself
        name, side = split(o.name)
        if name == "headlight":
            pieces.setdefault("headlight" + side, []).append(o)
            continue
        c = sum(bounds([o]), Vector()) / 2
        near = {}
        for k, v in {**pieces, "body": [body]}.items():
            for p in v:
                hit = BVHTree.FromObject(p, bpy.context.evaluated_depsgraph_get()).find_nearest(p.matrix_world.inverted() @ c)
                near[k] = min(near.get(k, 9), hit[3] if hit[3] is not None else 9)
        pieces.setdefault(min(near, key=near.get), []).append(o)
    return pieces, [body, *pieces.pop("body", [])], cuts


def lay_flat(name):
    """How a piece turns to lie with its outside up."""
    kind, side = split(name)
    if kind.startswith("door"):
        return Matrix.Rotation(math.radians(90 if side == "_left" else -90), 4, "X")
    if kind.startswith("bumper"):
        return Matrix.Rotation(math.radians(-90 if kind == "bumper_front" else 90), 4, "Y")
    return Matrix.Identity(4)


def insides(pieces, cuts, engine):
    """What shows once the panels are off: an engine, a spare wheel, and the beam and radiator behind a bumper."""
    made = len(kit.parts)
    for front in (True, False):
        s = 1 if front else -1
        lid = pieces.get("bonnet" if front else "boot")
        end = pieces.get("bumper_front" if front else "bumper_rear")
        if lid:
            low, high = bounds(lid)
            x, long, wide, z = (low.x + high.x) / 2, high.x - low.x, high.y - low.y, high.z - .02
            if engine == ("front" if front else "rear"):
                a, b = min(long * .38, .42), min(wide * .30, .30)
                kit.box(x - a, x + a, -b, b, z - .25, z, "alloy", edge=.02)
                for y in (-b * .62, b * .62):  # the covers, and what feeds them
                    kit.box(x - a * .9, x + a * .9, y - b * .24, y + b * .24, z, z + .03, "crimson", edge=.01)
                for i in range(4):
                    px = x + (i - 1.5) * a * .45
                    kit.tube([(px, -b * .4, z + .02), (px, b * .4, z + .02)], .022, "chrome", 8)
                kit.box(x - a, x - a * .55, wide * .34, wide * .44, z - .1, z, "trim", edge=.01)
            elif long > .7:
                r = min(long, wide) * .32
                kit.tube([(x, 0, z - .1), (x, 0, z)], r, "tyre", 28)
                kit.tube([(x, 0, z), (x, 0, z + .01)], r * .62, "alloy", 24)
                kit.tube([(x, 0, z + .01), (x, 0, z + .02)], r * .2, "black", 12)
        if end:
            low, high = bounds(end)
            tip, half = high.x if front else low.x, high.y
            back = cuts["bumper_front" if front else "bumper_rear"]
            beam = back + s * min(.15, abs(tip - back) * .7)
            for y in (-half * .5, half * .5):
                kit.box(min(back - s * .1, beam), max(back - s * .1, beam), y - .045, y + .045, .36, .46, "alloy", edge=.01)
            kit.box(beam - .045, beam + .045, -half * .78, half * .78, .36, .48, "chrome", edge=.015)
            if front:
                kit.box(min(back, back + s * .07), max(back, back + s * .07), -half * .42, half * .42, .2, .42, "trim", edge=.01)
    return kit.parts[made:]


def picture(path, objects, everything, w, h, ppm, over, at=(0, 0), turn=None):
    """The form and ao pictures of these alone, w by h final pixels with `at` in the middle."""
    move = Matrix.Translation((-at[0], -at[1], 0)) @ (turn or Matrix.Identity(4))
    kept = {o: o.matrix_world.copy() for o in objects}
    for o in everything:
        o.hide_render = o not in kept
    for o, m in kept.items():
        o.matrix_world = move @ m
    for kind, scale, samples in (("form", over, 1), ("ao", over // 2, 8)):
        passes.shade(kit.MATS, kind)
        passes.scene(w * scale, h * scale, w / ppm, samples)
        passes.grab(path + "-" + kind)
    for o, m in kept.items():
        o.matrix_world = m
    bpy.context.view_layer.update()


def make(path, meshes, size, engine, w, h, ppm, over):
    """meshes: export.build's, turned back to face +x."""
    for o in meshes:  # a pop-up's lamp hangs on its lid, and would move twice
        m = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = m
    bpy.context.view_layer.update()
    pieces, left, cuts = groups(meshes)
    if not pieces:
        return
    left += insides(pieces, cuts, engine)
    bpy.context.view_layer.update()
    everything = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    picture(path + "-base", left, everything, w, h, ppm, over)
    for o in everything:
        o.hide_render = o not in left
    np.save(path + "-base-lamps.npy", passes.lamps(left, list(kit.MATS), *size, 1 / (ppm * over)))
    found = []
    order = sorted(pieces.items(), key=lambda kv: bounds(kv[1])[1].z)  # the lowest first, as they lie over each other
    for i, (name, objects) in enumerate(order):
        entry = {"name": name}
        for view, turn in (("on", None), ("off", lay_flat(name))):
            if turn:
                kept = [(o, o.matrix_world.copy()) for o in objects]
                for o, m in kept:
                    o.matrix_world = turn @ m
            bpy.context.view_layer.update()
            low, high = bounds(objects)
            # Whole pixels of the car's own picture, so a piece on the car lies right over it.
            x0, x1 = math.floor(w / 2 + low.x * ppm) - PAD, math.ceil(w / 2 + high.x * ppm) + PAD
            y0, y1 = math.floor(h / 2 - high.y * ppm) - PAD, math.ceil(h / 2 - low.y * ppm) + PAD
            mid = (((x0 + x1) / 2 - w / 2) / ppm, (h / 2 - (y0 + y1) / 2) / ppm)
            picture("%s-%d-%s" % (path, i, view), objects, everything, x1 - x0, y1 - y0, ppm, over, mid)
            if view == "on":
                entry["at"] = [x0, y0]  # on the car's picture
            if turn:
                for o, m in kept:
                    o.matrix_world = m
        entry["turns"] = lay_flat(name) != Matrix.Identity(4)
        found.append(entry)
    with open(path + "-pieces.json", "w") as f:
        json.dump({"pieces": found}, f)
