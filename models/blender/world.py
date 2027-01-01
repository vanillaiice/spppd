"""Runs in Blender (bin/blender-world): the trees, bushes and rocks beside the road, modelled
in metres and seen from straight above. world_ink.py colours them."""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
from mathutils import Vector, noise

import kit
import passes

kit.MATS[:] = ["leaf", "leaf2", "leaf3", "leaf4", "leaf5", "leaf6", "flower", "wood", "stone", "stone2"]
OVER = 4
R = random.Random(1)


def clump(x, y, z, r, mat="leaf", rough=.10, grain=1.6, squash=.8, detail=4):
    """A ball of leaves, a little lumpy."""
    o = kit.ball(0, 0, 0, 1, mat, detail)
    off = Vector((R.random() * 90, R.random() * 90, R.random() * 90))
    for v in o.data.vertices:
        k = r * (1 + rough * noise.noise(v.co * grain + off) * 2)
        v.co = Vector((x + v.co.x * k, y + v.co.y * k, z + v.co.z * k * squash))
    return o


def ring(n, radius, z, r, turn=0, wobble=.12, **k):
    for i in range(n):
        a = 2 * math.pi * (i + R.uniform(-wobble, wobble)) / n + turn
        d = radius * R.uniform(.92, 1.06)
        clump(d * math.cos(a), d * math.sin(a), z * R.uniform(.95, 1.05), r * R.uniform(.88, 1.1), **k)


def tree(n):
    """A round tree: a skirt of clumps, more over them, and a crown off to one side."""
    ring(n, 2.55, 3.0, 1.65, R.random())
    ring(n - 2, 1.55, 4.5, 1.35, R.random(), mat="leaf2")
    clump(-.25, .25, 5.6, 1.35, "leaf3")


def pine():
    """An umbrella pine: a wide flat roof of small clumps."""
    ring(9, 3.2, 6.0, 1.75, squash=.45, rough=.16)
    ring(5, 1.7, 6.7, 1.65, .3, squash=.45, rough=.16, mat="leaf2")
    clump(-.3, .3, 7.2, 1.5, "leaf3", squash=.45, rough=.16)


def cypress():
    """Tall and thin: a flame of leaves seen on its tip."""
    ring(7, .95, 1.6, .72, rough=.14)
    ring(5, .58, 3.0, .62, .4, rough=.14, mat="leaf2")
    clump(0, 0, 4.4, .52, "leaf3")


def conifer():
    """A spruce: skirts of drooping branches, each with a ridge down it, one side darker."""
    for tier, (radius, n, z) in enumerate(((3.9, 11, 1.6), (3.0, 10, 3.6), (2.1, 8, 5.4), (1.2, 7, 7.0), (.55, 5, 8.2))):
        turn = tier * .37 + R.random()
        verts, faces = [(0, 0, z + radius * .75)], ([], [])
        for i in range(n):
            a, step = turn + 2 * math.pi * i / n, math.pi / n
            tip = radius * R.uniform(.88, 1.04)
            verts += [(tip * math.cos(a), tip * math.sin(a), z - .25),
                      (radius * .58 * math.cos(a + step), radius * .58 * math.sin(a + step), z - .1),
                      (radius * .55 * math.cos(a), radius * .55 * math.sin(a), z + radius * .42)]
        m = 3 * n
        for i in range(n):
            t, v, r, before = 1 + 3 * i, 2 + 3 * i, 3 + 3 * i, 1 + (3 * i - 2) % m
            faces[0].extend([(t, v, r), (r, v, 0)])
            faces[1].extend([(before, t, r), (before, r, 0)])
        for side in (0, 1):
            kit.add(verts, faces[side], kit.MATS[tier + side])


def palm():
    """Eight fronds, folded along the rib, their edges cut into leaves."""
    n = 8
    for i in range(n):
        a = 2 * math.pi * i / n + R.uniform(-.09, .09)
        length, bend = R.uniform(3.1, 3.5), R.uniform(-.25, .25)
        high = 5 + (i % 2) * .35
        steps = 7
        for side, mat in ((1, "leaf"), (-1, "leaf2")):
            verts, faces = [], []
            for k in range(steps + 1):
                t = k / steps
                wide = .74 * math.sin(math.pi * min(1, t * .93 + .07)) ** .7
                d, turn = t * length, a + bend * t
                z = high + 1.3 * t - 2.4 * t * t
                c, s = math.cos(turn), math.sin(turn)
                sweep = d + .30 * wide  # the leaves rake towards the tip
                verts += [(d * c, d * s, z), (sweep * c - side * wide * s, sweep * s + side * wide * c, z - wide * .55),
                          (d * c - side * wide * .74 * s, d * s + side * wide * .74 * c, z - wide * .40)]
            for k in range(steps):
                b, e = 3 * k, 3 * k + 3
                f = [(b, b + 2, e + 2, e), (b + 2, b + 1, e + 2)]
                faces += f if side > 0 else [q[::-1] for q in f]
            o = kit.add(verts, faces, mat)
    kit.ball(0, 0, 5.3, .42, "wood", 2)


def bush(n, radius, r, flowers=0, bloom=.12):
    ring(n, radius, .55, r)
    ring(max(3, n - 3), radius * .5, .95, r * .9, .5, mat="leaf2")
    clump(0, 0, 1.1, r * .9, "leaf3")
    if flowers:
        kit.surface()
        for _ in range(flowers):
            a, d = R.random() * 6.283, (radius + r * .75) * math.sqrt(R.random())
            hit = kit._tree.ray_cast(Vector((d * math.cos(a), d * math.sin(a), 9)), Vector((0, 0, -1)))
            if hit[0]:
                clump(hit[0].x, hit[0].y, hit[0].z, bloom * R.uniform(.8, 1.3), "flower", .35, 1.5, .5, 2)


def rock():
    """One boulder and two that broke off it, all flat faces."""
    for x, y, r, mat in ((-.12, .10, 1.0, "stone"), (.72, -.62, .48, "stone2"), (.10, -.95, .30, "stone")):
        o = kit.ball(0, 0, 0, 1, mat, 2, False)
        off = Vector((R.random() * 50, 3, 7))
        for v in o.data.vertices:
            k = r * (1 + .5 * noise.noise(v.co * 1.1 + off))
            v.co = Vector((x + v.co.x * k, y + v.co.y * k * .88, max(0, v.co.z * k * .75)))
        # Broad planes, not a football.
        kit.modify(o, "DECIMATE", ratio=.30)
        kit.apply(o)


# Metres from side to side as the game draws it, pixels, and how it's made. Even: the game turns
# these at random, so no light may come from one side.
PIECES = {
    "tree1": (256, lambda: tree(8), 11), "tree2": (256, lambda: tree(7), 5), "tree3": (256, lambda: tree(9), 23),
    "pine": (256, pine, 4), "cypress": (128, cypress, 2), "conifer": (256, conifer, 3), "palm": (256, palm, 6),
    "shrub": (128, lambda: bush(7, .80, .52), 8), "oleander": (128, lambda: bush(7, .82, .55, 24, .19), 9),
    "heather": (128, lambda: bush(9, .92, .46, 34, .13), 10), "gorse": (128, lambda: bush(7, .80, .50, 34, .16), 12),
    "rock": (128, rock, 13),
}
EVEN = ("palm", "conifer")

if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    for name in args[1:]:
        t = time.time()
        px, make, seed = PIECES[name]
        kit.reset()
        R.seed(seed)
        make()
        reach = max(max(abs(v.co.x), abs(v.co.y)) for o in kit.parts for v in o.data.vertices)
        across = reach * 2 * px / (px - 6)
        path = os.path.join(args[0], name)
        passes.shade(kit.MATS, "form")
        passes.scene(px * OVER, px * OVER, across, 1)
        passes.grab(path + "-form")
        passes.shade(kit.MATS, "ao", across * .10)
        passes.scene(px * OVER // 2, px * OVER // 2, across, 12)
        passes.grab(path + "-ao")
        passes.shade(kit.MATS, "sun")
        passes.sun((0, 0, 1) if name in EVEN else (-.55, .60, .95))
        passes.scene(px * OVER, px * OVER, across, 1)
        passes.grab(path + "-sun")
        print("MADE", name, "%.1fs" % (time.time() - t), flush=True)
