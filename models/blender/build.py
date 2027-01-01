"""Runs in Blender (bin/blender-cars): builds each car, writes the model the garage shows, points.json,
which says where its fire and light come from, and two small pictures of it from straight above for paint.py to work from."""
import importlib
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
import numpy as np

import export as parts
import kit
import passes
import pieces
import points
from model import export, mark_sharp

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets")
PPM, OVER, MARGIN = 88, 4, 16 / 44


def made(car):
    kit.reset()
    car.build()
    bpy.context.view_layer.update()
    for o in kit.parts:
        mark_sharp(o)


args = sys.argv[sys.argv.index("--") + 1:]
work, names = args[0], args[1:]
for name in names:
    t = time.time()
    car = importlib.import_module("cars." + name)
    length, width = car.SIZE
    with open(os.path.join(work, name + "-look"), "w") as f:
        f.write(car.LOOK)
    made(car)
    folder = os.path.join(ROOT, "cars", name)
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
    lamps = passes.lamps(kit.parts, list(kit.MATS), length, width, 1 / (PPM * OVER))
    np.save(os.path.join(work, name + "-lamps.npy"), lamps)
    meshes = parts.build(name)[0]
    points.write(os.path.join(folder, "points.json"), points.of_car(meshes, parts.TURN, parts.LAMPS))
    if hasattr(car, "ENGINE"):  # it comes to pieces in a crash
        bpy.data.objects[name].matrix_world = parts.TURN.inverted()
        for o in meshes:
            if o.get("opens") and getattr(car, "LAMPS_UP", False):
                o.rotation_euler.x = -math.radians(o["opens"])
        bpy.context.view_layer.update()
        pieces.make(os.path.join(work, name), meshes, car.SIZE, car.ENGINE, w, h, PPM, OVER)
    print("MADE", name, "%d corners, %d faces, %.1fs" % (*size, time.time() - t), flush=True)
