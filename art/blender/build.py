"""Runs in Blender (bin/blender-cars): builds each car, writes the model the garage shows,
and two small pictures of it from straight above for paint.py to work from."""
import importlib
import math
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy

import kit
import passes

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PPM, OVER, MARGIN = 88, 4, 16 / 44


def mark_sharp(o, angle=38):
    me = o.data
    if not any(p.use_smooth for p in me.polygons):
        return
    faces = {}
    for p in me.polygons:
        for k in p.edge_keys:
            faces.setdefault(k, []).append(p)
    for e in me.edges:
        f = faces.get(e.key, [])
        e.use_edge_sharp = len(f) == 2 and f[0].normal.angle(f[1].normal, 0) > math.radians(angle)


def export(path):
    """The model: 'SPM1', counts, then each corner as mm, a normal and its colour's number,
    then three corners a face."""
    seen, verts, index = {}, [], []
    for o in kit.parts:
        me = o.data
        names = [m.name for m in me.materials]
        me.calc_loop_triangles()
        normals = me.corner_normals
        for t in me.loop_triangles:
            mat = kit.MATS.index(names[min(t.material_index, len(names) - 1)])
            for li in t.loops:
                co, n = me.vertices[me.loops[li].vertex_index].co, normals[li].vector
                key = (*[round(c * 1000) for c in co], *[max(-127, min(127, round(c * 127))) for c in n], mat)
                if key not in seen:
                    seen[key] = len(verts)
                    verts.append(key)
                index.append(seen[key])
    assert len(verts) < 65536, "too many corners"
    with open(path, "wb") as f:
        f.write(b"SPM1" + struct.pack("<HI", len(verts), len(index)))
        for v in verts:
            f.write(struct.pack("<hhhbbbB", *v))
        f.write(struct.pack("<%dH" % len(index), *index))
    return len(verts), len(index) // 3


args = sys.argv[sys.argv.index("--") + 1:]
work, names = args[0], args[1:]
for name in names:
    t = time.time()
    car = importlib.import_module("cars." + name)
    length, width = car.SIZE
    with open(os.path.join(work, name + "-look"), "w") as f:
        f.write(car.LOOK)
    kit.reset()
    car.build()
    bpy.context.view_layer.update()
    for o in kit.parts:
        mark_sharp(o)
    folder = os.path.join(ROOT, "assets", "cars", name)
    os.makedirs(folder, exist_ok=True)
    size = export(os.path.join(folder, "model.bin"))
    for o in kit.parts:
        o.hide_render = o["wheel"]
    w, h = [int(math.floor((d + 2 * MARGIN) * PPM + 1e-6)) for d in (length, width)]
    passes.shade(kit.MATS, "form")
    passes.scene(w * OVER, h * OVER, w / PPM, 1)
    passes.grab(os.path.join(work, name + "-form"))
    passes.shade(kit.MATS, "ao")
    passes.scene(w * OVER // 2, h * OVER // 2, w / PPM, 12)
    passes.grab(os.path.join(work, name + "-ao"))
    print("MADE", name, "%d corners, %d faces, %.1fs" % (*size, time.time() - t), flush=True)
