"""Shapes for the cars. Metres: x to the nose, y to the car's left, z up.

A car is a few smooth or hard-edged shells, and everything with a colour of its own is a
decal: a flat outline pushed onto the shells from above, the side, the front or the back.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

MATS = ["paint", "glass", "black", "trim", "lens", "red", "amber", "seam", "chrome", "helmet", "tyre", "rim", "grey",
        "navy", "sky", "crimson", "tan", "alloy", "gold"]
parts = []
solids = []  # (chassis or cabin, points): the shells skin.py joined, for the collision solids
# True while the parts are to come off (the .glb files): then what's behind them is built too.
apart = False
_label = ""


def label(name=""):
    """What's made from here on can come off the car: "wing", "mirror", "exhaust"... Without a name,
    it's the body again. Lamps are known by their colour, and a decal goes with what it's pushed onto."""
    global _label
    _label = name


faults = []  # what skin.py found wrong while cutting, for export.py to print


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts.clear()
    solids.clear()
    faults.clear()
    label()
    for name in MATS:
        bpy.data.materials.new(name)


def add(verts, faces, mat, smooth=False, wheel=False, name="part"):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(bpy.data.materials[mat])
    for p in me.polygons:
        p.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    o["wheel"], o["mat"], o["label"], o["decal"] = wheel, mat, _label, False
    bpy.context.scene.collection.objects.link(o)
    parts.append(o)
    return o


def modify(o, kind, **k):
    m = o.modifiers.new(kind, kind)
    for a, b in k.items():
        setattr(m, a, b)
    return m


def apply(o):
    """Modifiers into the mesh."""
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    o.modifiers.clear()
    o.data = me
    return o


def soften(o, levels=2):
    modify(o, "SUBSURF", levels=levels, render_levels=levels)
    apply(o)
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def bevel(o, width, segments=1):
    modify(o, "BEVEL", width=width, segments=segments, limit_method="ANGLE", angle_limit=math.radians(28))
    return apply(o)


def fit(objects, length, width):
    """Rounding shrinks a shell: stretch it back to the car's real size."""
    pts = [v.co for o in objects for v in o.data.vertices]
    lo, hi = min(p.x for p in pts), max(p.x for p in pts)
    side = max(abs(p.y) for p in pts)
    for o in objects:
        for v in o.data.vertices:
            v.co.x = (v.co.x - (lo + hi) / 2) * length / (hi - lo)
            v.co.y *= width / 2 / side


def shell(stations, mat="paint", mirror=True):
    """stations: (x, half profile from the bottom middle to the top middle), tail to nose or back."""
    n = len(stations[0][1])
    ring = 2 * n - 2
    verts, faces = [], []
    for x, prof in stations:
        verts += [(x, y, z) for y, z in prof] + [(x, -y, z) for y, z in prof[-2:0:-1]]
    for i in range(len(stations) - 1):
        for j in range(ring):
            a, b = i * ring + j, i * ring + (j + 1) % ring
            faces.append((a, b, b + ring, a + ring))
    # The ends in quads, across the middle, so they round off evenly.
    for i in (0, len(stations) - 1):
        for j in range(n - 1):
            a, b = i * ring + j, i * ring + j + 1
            c, d = i * ring + (ring - j - 1) % ring, i * ring + (ring - j) % ring
            f = tuple(dict.fromkeys((a, b, c, d)))
            if len(f) > 2:
                faces.append(f)
    o = add(verts, faces, mat)
    o["hull"] = "chassis"
    return o


def half(row):
    """A soft-shouldered profile for shell(). row: x, sill half width, widest half width, heights of the
    bottom, the widest point and the shoulder, shoulder half width, height of the deck in the middle."""
    x, ws, wm, zb, zm, zs, wsh, zc = row
    return x, [(0, zb), (ws, zb), (wm, zm), ((wm + wsh) / 2 + .02, (zm + zs * 3) / 4), (wsh, zs), (wsh * .5, (zs + zc) / 2), (0, zc)]


def crisp(row):
    """half() with its shoulder and sill held tight, so rounding leaves an edge there."""
    x, ws, wm, zb, zm, zs, wsh, zc = row
    return x, [(0, zb), (ws - .05, zb), (ws, zb + .03), (wm, zm), (wm - .006, zm + (zs - zm) * .5), (wsh + .045, zs - .035),
               (wsh - .01, zs - .004), (wsh * .5, (zs + zc) / 2 + .004), (0, zc)]


def cabin(base, roof, top, sink=.13):
    """A cabin to soften(): base and roof are half outlines, matched point for point, front middle to back
    middle. It keeps its corners, with a roof that rounds up to `top` in the middle."""
    def between(k, out):
        return [(a[0] + (b[0] - a[0]) * k, (a[1] + (b[1] - a[1]) * k) * out, a[2] + (b[2] - a[2]) * k) for a, b in zip(base, roof)]
    mid = (roof[0][0] + roof[-1][0]) / 2
    under = [(x * 1.02, y, z - sink) for x, y, z in base]
    crown = [(mid + (x - mid) * .93, y * .92, z + (top - z) * .55) for x, y, z in roof]
    middle = [(mid + (x - mid) * .55, y * .55, top) for x, y, z in roof]
    return dome([under, base, between(.5, 1.02), between(.93, 1.0), crown, middle], 0)


def dome(rings, top, mat="paint"):
    """rings: half outlines (x, y, z) from the front middle to the back middle, base first."""
    n = len(rings[0])
    ring = 2 * n - 2
    verts, faces = [], []
    for r in rings:
        verts += list(r) + [(x, -y, z) for x, y, z in r[-2:0:-1]]
    for i in range(len(rings) - 1):
        for j in range(ring):
            a, b = i * ring + j, i * ring + (j + 1) % ring
            faces.append((a, b, b + ring, a + ring))
    k = (len(rings) - 1) * ring
    for j in range(n - 1):
        f = tuple(dict.fromkeys((k + j, k + j + 1, k + (ring - j - 1) % ring, k + (ring - j) % ring)))
        if len(f) > 2:
            faces.append(f)
    o = add(verts, faces, mat)
    o["hull"] = "cabin"
    return o


def box(x0, x1, y0, y1, z0, z1, mat="paint", edge=0.0, both=False, tilt=0.0, wheel=False):
    out = []
    for side in ((1, -1) if both else (1,)):
        v = [(x, y * side, z + (tilt if x == x1 else 0)) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
        o = add(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], mat, wheel=wheel)
        out.append(bevel(o, edge) if edge else o)
    return out


def prism(outline, axis, a, b, mat="paint", edge=0.0, both=False):
    """A flat outline given thickness. axis "y": the outline is (x, z). "z": (x, y). "x": (y, z)."""
    out = []
    n = len(outline)
    for side in ((1, -1) if both else (1,)):
        def at(p, d):
            if axis == "y":
                return (p[0], d * side, p[1])
            if axis == "z":
                return (p[0], p[1] * side, d)
            return (d, p[0] * side, p[1])
        v = [at(p, a) for p in outline] + [at(p, b) for p in outline]
        f = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        o = add(v, f, mat)
        out.append(bevel(o, edge) if edge else o)
    return out


def tube(points, r, mat, sides=6):
    for a, b in zip(points, points[1:]):
        a, b = Vector(a), Vector(b)
        d = b - a
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r, radius2=r, depth=d.length,
                              matrix=Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
        add([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat)
        bm.free()


def ball(x, y, z, r, mat, detail=2, smooth=True):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=r, matrix=Matrix.Translation((x, y, z)))
    bm.verts.ensure_lookup_table()
    o = add([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat, smooth)
    bm.free()
    return o


def arches(o, wheels, r, depth):
    """Cut the wheel arches out of a shell, black inside."""
    for x in wheels:
        for s in (1, -1):
            cut = _drum(x, s * (o["half"] + .2 - (depth + .2) / 2), .33, r, depth + .2, "black", 28)
            parts.remove(cut)
            modify(o, "BOOLEAN", operation="DIFFERENCE", solver="EXACT", object=cut, material_mode="TRANSFER")
            apply(o)
            bpy.data.objects.remove(cut)
    return o


def _drum(x, y, z, r, wide, mat, sides, wheel=False, smooth=False):
    v = [(x + r * math.cos(a), y + s * wide / 2, z + r * math.sin(a))
         for s in (-1, 1) for a in [2 * math.pi * i / sides for i in range(sides)]]
    f = [tuple(range(sides)), tuple(range(2 * sides - 1, sides - 1, -1))]
    f += [(i, (i + 1) % sides, sides + (i + 1) % sides, sides + i) for i in range(sides)]
    return add(v, f, mat, wheel=wheel)


def wheels(axles, track, r, wide, sides=24, spokes=5, rim="rim", round_=.03):
    for x in axles:
        for s in (1, -1):
            y = s * track / 2
            t = _drum(x, y, r, r, wide, "tyre", sides, True)
            bevel(t, round_)
            face = y + s * wide / 2
            _drum(x, face, r, r * .70, .012, "black", sides, True)
            _drum(x, face, r, r * .18, .05, rim, 8, True)
            for k in range(spokes):
                a = 2 * math.pi * k / spokes + math.pi / 2
                c, d = math.cos(a), math.sin(a)
                w0, w1 = r * .13, r * .09
                p = [(0, -w0), (r * .68, -w1), (r * .68, w1), (0, w0)]
                v = [(x + u * c - q * d, face + s * h, r + u * d + q * c) for h in (0, .022) for u, q in p]
                add(v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], rim, wheel=True)
            ring = [(x + q * math.cos(a), face + s * h, r + q * math.sin(a)) for h in (0, .022) for q in (r * .66, r * .74)
                    for a in [2 * math.pi * i / sides for i in range(sides)]]
            f = []
            for i in range(sides):
                j = (i + 1) % sides
                f += [(2 * sides + i, 2 * sides + j, 3 * sides + j, 3 * sides + i), (3 * sides + i, 3 * sides + j, sides + j, sides + i),
                      (2 * sides + i, 2 * sides + j, j, i)]
            add(ring, f, rim, wheel=True)


# Decals -------------------------------------------------------------------------------
_tree = None


def surface(*only):
    """What decals land on from here: these shells, or everything made so far but the wheels."""
    global _tree, _owners
    verts, polys, _owners = [], [], []
    for o in only or [p for p in parts if not p["wheel"]]:
        k = len(verts)
        verts += [v.co.copy() for v in o.data.vertices]
        polys += [[k + i for i in p.vertices] for p in o.data.polygons]
        _owners += [o["label"]] * len(o.data.polygons)
    _tree = BVHTree.FromPolygons(verts, polys, epsilon=0.0)


AXES = {
    "top": (lambda a, b: Vector((a, b, 5)), Vector((0, 0, -1))),
    "left": (lambda a, b: Vector((a, 5, b)), Vector((0, -1, 0))),
    "right": (lambda a, b: Vector((a, -5, b)), Vector((0, 1, 0))),
    "front": (lambda a, b: Vector((6, a, b)), Vector((-1, 0, 0))),
    "back": (lambda a, b: Vector((-6, a, b)), Vector((1, 0, 0))),
    # From halfway between the front and a side, for a lamp that wraps round the corner. What's upright
    # here looks upright on the car. a: (y - x) * .707, so it grows from the nose to the door.
    "corner": (lambda a, b: Vector((6 - a, 6 + a, b * 2 ** .5)) * .5 ** .5, Vector((-1, -1, 0)).normalized()),
    "other corner": (lambda a, b: Vector((6 - a, -6 - a, b * 2 ** .5)) * .5 ** .5, Vector((-1, 1, 0)).normalized()),
    # From behind and above at once, for a lamp that wraps over the edge of the tail.
    "quarter": (lambda a, b: Vector((-6, a, b + 4)), Vector((1, 0, -1)).normalized()),
}


def round_poly(p, passes):
    for _ in range(passes):
        q = []
        for i, a in enumerate(p):
            b = p[(i + 1) % len(p)]
            q += [(a[0] * .75 + b[0] * .25, a[1] * .75 + b[1] * .25), (a[0] * .25 + b[0] * .75, a[1] * .25 + b[1] * .75)]
        p = q
    return p


def decal(poly, axis, mat, lift=.006, soft=0, grid=.045, smooth=True, far=.45):
    """far: how much deeper or nearer than its middle a point may land before it's off the shape it was meant for."""
    poly = round_poly(poly, soft)
    n = len(poly)
    pts = []
    for i, a in enumerate(poly):  # long edges have to follow the surface too
        b = poly[(i + 1) % n]
        k = max(1, int(math.dist(a, b) / grid))
        pts += [(a[0] + (b[0] - a[0]) * j / k, a[1] + (b[1] - a[1]) * j / k) for j in range(k)]
    m = len(pts)
    lo, hi = [min(p[i] for p in pts) for i in (0, 1)], [max(p[i] for p in pts) for i in (0, 1)]
    inner = []
    if grid < 1:
        u = lo[0] + grid * .5
        while u < hi[0]:
            v = lo[1] + grid * .5
            while v < hi[1]:
                inner.append((u, v))
                v += grid
            u += grid
    got = delaunay_2d_cdt([Vector(p) for p in pts + inner], [], [list(range(m))], 1, 1e-5)
    start, way = AXES[axis]
    hits, depth, under = [], [], []
    for p in got[0]:
        # A ray down the crack between two faces finds neither: the nearest of three.
        rays = [_tree.ray_cast(start(p.x + k * 1e-3, p.y + k * 7e-4), way) for k in range(3)]
        hit, normal, face, d = min(rays, key=lambda r: 99 if r[3] is None else r[3])
        hits.append((hit, normal))
        depth.append(d if d is not None else 99)
        under.append(face)
    ok = sorted(d for d in depth if d < 99)
    if not ok:
        return None
    mid = ok[len(ok) // 2]
    keep = [abs(d - mid) < far for d in depth]
    verts = [(h[0] + h[1] * lift if h[0] is not None else Vector((0, 0, 0))) for h in hits]
    faces = [f for f in got[2] if all(keep[i] for i in f)]
    on = [_owners[f] for f, k in zip(under, keep) if k and f is not None]
    if not faces:
        return None
    me = bpy.data.meshes.new("decal")
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.materials.append(bpy.data.materials[mat])
    # Wind every face to look the way it was pushed from.
    bm = bmesh.new()
    bm.from_mesh(me)
    for f in bm.faces:
        f.normal_update()
        if f.normal.dot(way) > 0:
            f.normal_flip()
        f.smooth = smooth
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("decal", me)
    o["wheel"], o["mat"], o["decal"] = False, mat, True
    o["label"] = _label or max(set(on), key=on.count)
    bpy.context.scene.collection.objects.link(o)
    parts.append(o)
    return o


def both(poly, axis, mat, **k):
    """On both sides of the car. A side decal is given as the left one."""
    decal(poly, axis, mat, **k)
    if axis == "left":
        decal(poly, "right", mat, **k)
    elif axis == "corner":
        decal(poly, "other corner", mat, **k)
    elif axis == "top":
        decal([(x, -y) for x, y in poly][::-1], axis, mat, **k)
    else:
        decal([(-y, z) for y, z in poly][::-1], axis, mat, **k)


def across(half, axis, mat, **k):
    """A half outline closed over the middle. From above it's (x, y), from an end (y, z)."""
    if axis == "top":
        other = [(x, -y) for x, y in reversed(half) if y > 0]
    else:
        other = [(-y, z) for y, z in reversed(half) if y > 0]
    return decal(list(half) + other, axis, mat, **k)


def fogs(y, z, r=.045):
    """Round fog lights, over the edge of the opening beside each."""
    label("fog")
    both([(y + r * math.cos(math.tau * i / 20), z + r * math.sin(math.tau * i / 20)) for i in range(20)],
         "front", "lens", far=.5, lift=.014, grid=.02)
    label()


def radiator(low, high, slats=6):
    """Behind the mouth: slats between two end tanks. low and high: (half width, height)."""
    label("radiator")
    (w0, z0), (w1, z1) = low, high
    wide = lambda z: w0 + (w1 - w0) * (z - z0) / (z1 - z0)
    both([(w0 - .035, z0), (w0, z0), (w1, z1), (w1 - .035, z1)], "front", "alloy", far=.5, lift=.014)
    step = (z1 - z0) / slats
    for i in range(slats):
        a, b = z0 + step * (i + .22), z0 + step * (i + .78)
        across([(0, a), (wide(a) - .05, a), (wide(b) - .05, b), (0, b)], "front", "alloy", far=.5, lift=.014)
    label()


def rally_face(out=0):
    """4WD MONSTER's and BOXER's, in 3D. out: how much further out the corners of this nose are."""
    at = lambda poly: [(a - out, z) for a, z in poly]
    # Two lamps in one housing: the main one across the front, and the one round the corner.
    both(at([(-1.245, .545), (-.725, .560), (-.76, .675), (-1.24, .655)]), "corner", "trim", far=.6, grid=.02)
    both(at([(-1.225, .561), (-.972, .567), (-.972, .650), (-1.22, .640)]), "corner", "lens", far=.6, grid=.02, lift=.014)
    both(at([(-.958, .568), (-.75, .574), (-.775, .660), (-.958, .651)]), "corner", "lens", far=.6, grid=.02, lift=.014)
    across([(0, .572), (.30, .572), (.345, .642), (0, .646)], "front", "black", far=.5)
    across([(0, .262), (.395, .262), (.395, .498), (0, .498)], "front", "black", far=.5)
    radiator((.375, .280), (.375, .480), 7)
    both([(.45, .285), (.64, .285), (.64, .41), (.465, .41)], "front", "black", far=.5)
    fogs(.65, .352)


def roof_fins(x, z):
    """Four small fins across the back of a roof, their back ends at x: they keep the air on
    the glass and the wing, for a little less drag."""
    for y in (.09, .27):
        box(x, x + .10, y - .015, y + .015, z, z + .075, "black", both=True)


def line(points, axis, w=.014, mat="seam", mirror=True, grid=.08, lift=.004, **k):
    for a, b in zip(points, points[1:]):
        d = Vector(b) - Vector(a)
        n = Vector((-d.y, d.x)).normalized() * w / 2
        e = d.normalized() * w * .3
        a2, b2 = Vector(a) - e, Vector(b) + e
        q = [tuple(a2 + n), tuple(a2 - n), tuple(b2 - n), tuple(b2 + n)]
        (both if mirror else decal)(q, axis, mat, grid=9 if d.length < .05 else grid, lift=lift, **k)
