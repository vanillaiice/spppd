"""Runs in Blender (bin/blender-cars): builds each car, writes the model the garage shows,
and two small pictures of it from straight above for paint.py to work from."""
import importlib
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy

import kit
import passes
from model import export, mark_sharp

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PPM, OVER, MARGIN = 88, 4, 16 / 44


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
