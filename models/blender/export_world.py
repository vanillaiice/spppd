"""Runs in Blender (bin/blender-export): the props and plants as .glb files for other engines, like
export.py's cars. The game only sees them from above, so what holds them up is added here: trunks,
posts, legs, gable ends, doors and windows. The side towards the road looks along +z."""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bmesh
import bpy
from mathutils import Matrix, Vector

import kit
import props
PROP_MATS = list(kit.MATS)
import world
PLANT_MATS = list(kit.MATS)
import export as ex
import props_ink
import world_ink
from kit import box, prism, tube
from model import mark_sharp

BARK = (.40, .27, .17)
GLOSS = {"glass": (0, .1), "water": (0, .1), "water2": (0, .1), "steel": (.4, .45), "stone": (0, .9), "stone2": (0, .9), "sand": (0, .9)}
FULL = 5000        # triangles: a model with more gets a light copy
PLANT_LOW = 1800   # and a plant's has about this many
TURN = Matrix.Rotation(math.pi, 4, "Z")
light = False      # making the light copy


# What the game can't see ---------------------------------------------------------------
def pole(points, radii, mat, sides=8):
    """A trunk or a post through some points, thinner as it goes."""
    v, f = [], []
    for (x, y, z), r in zip(points, radii):
        v += [(x + r * math.cos(math.tau * i / sides), y + r * math.sin(math.tau * i / sides), z) for i in range(sides)]
    for k in range(len(points) - 1):
        f += [(k * sides + i, k * sides + (i + 1) % sides, (k + 1) * sides + (i + 1) % sides, (k + 1) * sides + i) for i in range(sides)]
    f += [tuple(range(sides)), tuple(range(len(v) - sides, len(v)))]
    return kit.add(v, f, mat, sides > 6)


def post(x, y, z0, z1, r, mat):
    pole([(x, y, z0), (x, y, z1)], (r, r), mat)


def window(x, y, way, w=1.2, z0=1.0, z1=2.1):
    """On a wall at y that looks along way (1 or -1)."""
    box(x - w / 2 - .09, x + w / 2 + .09, y - way * .02, y + way * .05, z0 - .09, z1 + .09, "white")
    box(x - w / 2, x + w / 2, y, y + way * .07, z0, z1, "glass")


def door(x, y, way, w=1.0, high=2.1, mat="wood2"):
    box(x - w / 2 - .09, x + w / 2 + .09, y - way * .02, y + way * .05, 0, high + .09, "white")
    box(x - w / 2, x + w / 2, y, y + way * .08, 0, high, mat)


def extent(o):
    p = [v.co for v in o.data.vertices]
    return [min(v[i] for v in p) for i in range(3)], [max(v[i] for v in p) for i in range(3)]


def drop(test):
    for o in [o for o in kit.parts if test(*extent(o))]:
        kit.parts.remove(o)
        bpy.data.objects.remove(o)


def stand():
    for o in kit.parts:  # the rail along the front ends just short of the base, or they flicker
        if extent(o)[0][1] > 3.7:
            for v in o.data.vertices:
                v.co.x *= .999
    box(-30.97, 30.97, -4.07, -3.92, 0, 4.9, "white")
    for i in range(11):
        post(-30.8 + i * 6.16, -3.6, 0, 6.2, .09, "steel")
    box(-31, 31, -4.1, -4.0, 6.0, 6.1, "steel")
    box(-31, 31, -2.1, -2.0, 6.48, 6.58, "steel")
    for i in range(11):
        tube([(-30.8 + i * 6.16, -3.6, 5.3), (-30.8 + i * 6.16, -2.1, 6.5)], .05, "steel", 6)


def container():
    """Ribs down its sides too, and the doors at one end."""
    for o in kit.parts:  # the castings a little proud, or they flicker against the rails
        if o["mat"] == "grey":
            lo, hi = extent(o)
            for v in o.data.vertices:
                for i in range(3):
                    v.co[i] += .012 if v.co[i] > (lo[i] + hi[i]) / 2 else -.012
    for i in range(17):
        x = -5.35 + i * .645
        for s in (1, -1):
            box(x - .17, x + .17, s * 1.24, s * 1.30, .22, 2.36, "tint", edge=.02)
    for s in (1, -1):
        box(6.09, 6.14, s * .60 - .55, s * .60 + .55, .16, 2.38, "tint", edge=.02)
        for y in (.30, .86):
            post(6.18, s * y, .12, 2.42, .03, "grey")


def gantry():
    """A piece of the truss, six metres long, that stops where it ends."""
    drop(lambda lo, hi: lo[1] < -3.05 or hi[1] > 3.05)
    for y in (-2.92, 2.92):
        box(-.5, .5, y - .06, y + .06, 1.01, 1.14, "grey")
    for o in kit.parts:  # no two faces in one plane: they would flicker
        if o["mat"] == "grey":
            for v in o.data.vertices:
                v.co.x *= .97
                v.co.z += .01
    for k in range(-2, 3):
        for x in (-.52, .52):
            box(x - .05, x + .05, k * 1.2 - .05, k * 1.2 + .05, .1, 1.05, "grey")


def lights():
    """Stood up, its lamps towards the road, with lamps in it."""
    for i in range(5):
        props.drum(0, (i - 2) * 1.1, .49, .53, .33, "red", 24)
    for o in kit.parts:
        for v in o.data.vertices:
            v.co = (v.co.y, v.co.z, v.co.x + .62)


def crane():
    """Legs where there was a slab, girders on something, and the spreader under its trolley."""
    drop(lambda lo, hi: hi[1] - lo[1] > 7 and hi[2] < 6.7 and hi[2] > 6.5)
    for s in (1, -1):
        for y in (5.0, 11.3):
            box(s * 4.9 - .4, s * 4.9 + .4, y - .35, y + .35, 1.0, 6.4, "orange", edge=.06)
            box(s * 1.9 - .3, s * 1.9 + .3, y - .3, y + .1, 6.9, 8.1, "orange")
        box(s * 4.9 - .3, s * 4.9 + .3, 5.0, 11.3, 1.0, 1.6, "orange", edge=.05)
        box(s * 4.9 - .35, s * 4.9 + .35, 5.0, 11.3, 6.1, 6.9, "orange", edge=.05)
    box(2.2, 2.7, 1.8, 2.8, 8.05, 8.5, "yellow")
    for o in kit.parts:
        lo, hi = extent(o)
        if hi[1] < -9.3 and hi[2] < 5.1:
            for v in o.data.vertices:
                v.co.y += 2.4


def shed():
    prism([(-5.8, 3.99), (5.8, 3.99), (0, 6.33)], "x", -14.8, 14.8, "cream")
    for x in (-9, 0, 9):
        door(x, 5.8, 1, 4, 3.4, "slate")
    for x in (-12, -6, 0, 6, 12):
        window(x, -5.8, -1, 1.8, 1.8, 2.9)
    for s in (1, -1):
        box(s * 14.75, s * 14.88, -1.6, 1.6, 0, 3.4, "slate")


def tent(colour=None):
    for x in (-2.93, 2.93):
        for y in (-3.43, 2.43):
            post(x, y, 0, 2.2, .06, "steel")
    post(0, -.5, 0, 3.8, .07, "steel")


def lodge():
    door(0, 4.35, 1, 1.3)
    for x in (-6.8, -4.4, -2.2, 2.2, 4.4, 6.8):
        window(x, 4.35, 1)
        window(x, -4.35, -1)


def hut():
    door(-1.2, 2.85, 1)
    for x in (-3.4, 1.0, 3.2):
        window(x, 2.85, 1, 1.1, 1.0, 1.9)
    for x in (-3, 0, 3):
        window(x, -2.85, -1, 1.1, 1.0, 1.9)


def table():
    for x in (-.8, .8):
        for s in (1, -1):
            tube([(x, s * .85, 0), (x, -s * .30, .72)], .045, "dark", 6)
            box(x - .07, x + .07, s * .95 - .1, s * .95 + .1, .3, .42, "dark")


def jetty():
    """Its posts go on down: the water is at 0."""
    for y in (5.4, 1.9, -1.6, -5.4):
        for x in (-3.3, -.3):
            post(x, y, -1.5, .02, .26, "wood2")
        box(-3.3, -.3, y - .09, y + .09, .50, .62, "wood2")
    for x in (-2.9, -.7):
        box(x - .08, x + .08, -6.1, 6.1, .60, .72, "wood2")
    hull = [(0, 2.35), (.62, 1.5), (.88, .4), (.88, -.9), (.62, -1.95), (0, -2.05)]
    whole = hull + [(-x, y) for x, y in hull[-2:0:-1]]
    n = len(whole)
    v = [(1.9 + x, -1.4 + y, .55) for x, y in whole] + [(1.9 + x * .70, -1.4 + y * .82, -.10) for x, y in whole]
    kit.add(v, [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)] + [tuple(range(n, 2 * n))], "white")


def villa():
    prism([(4.4, 3.49), (10.8, 3.49), (7.6, 5.92)], "y", -1, 4.35, "cream")
    for x in (-13.05, -7.6, -2.2, 3.4):
        post(x, 4.93, .25, 2.36, .06, "white")
    for x in (-11.5, -8.8, -3.4, -.8, 1.8):
        window(x, 2.95, 1, 1.3, 1.1, 2.2)
    door(-6.1, 2.95, 1, 1.5, 2.3)
    door(7.6, 4.4, 1, 1.4, 2.3)
    for x in (5.6, 9.6):
        window(x, 4.4, 1, 1.2, 1.1, 2.2)
    for x in (-11, -7, -3, 1, 5, 9, 12):
        window(x, -5.75, -1, 1.3, 1.1, 2.2)


def lounger():
    for x in (-.55, .55):
        for y in (-1.2, .95):
            box(x - .05, x + .05, y - .05, y + .05, 0, .28, "grey")


def parasol(colour=None):
    post(0, 0, 0, 2.62, .04, "white")
    props.drum(0, 0, 0, .09, .34, "dark", 16)


def roof_glass():
    for x in (-2.15, 2.12):
        prism([(-1.22, .44), (1.22, .44), (0, 1.21)], "x", x, x + .03, "glass")


def roof_solar():
    for row in (0, 1):
        for i in range(3):
            for x in (.2, 1.6):
                for y in (.2, 1.4):
                    box(-2.85 + i * 1.95 + x - .04, -2.85 + i * 1.95 + x + .04, -1.85 + row * 1.95 + y - .04, -1.85 + row * 1.95 + y + .04, 0, .32, "grey")


def roof_vents():
    for x, y in ((.7, -.3), (.35, -1.0)):
        box(x - .06, x + .06, y - .06, y + .06, 0, .25, "dark")


def tree():
    pole([(0, 0, -.1), (0, 0, .35), (.05, .03, 1.6), (0, .1, 3.0), (-.2, .2, 4.8)], (.46, .32, .26, .22, .12), "bark")
    for i in range(4):
        a = .5 + i * math.tau / 4
        pole([(.03, .05, 1.7 + i * .15), (1.5 * math.cos(a), 1.5 * math.sin(a), 3.0)], (.13, .06), "bark", 6)


def pine():
    pole([(0, 0, -.1), (0, 0, .4), (.12, .05, 2.4), (.05, .1, 4.4), (-.1, .1, 6.6)], (.44, .31, .26, .22, .14), "bark")
    for i in range(6):
        a = .3 + i * math.tau / 6
        pole([(.05, .1, 4.3 + (i % 3) * .22), (2.3 * math.cos(a), 2.3 * math.sin(a), 6.0)], (.13, .05), "bark", 6)


def palm():
    n = 9
    at = [(.45 * math.sin(math.pi / 2 * (1 - i / (n - 1))) ** 2 - .45, 0, -.1 + 5.4 * i / (n - 1)) for i in range(n)]
    at = [(x - at[-1][0], y, z) for x, y, z in at]
    for i in range(n - 1):  # a ring where each old frond was
        pole([at[i], at[i + 1]], (.17 - i * .006, .215 - i * .008), "bark", 9)


def cypress():
    """From above it is three rings of leaves. From the side it has to be one tall flame."""
    drop(lambda lo, hi: True)
    pole([(0, 0, -.1), (0, 0, 1.5)], (.22, .15), "bark")
    for x, y, high, wide, mat in ((0, 0, 6.6, 1.05, "leaf2"), (.42, .2, 4.6, .78, "leaf"), (-.36, .3, 5.0, .78, "leaf3"), (.02, -.45, 4.2, .76, "leaf")):
        o = world.clump(0, 0, 0, 1, mat, .10, 2.2, 1, 3 if light else 4)
        for v in o.data.vertices:
            t = (v.co.z + 1) / 2
            thin = wide * (1.22 - .85 * t)
            v.co = Vector((x * (1 - t) + v.co.x * thin, y * (1 - t) + v.co.y * thin, .55 + t * high))


def low_down():
    """A bush sits in the ground, not over it."""
    z = min(v.co.z for o in kit.parts for v in o.data.vertices) + .08
    for o in kit.parts:
        for v in o.data.vertices:
            v.co.z -= z


MORE = {
    "tree1": tree, "tree2": tree, "tree3": tree, "pine": pine, "palm": palm,
    "cypress": cypress,
    "conifer": lambda: pole([(0, 0, -.1), (0, 0, .4), (0, 0, 8)], (.40, .28, .05), "bark"),
    "shrub": low_down, "oleander": low_down, "heather": low_down, "gorse": low_down,
}
for _name in props.SIZES:
    _add = globals().get(_name) or globals().get(_name.rsplit("_", 1)[0])
    if _add:
        MORE[_name] = _add


# Changes to how props.py makes things ---------------------------------------------------
_gable, _turned, _balls = props.gable, props.turned, props.balls


def gable(x0, x1, y0, y1, eaves, ridge, front, back, rows=6, trim="white", walls="cream"):
    _gable(x0, x1, y0, y1, eaves, ridge, front, back, rows, trim, walls)
    prism([(y0 + .25, eaves - .01), (y1 - .25, eaves - .01), ((y0 + y1) / 2, ridge - .07)], "x", x0 + .25, x1 - .25, walls)


def turned(profile, x, y, mats, sides=28, start=0, end=props.TAU):
    had = len(kit.parts)
    _turned(profile, x, y, mats, max(6, sides // 2) if light and isinstance(mats, str) else sides, start, end)
    for o in kit.parts[had:]:
        o["right"] = True
        if isinstance(mats, str):
            for p in o.data.polygons:
                p.use_smooth = True


def clean(o):
    """props.bmesh_clean, but the faces stay the way they were wound, which is outwards."""
    me, n = o.data, len(o.data.vertices)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bm.to_mesh(me)
    bm.free()


def balls(spots, mat):
    if not light:
        return _balls(spots, mat)
    v, f = [], []
    for x, y, z, r in spots:
        k = len(v)
        v += [(x + r, y, z), (x, y + r, z), (x - r, y, z), (x, y - r, z), (x, y, z + r), (x, y, z - r)]
        f += [(k + i, k + (i + 1) % 4, k + 4) for i in range(4)] + [(k + (i + 1) % 4, k + i, k + 5) for i in range(4)]
    kit.add(v, f, mat, True)


props.gable, props.turned, props.balls, props.bmesh_clean = gable, turned, balls, clean


# Making them ----------------------------------------------------------------------------
def facing(o):
    """kit.add guesses which way a sheet looks: up, here. Closed shapes are right already."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    if not o.get("right") and any(e.is_boundary for e in bm.edges):
        for f in bm.faces:
            f.normal_update()
            if f.normal.z < -1e-4:
                f.normal_flip()
        bm.to_mesh(o.data)
    elif not any(e.is_boundary for e in bm.edges) and bm.calc_volume(signed=True) < 0:
        print("MADE inside out:", o.data.materials[0].name, flush=True)
    bm.free()


def colours(name):
    if name in props.SIZES:
        return props_ink.COLORS
    c, lift = world_ink.COLORS[name], world_ink.OWN.get(name, world_ink.LIFT)
    out = {m: tuple(min(1, k * lift.get(m, 1)) for k in c[0]) for m in PLANT_MATS}
    return {**out, "flower": c[-1], "wood": BARK, "bark": BARK}


def floating(name):
    """How many pieces nothing holds up, going by the boxes round them."""
    left = [extent(o) for o in kit.parts]
    held = [b for b in left if b[0][2] <= .15]
    left = [b for b in left if b[0][2] > .15]
    while True:
        more = [b for b in left if any(all(b[0][i] <= h[1][i] + .02 and b[1][i] >= h[0][i] - .02 for i in range(3)) for h in held)]
        if not more:
            return left
        held, left = more, [b for b in left if b not in more]


def build(name, low):
    global light
    light = low
    prop = name in props.SIZES
    kit.MATS[:] = PROP_MATS if prop else PLANT_MATS + ["bark"]
    kit.reset()
    if prop:
        props.R.seed(7)
        props.MAKE[name]()
    else:
        world.R.seed(world.PIECES[name][2])
        world.PIECES[name][1]()
    for o in kit.parts:
        facing(o)
    if name in MORE:
        MORE[name]()
    bpy.context.view_layer.update()
    loose = floating(name)
    if low and not prop:
        ratio = PLANT_LOW / sum(ex.triangles(o) for o in kit.parts)
        for o in kit.parts:
            if o["mat"] != "bark":
                kit.modify(o, "DECIMATE", ratio=max(ratio, .25) if o["mat"] == "flower" else ratio)
                kit.apply(o)
    for o in kit.parts:
        if not (low and o["mat"].startswith("leaf")):  # so few faces that any edge would count
            mark_sharp(o)
    ex.materials(colours(name), GLOSS, False)
    o = ex.join(list(kit.parts), name)
    for k in list(o.keys()):
        del o[k]
    o.data.transform(TURN)
    return ex.triangles(o), loose


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    out, shots = args[0], args[1]
    for name in args[2:]:
        t = time.time()
        folder = os.path.join(out, "props" if name in props.SIZES else "plants")
        os.makedirs(folder, exist_ok=True)
        for low in (False, True):
            count, loose = build(name, low)
            path = os.path.join(folder, name + ("-low" if low else "") + ".glb")
            ex.write(path)
            meshes = ex.load(path)
            pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
            lo, hi = [[f(p[i] for p in pts) for i in range(3)] for f in (min, max)]
            bad = [] if len(meshes) == 1 and ex.triangles(meshes[0]) == count else ["not what was written"]
            if not (-.35 < lo[2] < .1 or name == "jetty"):
                bad.append("floor at %.2f" % lo[2])
            if loose:
                bad.append("floating: " + ", ".join("%s..%s" % tuple([round(k, 1) for k in e] for e in b) for b in loose[:4]))
            print("MADE %s: %d triangles, %.2f wide %.2f deep %.2f high, %d kB, %s" % (
                os.path.basename(path), count, hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2], os.path.getsize(path) // 1024,
                "; ".join(bad) or "OK"), flush=True)
            size = max(hi[0] - lo[0], hi[1] - lo[1], (hi[2] - lo[2]) * 1.5)
            if shots != "-":
                ex.pictures(path, os.path.join(shots, os.path.basename(path)[:-4]), size, hi[2] / 2, ("front",) if low else ("front", "rear"))
            if count <= FULL:
                break
        print("MADE", name, "%.1fs" % (time.time() - t), flush=True)
