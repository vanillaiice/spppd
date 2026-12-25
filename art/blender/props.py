"""Runs in Blender (bin/blender-props): the buildings and things beside the road, modelled in metres
and seen from straight above. y up the picture is towards the road. props_ink.py colours them."""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bmesh
import bpy
from mathutils import Vector, noise

import kit
import passes
from kit import add, box, prism, tube
from props_list import MATS, SIZES

kit.MATS[:] = MATS
OVER = 4
R = random.Random(1)
TAU = 2 * math.pi


def turned(profile, x, y, mats, sides=28, start=0, end=TAU):
    """A profile of (radius, height), bottom to top, spun round x, y. Segments take `mats` in turn."""
    mats = [mats] if isinstance(mats, str) else mats
    faces = {m: [] for m in mats}
    n = len(profile)
    v = [(x + r * math.cos(start + (end - start) * i / sides), y + r * math.sin(start + (end - start) * i / sides), z)
         for i in range(sides + 1) for r, z in profile]
    for i in range(sides):
        for k in range(n - 1):
            a, b = i * n + k, (i + 1) * n + k
            faces[mats[i % len(mats)]].append((a, b, b + 1, a + 1))
    for m in faces:
        o = add(v, faces[m], m)
        bmesh_clean(o)


def bmesh_clean(o):
    """Drops the corners no face uses, and points every face up or out."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    for f in bm.faces:
        f.normal_update()
        if f.normal.z < -1e-4:
            f.normal_flip()
    bm.to_mesh(o.data)
    bm.free()


def drum(x, y, z0, z1, r, mat, sides=28):
    turned([(r, z0), (r, z1), (0, z1)], x, y, mat, sides)


def balls(spots, mat):
    """Many small balls as one mesh: (x, y, z, radius)."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1)
    unit, tris = [v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    v, f = [], []
    for x, y, z, r in spots:
        k = len(v)
        v += [(x + c.x * r, y + c.y * r, z + c.z * r) for c in unit]
        f += [[k + i for i in t] for t in tris]
    if v:
        add(v, f, mat, True)


def gable(x0, x1, y0, y1, eaves, ridge, front, back, rows=6, trim="white", walls="cream"):
    """A pitched roof, its ridge along x, each slope in rows of tiles that take turns at two colours."""
    mid = (y0 + y1) / 2
    box(x0 + .25, x1 - .25, y0 + .25, y1 - .25, 0, eaves, walls)
    for edge, mats in ((y1, front), (y0, back)):
        for i in range(rows):
            a, b = i / rows, (i + 1) / rows
            at = lambda t, up: (edge + (mid - edge) * t, eaves + (ridge - eaves) * t + up)
            (ya, za), (yb, zb) = at(a, .10), at(b, 0)
            add([(x0, ya, za), (x1, ya, za), (x1, yb, zb), (x0, yb, zb)], [(0, 1, 2, 3)], mats[i % 2])
    box(x0 - .05, x1 + .05, mid - .13, mid + .13, ridge - .1, ridge + .12, trim)


# On the track -----------------------------------------------------------------

def stand():
    """Rows of people climbing away from the road, stairs between the blocks, a canopy over the back."""
    crowd = {m: [] for m in ("red", "blue", "yellow", "white", "pink", "green", "orange")}
    heads = []
    box(-31, 31, -4.1, 4.1, 0, .35, "steel")
    rows = 9
    for i in range(rows):
        y, z = 3.35 - i * .72, .55 + i * .42
        box(-30.8, 30.8, y - .72, y, 0, z, "grey" if i % 2 else "steel")
        x = -30.4
        while x < 30.4:
            stairs = min(abs(x - k * 12.3) for k in range(-2, 3)) < .75
            if not stairs and R.random() < .86:
                m = R.choice(list(crowd))
                lean = R.uniform(-.06, .06)
                crowd[m].append((x + lean, y - .34, z + .28, .27))
                heads.append((x + lean, y - .30, z + .66, .155))
            x += .62
        for k in range(-2, 3):
            box(k * 12.3 - .5, k * 12.3 + .5, y - .72, y - .36, z, z + .06, "white")
    for m, spots in crowd.items():
        balls(spots, m)
    balls(heads, "skin")
    box(-31, 31, 3.75, 3.95, 0, 1.0, "white")
    for i in range(20):
        x = -31 + i * 3.1
        add([(x, -4.1, 6.1), (x + 3.1, -4.1, 6.1), (x + 3.1, -2.0, 6.6), (x, -2.0, 6.6)], [(0, 1, 2, 3)], "red" if i % 2 else "white")


def container():
    """White, for the game to paint: ribs across the roof, a casting on every corner, doors at one end."""
    box(-6.1, 6.1, -1.25, 1.25, 0, 2.5, "tint")
    for i in range(17):
        x = -5.35 + i * .645
        box(x - .17, x + .17, -1.02, 1.02, 2.5, 2.60, "tint", edge=.04)
    for s in (1, -1):
        box(-6.1, 6.1, s * 1.16 - .09, s * 1.16 + .09, 2.5, 2.66, "tint")
        box(s * 6.0 - .1, s * 6.0 + .1, -1.25, 1.25, 2.5, 2.66, "tint")
        for t in (1, -1):
            box(s * 5.95 - .15, s * 5.95 + .15, t * 1.1 - .15, t * 1.1 + .15, 2.5, 2.72, "grey")


def cone():
    box(-.66, .66, -.66, .66, 0, .10, "orange", edge=.05)
    turned([(.62, .10), (.50, .36)], 0, 0, "orange", 24)
    turned([(.50, .36), (.31, .74)], 0, 0, "white", 24)
    turned([(.31, .74), (.10, 1.15), (.06, 1.15)], 0, 0, "orange", 24)
    drum(0, 0, .5, 1.05, .08, "black", 16)


def tyre(x, y, z, mat, r=.79, hole=.36):
    mid, half = (r + hole) / 2, (r - hole) / 2
    prof = [(mid + half * math.cos(a), z + .17 * math.sin(a)) for a in [TAU * k / 10 for k in range(11)]]
    turned(prof, x, y, mat, 24)


def tyres():
    """Seven stacks strapped together, the ones outside painted in turn."""
    for i in range(7):
        a = TAU * i / 6
        x, y = (0, 0) if i == 6 else (1.60 * math.cos(a), 1.60 * math.sin(a))
        drum(x, y, 0, .5, .4, "black", 16)
        for k in range(4):
            top = k == 3
            jx, jy = (0, 0) if top else (R.uniform(-.05, .05), R.uniform(-.05, .05))
            tyre(x + jx, y + jy, .2 + k * .32, "rubber" if i == 6 or not top else ("red", "white")[i % 2])


def gantry():
    """One bay of the truss over the start, which carries on past both ends of its canvas."""
    box(-.5, .5, -3, 3, .5, .6, "dark")
    for x in (-.52, .52):
        box(x - .15, x + .15, -3, 3, 1.0, 1.22, "steel")
        box(x - .09, x + .09, -3, 3, 0, .18, "dark")
    for k in range(-3, 4):
        y = k * 1.2
        box(-.5, .5, y - .06, y + .06, 1.0, 1.14, "grey")
        s = 1 if k % 2 else -1
        tube([(-.5 * s, y, 1.08), (.5 * s, y + 1.2, 1.08)], .055, "grey", 6)


def lights():
    """The panel of five lamps, unlit: the game lights them."""
    box(-.62, .62, -2.9, 2.9, 0, .5, "black", edge=.10)
    for i in range(5):
        y = (i - 2) * 1.1
        turned([(.42, .5), (.42, .66), (.34, .66), (.34, .42), (0, .42)], 0, y, "dark", 24)


# The quay ----------------------------------------------------------------------

def crane():
    """A dockside crane: twin girders out over the water, the trolley and its spreader at the end."""
    for s in (1, -1):
        box(s * 4.9 - .5, s * 4.9 + .5, 4.6, 12, 0, 6.6, "orange", edge=.08)
        box(s * 4.9 - .75, s * 4.9 + .75, 4.2, 5.4, 0, 1.2, "dark")
        box(s * 4.9 - .75, s * 4.9 + .75, 11.0, 12.1, 0, 1.2, "dark")
        box(s * 1.9 - .42, s * 1.9 + .42, -11.6, 11.4, 8, 9, "yellow", edge=.06)
    box(-5.4, 5.4, 10.7, 11.7, 6, 7, "orange", edge=.08)
    box(-5.4, 5.4, 4.6, 5.6, 6, 7, "orange", edge=.08)
    for i in range(9):
        y = 9.6 - i * 2.35
        box(-1.6, 1.6, y - .16, y + .16, 8.2, 8.7, "yellow")
        s = 1 if i % 2 else -1
        if i < 8:
            tube([(-1.55 * s, y, 8.4), (1.55 * s, y - 2.35, 8.4)], .13, "yellow", 6)
    box(-2.0, 2.0, 7.6, 10.6, 9, 11, "white", edge=.12)
    box(-1.5, 1.5, 8.0, 10.2, 11, 11.15, "grey")
    box(2.5, 4.3, 1.2, 3.4, 6.6, 8.6, "white", edge=.12)
    box(2.75, 4.05, 1.05, 1.6, 7.0, 8.65, "glass")
    box(-2.6, 2.6, -8.9, -6.9, 9, 9.8, "dark", edge=.08)
    box(-.8, .8, -8.5, -7.3, 9.8, 10.2, "orange")
    for s in (1, -1):
        tube([(s * .6, -7.9, 9), (s * 1.0, -7.9, 4)], .06, "black", 6)
    box(-6.1, 6.1, -11.2, -9.4, 4.4, 5.0, "orange", edge=.06)
    for i in range(6):
        box(-5.6 + i * 2.05, -4.9 + i * 2.05, -11.2, -9.4, 5.0, 5.03, "white")


def shed():
    """A long quayside shed: a ribbed roof with windows let into it, and vents down the ridge."""
    x0, x1, y0, y1, eaves, ridge = -15, 15, -6, 6, 4, 6.4
    box(x0 + .2, x1 - .2, y0 + .2, y1 - .2, 0, eaves, "cream")
    n = 30
    for i in range(n):
        a, b = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n
        window = i % 5 in (2,)
        for edge, mats in ((y1, ("slate", "slate2")), (y0, ("slate2", "slate"))):
            at = lambda t: (edge * (1 - t), eaves + (ridge - eaves) * t)
            cuts = ((0, .28, 0), (.28, .72, 1), (.72, 1, 0)) if window else ((0, 1, 0),)
            for s, e, lit in cuts:
                (ya, za), (yb, zb) = at(s), at(e)
                add([(a, ya, za), (b, ya, za), (b, yb, zb), (a, yb, zb)], [(0, 1, 2, 3)], "glass" if lit else mats[i % 2])
    box(x0, x1, -.22, .22, ridge - .1, ridge + .12, "white")
    for i in range(5):
        x = -12 + i * 6
        box(x - .7, x + .7, -.65, .65, ridge, ridge + .8, "grey", edge=.10)
        box(x - .42, x + .42, -.38, .38, ridge + .8, ridge + .9, "dark")


def tank():
    """A round storage tank, stairs winding up its side."""
    turned([(3.95, 0), (3.95, 4.3), (3.75, 4.5), (3.55, 4.5), (3.55, 4.3), (.9, 4.85)], 0, 0, ("white", "white", "cream", "cream"), 32)
    drum(0, 0, 4.7, 5.1, .95, "orange", 20)
    drum(0, 0, 5.1, 5.3, .45, "white", 16)
    for i in range(12):
        a = -.3 + i * .105
        x, y = 3.95 * math.cos(a), 3.95 * math.sin(a)
        box(x - .28, x + .28, y - .17, y + .17, 0, 1 + i * .32, "dark")
    box(.9, 3.6, -.09, .09, 4.75, 4.95, "steel")


def bollard():
    drum(0, 0, 0, .15, .85, "black", 24)
    turned([(.42, .15), (.40, .5), (.60, .62), (.60, .75), (.40, .85), (0, .85)], 0, 0, "steel", 24)


# The lake ----------------------------------------------------------------------

def tent(colour):
    """A paddock tent, its roof in gores, and a counter in front of it."""
    corners = [(3, 3), (0, 3), (-3, 3), (-3, 0), (-3, -3), (0, -3), (3, -3), (3, 0)]
    corners = [(x, y - .5) for x, y in corners]
    top = (0, -.5, 3.9)
    edge = []
    for i in range(8):
        (ax, ay), (bx, by) = corners[i], corners[(i + 1) % 8]
        edge += [(ax, ay), ((ax + bx) / 2, (ay + by) / 2)]
    for i in range(16):
        a, b = edge[i], edge[(i + 1) % 16]
        add([(*a, 2.2), (*b, 2.2), top], [(0, 1, 2)], colour if (i // 2) % 2 == 0 else "white")
        add([(*a, 2.2), (*b, 2.2), (*b, 1.7), (*a, 1.7)], [(0, 1, 2, 3)], "white")
    turned([(.30, 3.7), (.22, 4.1), (0, 4.2)], 0, -.5, "dark", 12)
    box(-2.2, 2.2, 2.75, 3.6, 0, 1.0, "wood", edge=.05)
    for i in range(4):
        x = -1.6 + i * 1.05
        box(x - .22, x + .22, 2.95, 3.35, 1.0, 1.25, ("white", colour)[i % 2])


def lodge():
    gable(-8.6, 8.6, -4.6, 4.6, 3, 6, ("brick", "brick2"), ("brick2", "brick"), 7, "cream")
    box(3.6, 5.2, 1.0, 2.5, 3.5, 7.2, "grey", edge=.08)
    box(3.95, 4.85, 1.35, 2.15, 7.2, 7.3, "black")
    for x in (-5.4, -1.4):
        prism([(2.9, 3.2), (.9, 5.6), (2.9, 5.0)], "x", x - .95, x + .95, "cream")
        add([(x - 1.15, 3.1, 4.75), (x + 1.15, 3.1, 4.75), (x + 1.15, .6, 5.8), (x - 1.15, .6, 5.8)], [(0, 1, 2, 3)], "wood2")
        box(x - .7, x + .7, 2.9, 3.2, 3.8, 4.5, "glass")


def hut():
    gable(-5, 5, -3.1, 3.1, 2.4, 4.4, ("wood", "wood2"), ("wood2", "wood"), 5, "white")
    box(-3.2, -2.2, -1.9, -.9, 2.6, 4.9, "grey", edge=.06)
    box(-2.95, -2.45, -1.65, -1.15, 4.9, 4.95, "black")


def table():
    for i in range(3):
        box(-1.3, 1.3, -.5 + i * .34, -.20 + i * .34, .7, .78, ("wood", "wood2")[i % 2], edge=.02)
    for s in (1, -1):
        box(-1.3, 1.3, s * .95 - .17, s * .95 + .17, .4, .47, "wood", edge=.02)
        box(s * .8 - .07, s * .8 + .07, -.95, .95, .3, .38, "dark")


def jetty():
    """Planks out over the water on posts, with a rowing boat tied to one side."""
    for i in range(24):
        y = 6.2 - i * .52
        w = R.uniform(-.05, .05)
        box(-3.3 + w, -.3 + w, y - .47, y, .7, .8, ("wood", "wood2")[i % 2], edge=.02)
    for y in (5.4, 1.9, -1.6, -5.4):
        for x in (-3.3, -.3):
            drum(x, y, 0, 1.3, .27, "wood2", 14)
            drum(x, y, 1.3, 1.36, .19, "cream", 14)
    hull = [(0, 2.35), (.62, 1.5), (.88, .4), (.88, -.9), (.62, -1.95), (0, -2.05)]
    whole = [(1.9 + x, -1.4 + y) for x, y in hull] + [(1.9 - x, -1.4 + y) for x, y in hull[-2:0:-1]]
    inner = [(1.9 + (x - 1.9) * .78, -1.4 + (y + 1.4) * .86) for x, y in whole]
    n = len(whole)
    add([(*p, .55) for p in whole] + [(*p, .55) for p in inner], [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], "white")
    add([(*p, .15) for p in inner], [tuple(range(n))], "red")
    add([(*p, .55) for p in inner] + [(*p, .15) for p in inner], [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], "red")
    for y in (-2.6, -1.3, -.1):
        box(1.2, 2.6, y - .17, y + .17, .42, .5, "wood")
    tube([(1.9, .85, .5), (-.3, 1.9, 1.1)], .045, "cream", 6)


def lilies():
    for i, (x, y, r) in enumerate(((-1.3, .5, .85), (.2, .9, .72), (1.4, .1, .82), (-.2, -.7, .90), (-1.7, -.9, .55), (1.2, -1.2, .5))):
        a = R.random() * TAU
        turned([(r, .02), (r * .96, .09), (0, .03)], x, y, "leaf", 20, a, a + TAU * .92)
    for x, y in ((-.2, -.7), (1.4, .1)):
        turned([(.40, .10), (.34, .30), (.12, .16)], x, y, ("pink", "white"), 12)
        drum(x, y, .1, .26, .12, "yellow", 10)


def buoy():
    turned([(.52, 0), (.50, .22), (.36, .36), (.26, .36)], 0, 0, "tint", 20)
    turned([(.30, .3), (.22, .62), (0, .74)], 0, 0, "grey", 20)


# The coast ---------------------------------------------------------------------

def villa():
    """A long tiled roof with a wing, a striped awning and a terrace in front."""
    box(-13.6, 13.6, 3.0, 6.2, 0, .3, "cream")
    gable(-13.6, 13.6, -6.0, 3.2, 3.4, 6.2, ("tile", "tile2"), ("tile2", "tile"), 7, "cream")
    # The wing: a pitched roof the other way.
    for s in (1, -1):
        for i in range(4):
            a, b = i / 4, (i + 1) / 4
            xa, xb = 7.6 + s * 3.4 * (1 - a), 7.6 + s * 3.4 * (1 - b)
            za, zb = 3.5 + 2.5 * a + .1, 3.5 + 2.5 * b
            end = -1.4 + 0 * a
            add([(xa, 4.6, za), (xa, end, za), (xb, end, zb), (xb, 4.6, zb)], [(0, 1, 2, 3)], ("tile", "tile2")[(i + (s > 0)) % 2])
    box(4.4, 10.8, -1, 4.4, 0, 3.5, "cream")
    box(7.47, 7.73, -1.4, 4.65, 5.9, 6.12, "cream")
    for i in range(16):
        x = -13.2 + i * 1.05
        add([(x, 5.0, 2.3), (x + 1.05, 5.0, 2.3), (x + 1.05, 3.1, 3.3), (x, 3.1, 3.3)], [(0, 1, 2, 3)], ("red", "white")[i % 2])
    for x in (-10.5, -4.2):
        box(x - .5, x + .5, -3.4, -2.4, 4, 6.7, "cream", edge=.06)
        box(x - .27, x + .27, -3.17, -2.63, 6.7, 6.74, "black")


def fountain():
    turned([(4.0, 0), (4.0, .8), (3.3, .8), (3.3, .4)], 0, 0, ("cream", "white"), 24)
    drum(0, 0, 0, .45, 3.35, "water", 32)
    turned([(2.35, .47), (2.15, .47)], 0, 0, "white", 32)
    turned([(1.25, .4), (1.25, 1.2), (1.0, 1.2), (1.0, 1.0)], 0, 0, "cream", 24)
    drum(0, 0, .4, 1.05, 1.05, "water2", 24)
    turned([(.36, 1), (.28, 2.0), (0, 2.1)], 0, 0, "white", 16)


def searock():
    for x, y, r in ((-.5, .4, 2.1), (1.5, -1.2, 1.15), (-1.4, -1.7, .75), (1.7, 1.2, .7)):
        o = kit.ball(0, 0, 0, 1, "sand", 2, False)
        off = Vector((R.random() * 50, 3, 7))
        for v in o.data.vertices:
            k = r * (1 + .45 * noise.noise(v.co * 1.1 + off))
            v.co = Vector((x + v.co.x * k, y + v.co.y * k * .9, max(0, v.co.z * k * .8)))
        kit.modify(o, "DECIMATE", ratio=.32)
        kit.apply(o)


def lounger():
    for s in (1, -1):
        box(s * .55 - .06, s * .55 + .06, -1.3, 1.1, .25, .36, "grey")
    for i in range(5):
        box(-.5, .5, -1.3 + i * .37, -.98 + i * .37, .34, .42, "tint", edge=.03)
    prism([(.55, .36), (1.32, .85), (1.32, .95), (.55, .46)], "x", -.5, .5, "tint")
    box(-.32, .32, 1.0, 1.28, .80, .98, "white", edge=.04)


def parasol(colour):
    turned([(1.75, 1.9), (1.0, 2.35), (0, 2.65)], 0, 0, (colour, "white"), 10)
    turned([(.16, 2.6), (.12, 2.85), (0, 2.9)], 0, 0, "dark", 12)


# Up on the roofs of the city ----------------------------------------------------

def fan(x, y, r, z):
    turned([(r, z), (r, z + .16), (r * .86, z + .16), (r * .86, z + .02)], x, y, "grey", 24)
    drum(x, y, z - .1, z + .03, r * .87, "black", 24)
    for i in range(4):
        a = TAU * i / 4 + .4
        p = [(x + d * math.cos(a + t), y + d * math.sin(a + t)) for d, t in ((.1, -.5), (r * .8, -.12), (r * .8, .38), (.1, .5))]
        add([(*p[0], z + .10), (*p[1], z + .06), (*p[2], z + .12), (*p[3], z + .10)], [(0, 1, 2, 3)], "steel")
    drum(x, y, z, z + .15, r * .18, "white", 12)


def roof_ac():
    box(-1.5, 1.5, -1.2, 1.2, 0, 1.1, "white", edge=.07)
    fan(-.42, 0, .86, 1.1)
    for i in range(4):
        box(.72, 1.28, -.78 + i * .44, -.56 + i * .44, 1.1, 1.13, "dark")


def roof_fans():
    box(-2.2, 2.2, -1.15, 1.15, 0, .9, "grey", edge=.07)
    fan(-1.08, 0, .86, .9)
    fan(1.08, 0, .86, .9)


def roof_hut():
    box(-2.0, 2.0, -1.6, 1.6, 0, 2.3, "cream", edge=.05)
    box(-2.1, 2.1, -1.7, 1.7, 2.3, 2.5, "white", edge=.05)
    box(-1.8, 1.8, -1.4, 1.4, 2.5, 2.52, "grey")
    drum(1.1, .6, 2.5, 2.9, .38, "steel", 16)
    box(-1.3, -.3, -.9, .1, 2.5, 2.8, "steel", edge=.06)


def roof_tank():
    turned([(1.6, 0), (1.6, 2.2), (1.7, 2.2), (0, 3.0)], 0, 0, ("wood", "wood2"), 16)
    drum(0, 0, 2.8, 3.1, .25, "dark", 12)


def roof_glass():
    box(-2.3, 2.3, -1.4, 1.4, 0, .45, "white", edge=.04)
    for s in (1, -1):
        for i in range(4):
            a = -2.1 + i * 1.05
            add([(a + .06, s * 1.22, .5), (a + .99, s * 1.22, .5), (a + .99, s * .08, 1.25), (a + .06, s * .08, 1.25)], [(0, 1, 2, 3)], "glass")
        add([(-2.15, s * 1.25, .47), (2.15, s * 1.25, .47), (2.15, 0, 1.22), (-2.15, 0, 1.22)], [(0, 1, 2, 3)], "white")


def roof_solar():
    for row in (0, 1):
        for i in range(3):
            x, y = -2.85 + i * 1.95, -1.85 + row * 1.95
            box(x, x + 1.8, y, y + 1.6, .3, .4, "white", tilt=0)
            for a in range(3):
                for b in range(2):
                    box(x + .08 + a * .56, x + .60 + a * .56, y + .08 + b * .74, y + .78 + b * .74, .4, .44, "blue")


def roof_vents():
    for x, y, r in ((-.75, .7, .52), (.65, .8, .42), (-.6, -.75, .36)):
        turned([(r * .6, 0), (r * .6, .7), (r, .75), (r * .9, .95), (0, 1.1)], x, y, "white", 18)
    tube([(.7, .3, .35), (.7, -1.0, .35), (-.1, -1.0, .35)], .17, "steel", 10)
    kit.ball(.7, -1.0, .35, .18, "steel", 2)


MAKE = {name: globals()[name] for name in SIZES if name in globals()}
MAKE.update({"tent_" + c: (lambda c=c: tent(c)) for c in ("red", "blue")})
MAKE.update({"parasol_" + c: (lambda c=c: parasol(c)) for c in ("red", "orange", "blue", "pink")})
EVEN = ("cone", "tyres")  # the game turns these, so no light from one side
# These turn with the road beside them: one slope of a roof is darker, but nothing throws a
# shadow, which would point the wrong way on half of them.
TURNED = ("stand", "container", "gantry", "crane", "shed", "tent_red", "tent_blue", "lodge", "hut", "table", "jetty", "villa", "lounger")

if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    for name in args[1:]:
        t = time.time()
        w, h, ppm = SIZES[name]
        px, py = round(w * ppm) * OVER, round(h * ppm) * OVER
        kit.reset()
        R.seed(7)
        MAKE[name]()
        path = os.path.join(args[0], name)
        passes.shade(MATS, "form")
        passes.scene(px, py, w, 1)
        passes.grab(path + "-form")
        passes.shade(MATS, "ao", .8 if max(w, h) > 5 else .35)
        passes.scene(px // 2, py // 2, w, 6)
        passes.grab(path + "-ao")
        passes.shade(MATS, "sun")
        passes.sun((0, 0, 1) if name in EVEN else (-.55, .60, .95), name not in TURNED)
        passes.scene(px, py, w, 1)
        passes.grab(path + "-sun")
        print("MADE", name, "%.1fs" % (time.time() - t), flush=True)
