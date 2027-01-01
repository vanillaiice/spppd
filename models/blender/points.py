"""Where a car's fire and light come from: the end of each tailpipe and the middle of each lamp, taken from
the parts export.py makes. points.json has them for the game; the .glb files have the pipes' ends as empties."""
import json
import math

import bpy
from mathutils import Vector


def pipe_ends(pieces):
    """The end of each pipe among an exhaust's pieces, in the car's own metres: (where, which way, radius).
    A pipe is a chrome tube with a black one, its hole, poking out of the end."""
    def middle(o):
        return sum((v.co for v in o.data.vertices), Vector()) / len(o.data.vertices)
    chrome = [middle(o) for o in pieces if o["mat"] == "chrome"]
    ends = []
    for o in pieces:
        if o["mat"] != "black":
            continue
        c = middle(o)
        out = (c - min(chrome, key=lambda m: (m - c).length)).normalized()
        far = max((v.co - c).dot(out) for v in o.data.vertices)
        r = max(((v.co - c) - out * (v.co - c).dot(out)).length for v in o.data.vertices)
        ends.append((c + out * far, out, r))
    assert len(ends) == len(chrome), "%d pipes with %d holes" % (len(chrome), len(ends))
    return sorted(ends, key=lambda e: (abs(e[0].y), e[0].y))


def add_ends(part, ends, turn):
    """An empty at each pipe's end, on the exhaust it belongs to. Its nose points the way the fire goes."""
    made = []
    for i, (at, out, r) in enumerate(ends):
        o = bpy.data.objects.new("%s_%d" % (part.name.replace("exhaust", "exhaust_tip"), i + 1), None)
        bpy.context.scene.collection.objects.link(o)
        o.parent, o.location = part, turn @ at - part.location
        o.rotation_mode = "QUATERNION"
        o.rotation_quaternion = (turn.to_3x3() @ out).to_track_quat("-Y", "Z")
        o["radius"] = round(r, 3)
        made.append(o)
    return made


def of_car(meshes, turn, lamps):
    """Everything points.json says. Metres from the car's middle on the floor: forward, left, up."""
    back = turn.inverted()
    # Pop-ups are measured where they shine: open.
    lids = [o for o in meshes if o.get("opens")]
    for o in lids:
        o.rotation_euler.x = -math.radians(o["opens"])
    bpy.context.view_layer.update()
    tidy = lambda v: [round(c, 3) + 0.0 for c in v]
    found = {"exhaust": []}
    ends = [o for o in bpy.context.scene.objects if o.type == "EMPTY" and o.name.startswith("exhaust_tip")]
    for o in sorted(ends, key=lambda o: o.name):
        m = back @ o.matrix_world
        found["exhaust"].append({"name": o.name, "at": tidy(m.translation), "out": tidy(m.to_3x3() @ Vector((0, -1, 0))), "radius": o["radius"]})
    for o in sorted(meshes, key=lambda o: o.name):
        if o.name not in lamps and o.name.rsplit("_", 1)[0] not in lamps:
            continue
        m = back @ o.matrix_world
        pts = [m @ v.co for v in o.data.vertices]
        area = sum(f.area for f in o.data.polygons)
        at = sum((m @ f.center * f.area for f in o.data.polygons), Vector()) / area
        size = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
        found[o.name] = {"at": tidy(at), "size": tidy(size)}
    for o in lids:
        o.rotation_euler.x = 0
    bpy.context.view_layer.update()
    return found


def write(path, found):
    with open(path, "w") as f:
        f.write("{\n" + ",\n".join(" %s: %s" % (json.dumps(k), json.dumps(v)) for k, v in found.items()) + "\n}\n")
