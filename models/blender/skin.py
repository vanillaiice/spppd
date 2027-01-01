"""One skin for a car, cut into panels. The shells are joined into a single surface, and outlines are
cut into it, so what's on both sides of a gap is the same surface and always meets. Then each panel
is taken off as a part of its own, with its edges turned in, over a dark pan in the body.

    s = Skin(body, cabin)
    s.panel("bonnet", outline, "top")          # comes off, a gap all round it
    s.glass(outline, "left", both=True)        # set into whatever it's on, with a seal
    s.pocket(outline, "front", "black", .03)   # a mouth, a vent, a lamp's housing
    s.insert(outline, "corner", "lens")        # fills part of a pocket: a lamp
    s.done()

Outlines are drawn along an axis, as kit.decal's are; "through" is (x, z) over both sides at once.
"""
import math

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import barycentric_transform
from mathutils.kdtree import KDTree

import kit

GAP = .008     # between two panels
FAR_GAP = .015  # in the garage's model, seen from further off: any thinner and the line breaks up
SHALLOW = .015  # what the garage's model leaves out
CLEAR = .012   # the least paint between a gap and a window's seal
JOINT = .035   # how long the triangles' edges are where two shells join
EDGE = .014    # how far a panel's edge is turned in
H = .5 ** .5
FLAT = {  # from a point to where it is on an axis' outline
    "top": lambda p: (p.x, p.y), "left": lambda p: (p.x, p.z), "right": lambda p: (p.x, p.z), "through": lambda p: (p.x, p.z),
    "front": lambda p: (p.y, p.z), "back": lambda p: (p.y, p.z), "corner": lambda p: ((p.y - p.x) * H, p.z),
    "other corner": lambda p: (-(p.x + p.y) * H, p.z), "quarter": lambda p: (p.y, p.x + p.z + 2)}
WAY = {k: v[1] for k, v in kit.AXES.items()}
WAY["through"] = Vector((0, 1, 0))
OTHER = {"left": "right", "corner": "other corner"}


def area(p):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) / 2


def fillet(poly, r, steps=7):
    """Its corners rounded to a radius, or as much of it as there's room for."""
    out = []
    n = len(poly)
    for i, p in enumerate(poly):
        p, a, b = Vector(p), Vector(poly[i - 1]), Vector(poly[(i + 1) % n])
        u, v = (a - p), (b - p)
        turn = math.pi - u.angle(v, math.pi)
        if turn < math.radians(4) or not r:
            out.append(tuple(p))
            continue
        cut = min(r * math.tan(turn / 2), u.length * .45, v.length * .45)
        s, e = p + u.normalized() * cut, p + v.normalized() * cut
        k = max(1, min(steps, round(turn / (.22 if kit.apart else .4))))
        for j in range(k + 1):
            t = j / k
            out.append(tuple(s * (1 - t) ** 2 + p * 2 * t * (1 - t) + e * t * t))
    return out


def grow(poly, d):
    """The outline moved out by d, or in."""
    if area(poly) < 0:
        poly = poly[::-1]
    out = []
    n = len(poly)
    for i, p in enumerate(poly):
        a = (Vector(p) - Vector(poly[i - 1])).normalized()
        b = (Vector(poly[(i + 1) % n]) - Vector(p)).normalized()
        na, nb = Vector((a.y, -a.x)), Vector((b.y, -b.x))
        m = na + nb
        m = m / max(.35, m.dot(na)) if m.length > 1e-6 else na
        out.append(tuple(Vector(p) + m * d))
    return out


def finely(poly, step):
    """With points added along it, none further apart than this."""
    out = []
    for a, b in zip(poly, poly[1:] + poly[:1]):
        k = max(1, math.ceil(math.dist(a, b) / step))
        out += [tuple(Vector(a).lerp(Vector(b), i / k)) for i in range(k)]
    return out


def inside(poly, q):
    x, y = q
    hit = False
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        if (y0 > y) != (y1 > y) and x < (x1 - x0) * (y - y0) / (y1 - y0) + x0:
            hit = not hit
    return hit


def mirrored(poly, axis):
    if axis == "top":
        return [(x, -y) for x, y in poly], axis
    if axis in OTHER:
        return poly, OTHER[axis]
    return [(-y, z) for y, z in poly], axis


def whole(half, axis):
    """A half outline closed over the middle, as kit.across does it."""
    if axis == "top":
        return list(half) + [(x, -y) for x, y in reversed(half) if y > 0]
    return list(half) + [(-y, z) for y, z in reversed(half) if y > 0]


def one(faces, what):
    """The one piece an outline should have cut, without crumbs. An error if it's in several."""
    left, pieces = set(faces), []
    while left:
        piece = [left.pop()]
        for f in piece:
            for e in f.edges:
                for g in e.link_faces:
                    if g in left:
                        left.remove(g)
                        piece.append(g)
        pieces.append((sum(f.calc_area() for f in piece), piece))
    pieces.sort(key=lambda p: -p[0])
    assert pieces, "%s: nothing there" % what
    if len(pieces) > 1 and pieces[1][0] > 5e-5:
        spots = ", ".join("%.5f m2 at %.3f %.3f %.3f" % (a, *p[0].calc_center_median()) for a, p in pieces)
        raise ValueError("%s: in pieces, %s" % (what, spots))
    return set(pieces[0][1])


def filled(faces):
    """With the specks it goes all the way round: a face tucked into a crease may look the other way."""
    faces, seen = set(faces), set()
    for f in list(faces):
        for e in f.edges:
            for g in e.link_faces:
                if g in faces or g in seen:
                    continue
                speck, size = [g], 0
                got = {g}
                for h in speck:
                    size += h.calc_area()
                    if size > 2e-4:
                        break
                    for x in {x for y in h.edges for x in y.link_faces} - got - faces:
                        got.add(x)
                        speck.append(x)
                seen |= got
                if size <= 2e-4:
                    faces |= got
    return faces


class Skin:
    def __init__(self, body, *more, blend=.09, turns=20):
        self.solids = [(o.get("hull") or "chassis", [v.co.copy() for v in o.data.vertices]) for o in (body, *more)]
        trees = []
        for o in (body, *more):
            dg = [v.co.copy() for v in o.data.vertices], [list(p.vertices) for p in o.data.polygons]
            trees.append(BVHTree.FromPolygons(*dg))
        for o in more:
            self.join(body, o)
        bm = bmesh.new()
        bm.from_mesh(body.data)
        names = [m.name for m in body.data.materials]
        for o in (body, *more):
            kit.parts.remove(o)
            bpy.data.objects.remove(o)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0008)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        if more:
            self.soften_joint(bm, trees, blend, turns)
        bm.normal_update()
        for k in ("src", "black", "mark"):  # before any face is remembered: a new layer loses them
            bm.faces.layers.int.new(k)
        bm.faces.index_update()
        src, self.black, self.mark = [bm.faces.layers.int[k] for k in ("src", "black", "mark")]
        self.corners, sharp = [], math.radians(38)
        for f in bm.faces:
            f[src] = f.index
            f[self.black] = int(names[min(f.material_index, len(names) - 1)] != "paint")
        for f in bm.faces:  # each corner's normal, before anything is cut
            got = []
            for v in f.verts:
                n = Vector()
                for g in v.link_faces:
                    if g.normal.angle(f.normal, 0) < sharp and g[self.black] == f[self.black]:
                        n += g.normal * g.calc_area()
                got.append(n.normalized() if n.length > 0 else f.normal.copy())
            self.corners.append(([v.co.copy() for v in f.verts], got))
        self.bm, self.src = bm, src
        self.tree = BVHTree.FromBMesh(bm)
        self.panels, self.features, self.handles = [], [], []

    @staticmethod
    def join(body, o):
        """Two closed shells into one. A cabin comes without an underside, so it gets one first."""
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(o.data)
        bm.free()
        before = body.data.copy()
        for solver in ("EXACT", "FLOAT", "weld", "EXACT", "FLOAT", "MANIFOLD"):  # each has shells it can't do
            if solver == "weld":  # a bevel leaves specks that keep a shell open
                Skin.weld(before), Skin.weld(o.data)
                continue
            body.data = before.copy()
            kit.modify(body, "BOOLEAN", operation="UNION", solver=solver, object=o)
            kit.apply(body)
            size = lambda me: [max(v.co[i] for v in me.vertices) - min(v.co[i] for v in me.vertices) for i in (0, 1)]
            bm = bmesh.new()
            bm.from_mesh(body.data)
            whole = bm.verts and all(len(e.link_faces) == 2 for e in bm.edges)
            bm.free()
            if whole and all(a > b - .002 for a, b in zip(size(body.data), size(before))):
                return
        raise ValueError("%s and %s don't join" % (body.name, o.name))

    @staticmethod
    def weld(me):
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0005)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=.0005)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()

    def soften_joint(self, bm, trees, blend, turns):
        """Where two shells meet there's a crease: melt it into a curve."""
        tag = {}
        for f in bm.faces:
            c = f.calc_center_median()
            d = [t.find_nearest(c)[3] or 0 for t in trees]
            tag[f] = d.index(min(d))
        seam = {v for e in bm.edges if len(e.link_faces) == 2 and tag[e.link_faces[0]] != tag[e.link_faces[1]] for v in e.verts}
        if not seam:
            return
        kd = KDTree(len(seam))
        for i, v in enumerate(seam):
            kd.insert(v.co, i)
        kd.balance()
        if turns:
            self.even_out(bm, kd, blend)
        near = {v: 1 - kd.find(v.co)[2] / blend for v in bm.verts}
        near = {v: w * w * (3 - 2 * w) for v, w in near.items() if w > 0}
        for _ in range(turns):
            to = {}
            for v, w in near.items():
                total, at = 0, Vector()
                for e in v.link_edges:
                    k = 1 / max(e.calc_length(), 1e-4)
                    at += e.other_vert(v).co * k
                    total += k
                to[v] = v.co.lerp(at / total, w * .6)
            for v, p in to.items():
                v.co = p
        if turns:
            self.fair(bm, near)

    @staticmethod
    def fair(bm, near):
        """The smoothest surface over a joint that carries on from what's round it: the one whose curve
        changes least. Averaging alone leaves ripples that show in the shine."""
        free = sorted((v for v in near if not v.is_boundary), key=lambda v: v.index)
        ring = {e.other_vert(v) for v in free for e in v.link_edges}
        known = sorted({e.other_vert(v) for v in ring for e in v.link_edges} | ring - set(free), key=lambda v: v.index)
        known = [v for v in known if v not in near]
        row = {v: i for i, v in enumerate(free + known)}
        n, m = len(free), len(row)
        flow, size = np.zeros((m, m)), np.full(m, 1e-9)
        for f in {f for v in row for f in v.link_faces if all(w in row for w in f.verts)}:
            v, big = f.verts, max(f.calc_area(), 1e-8)
            for k in range(3):
                a, b, c = v[k], v[k - 2], v[k - 1]  # an edge, and the corner across from it
                size[row[a]] += big / 3
                pull = min(8, max(.02, (a.co - c.co).dot(b.co - c.co) / (4 * big)))
                i, j = row[a], row[b]
                flow[i, j] -= pull
                flow[j, i] -= pull
                flow[i, i] += pull
                flow[j, j] += pull
        bend = flow[:n].copy() / size @ flow
        at = np.array([v.co for v in known])
        new = np.linalg.solve(bend[:, :n], -bend[:, n:] @ at)
        for v, p in zip(free, new):
            v.co = p

    @staticmethod
    def even_out(bm, kd, reach, size=JOINT):
        """Triangles of one size round a joint. The slivers it comes with would melt into ripples. Every step
        here leaves a closed surface closed."""
        close = lambda e: kd.find((e.verts[0].co + e.verts[1].co) / 2)[2] < reach
        whole = lambda e: len(e.link_faces) == 2
        opposite = lambda e: [next(v for v in f.verts if v not in e.verts) for f in e.link_faces]
        around = lambda v: {e.other_vert(v) for e in v.link_edges}
        for _ in range(4):
            long = sorted((e for e in bm.edges if e.calc_length() > size * 1.35 and whole(e) and close(e)), key=lambda e: -e.calc_length())
            for e in long:
                tips = opposite(e)
                v = bmesh.utils.edge_split(e, e.verts[0], .5)[1]
                for t in tips:
                    bmesh.utils.face_split(next(f for f in v.link_faces if t in f.verts and len(f.verts) == 4), v, t)
            short, busy = {}, set()
            for e in sorted((e for e in bm.edges if e.calc_length() < size * .5 and whole(e) and close(e)), key=lambda e: e.calc_length()):
                a, b = e.verts
                na, nb = around(a), around(b)
                if len(na & nb) != 2 or (na | nb) & busy:  # it would fold, or a neighbour's just moved
                    continue
                busy |= na | nb
                a.co = (a.co + b.co) / 2
                short[b] = a
            bmesh.ops.weld_verts(bm, targetmap=short)
            for e in [e for e in bm.edges if whole(e) and close(e)]:
                if not (e.is_valid and whole(e)):
                    continue
                (a, b), (c, d) = e.verts, opposite(e)
                corner = lambda v: (a.co - v.co).angle(b.co - v.co, 0)
                f, g = e.link_faces
                f.normal_update(), g.normal_update()
                if corner(c) + corner(d) > math.pi + .02 and f.normal.angle(g.normal, 0) < .35 and d not in around(c):
                    bmesh.utils.edge_rotate(e)
        bm.verts.index_update()
        bm.normal_update()

    # What's cut --------------------------------------------------------------------------
    def _sides(self, poly, axis, both, mirror):
        if mirror:
            return [("", whole(poly, axis), axis)]
        out = [("_left" if both else "", list(poly), axis)]
        if both:
            out.append(("_right", *mirrored(poly, axis)))
        return out

    def grown(self, poly, axis, d):
        """The outline moved out by d as measured on the car: seen along its axis that's less where the car
        leans away, or a gap would widen there."""
        if axis == "through" or not d:
            return grow(poly, d)
        if area(poly) < 0:
            poly = poly[::-1]
        way, out, n = WAY[axis], [], len(poly)
        step = lambda q: self.point(axis, q) - self.point(axis, (0, 0))
        mid = self.depth(poly, axis)
        thin = []
        for i, p in enumerate(poly):
            a, b = Vector(poly[i - 1]), Vector(poly[(i + 1) % n])
            along = (b - a).normalized()
            across = Vector((along.y, -along.x))
            normal = Vector()
            for q in (p, *(tuple(Vector(p) + (along * k + across * j) * .012) for k, j in ((1, 0), (-1, 0), (0, 1), (0, -1)))):
                at, m = self.tree.ray_cast(self.point(axis, q) + way * (mid - 2 - self.point(axis, q).dot(way)), way)[:2]
                if at and abs(at.dot(way) - mid) < .6:
                    normal += m
            lean = -normal.normalized().dot(way) if normal.length else 0
            if lean < .15:
                thin.append(None)
                continue
            normal.normalize()
            on = lambda v: v + way * (v.dot(normal) / lean)
            e, s = on(step(along)).normalized(), on(step(across))
            thin.append(1 / max(1, (s - e * s.dot(e)).length))
        known = [t for t in thin if t]
        thin = [t or min(known, default=1) for t in thin]
        thin = [(thin[i - 1] + 2 * t + thin[(i + 1) % n]) / 4 for i, t in enumerate(thin)]
        far = grow(poly, 1)
        return [tuple(Vector(p) + (Vector(q) - Vector(p)) * d * t) for p, q, t in zip(poly, far, thin)]

    def panel(self, name, poly, axis, both=False, mirror=False, r=.03, hinge=None, far=.6, mat="paint"):
        """mat: what it's painted. both: one each side. mirror: poly is a half outline, closed over the middle."""
        for side, p, ax in self._sides(poly, axis, both, mirror):
            p = finely(fillet(p, r), .12)
            h = hinge and Vector((hinge[0], hinge[1] * (-1 if side == "_right" else 1), hinge[2]))
            self.panels.append(dict(name=name, side=side, poly=p, axis=ax, far=far, gap=GAP if kit.apart else FAR_GAP, hinge=h, mat=mat))

    def feature(self, poly, axis, mat, depth, both=False, mirror=False, r=.02, far=.6, wall="black", rim=0, solo=None):
        for side, p, ax in self._sides(poly, axis, both, mirror):
            p = fillet(p, r)
            if rim:
                p = finely(p, .15)
                self.features.append(dict(rim=True, poly=self.grown(p, ax, rim), axis=ax, mat="black", depth=.002, wall="black", far=far, solo=None))
            self.features.append(dict(poly=p, axis=ax, mat=mat, depth=depth, wall=wall, far=far, solo=solo))

    def glass(self, poly, axis, rim=.013, r=.035, **k):
        self.feature(poly, axis, "glass", .006, rim=rim, r=r, **k)

    def pocket(self, poly, axis, mat="black", depth=.03, **k):
        self.feature(poly, axis, mat, depth, **k)

    def seam(self, poly, axis, both=False, mirror=False, r=.02):
        """A shut line round something that stays on, such as a lamp's lid."""
        wide = .007 if kit.apart else FAR_GAP
        for side, p, ax in self._sides(poly, axis, both, mirror):
            p = finely(fillet(p, r), .12)
            for q, mat, depth in ((self.grown(p, ax, wide / 2), "seam", .010), (self.grown(p, ax, -wide / 2), "paint", 0)):
                self.features.append(dict(poly=q, axis=ax, mat=mat, depth=depth, wall="seam", far=.6, solo=None))

    def insert(self, poly, axis, mat, depth=.003, name=None, **k):
        """A piece of its own, its face this far under the skin. The pocket stays whole behind it. name: the
        part it is, such as "turn_front"."""
        self.feature(poly, axis, mat, depth, solo=name or kit._label or True, **k)

    def popup(self, poly, angle=28, up=False):
        """A headlight that pops up, one each side: a lid seen from the top, which turns about its back edge, on
        a housing with the lamp across its whole front. It lies shut, and opens by `angle`. up: open in the
        garage's model, where nothing moves."""
        x = min(p[0] for p in poly)
        back = [p[1] for p in poly if p[0] < x + .05]
        y = sum(back) / len(back)
        z = self.tree.ray_cast(Vector((x, y, 9)), Vector((0, 0, -1)))[0].z
        self.panel("popup", poly, "top", both=True, r=.025, hinge=(x, y, z - .01))
        for p in self.panels[-2:]:
            p["angle"], p["up"] = angle, up

    def housing(self, p):
        """What's under a pop-up's lid, made as it stands when open, with upright walls, then shut with it."""
        turn = Matrix.Rotation(-math.radians(p["angle"]), 4, "Y")
        turn = Matrix.Translation(p["hinge"]) @ turn @ Matrix.Translation(-p["hinge"])
        back = turn.inverted() if kit.apart else Matrix()
        down = lambda x, y: self.tree.ray_cast(Vector((x, y, 9)), Vector((0, 0, -1)))[0]
        edge = finely(grow(p["poly"], -.012), .03)
        top, low = [], []
        for x, y in edge:
            at = turn @ (down(x, y) - Vector((0, 0, .010)))
            under = down(at.x, at.y)
            top.append(at)
            low.append(Vector((at.x, at.y, min(at.z - .004, under.z - .03))))
        n = len(edge)
        faces = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        kit.label("popup")
        kit.add([back @ v for v in top + low], faces + [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))], "paint")
        # The front, from one side to the other: a dark frame with the lamp in it.
        ys = [v.y for v in top]
        a, b = min(ys), max(ys)
        across = [a + .016 + (b - a - .032) * i / 8 for i in range(9)]

        def front(y):
            best = None
            for v, w in zip(top, top[1:] + top[:1]):
                if (v.y - y) * (w.y - y) <= 0 and abs(v.y - w.y) > 1e-6:
                    q = v.lerp(w, (y - v.y) / (w.y - v.y))
                    best = q if best is None or q.x > best.x else best
            return best
        for name, mat, side, high, out in (("popup", "black", 0, .008, .004), ("headlight", "lens", .010, .018, .010)):
            pts = []
            for y in across:
                y = max(across[0] + side, min(across[-1] - side, y))
                q = front(y)
                foot = down(q.x + .01, y).z + (.012 if side else -.01)
                pts.append((q, foot, high))
            v = [Vector((q.x + d, q.y, z)) for q, foot, h in pts for d in (-.012, out) for z in (q.z - h, foot)]
            f = [(0, 1, 3, 2), (len(v) - 4, len(v) - 2, len(v) - 1, len(v) - 3)]
            for i in range(0, len(v) - 4, 4):
                f += [(i + 2, i + 3, i + 7, i + 6), (i, i + 4, i + 5, i + 1), (i, i + 2, i + 6, i + 4), (i + 1, i + 5, i + 7, i + 3)]
            kit.label(name)
            kit.add([back @ c for c in v], f, mat)
        kit.label()
        return turn

    def lamp(self, poly, axis, mat="lens", rim=.012, both=True, name=None, **k):
        """One lamp in a dark housing of its own."""
        self.pocket(grow(poly, rim), axis, "trim", .014, both=both, **k)
        self.insert(poly, axis, mat, both=both, name=name, **k)

    def paint(self, poly, axis, mat, both=True, far=.9):
        """A stripe: the skin itself in another colour. It comes before whatever it runs up to."""
        self.feature(poly, axis, mat, 0, both=both, far=far, r=0, wall="seam")
        for k in self.features[-2 if both else -1:]:
            k["stripe"] = True

    def handle(self, x, z, label="door", mat="paint"):
        """A door's handle, over a shallow scoop in the door, one each side."""
        self.pocket([(x - .062, z - .018), (x + .062, z - .018), (x + .062, z + .020), (x - .062, z + .020)], "left", "black", .010, both=True, r=.015)
        self.handles.append((x, z, label, mat))

    def rally_face(self, out=0):
        """4WD MONSTER's and BOXER's. out: how much further out the corners of this nose are."""
        at = lambda poly: [(a - out, z) for a, z in poly]
        # Two lamps in one housing: the main one across the front, and the one round the corner.
        self.pocket(at([(-1.245, .545), (-.725, .560), (-.76, .675), (-1.24, .655)]), "corner", "trim", .014, both=True, r=.012)
        self.insert(at([(-1.230, .558), (-.970, .565), (-.970, .656), (-1.226, .643)]), "corner", "lens", both=True, r=.012)
        self.insert(at([(-.958, .566), (-.745, .573), (-.773, .663), (-.958, .656)]), "corner", "amber", both=True, r=.012)
        self.pocket([(0, .572), (.30, .572), (.345, .642), (0, .646)], "front", mirror=True)
        self.pocket([(0, .262), (.395, .262), (.395, .498), (0, .498)], "front", depth=.035, mirror=True)
        self.pocket([(.45, .285), (.64, .285), (.64, .41), (.465, .41)], "front", both=True)
        kit.label("fog")
        self.insert([(.585 + .042 * math.cos(math.tau * i / 20), .348 + .042 * math.sin(math.tau * i / 20)) for i in range(20)], "front", "lens", .010, both=True, r=0)
        kit.label()

    # Cutting -----------------------------------------------------------------------------
    def cut(self, poly, axis, far):
        """Every edge of the outline, into the faces it lies on. Returns the faces inside it."""
        bm, flat, way = self.bm, FLAT[axis], WAY[axis]
        lo = [min(p[i] for p in poly) - .002 for i in (0, 1)]
        hi = [max(p[i] for p in poly) + .002 for i in (0, 1)]
        boxes = {}

        def look(f):
            if not f.is_valid:
                return
            f.normal_update()
            if (axis != "through" and (f[self.black] or f.normal.dot(way) > -.06)):
                return
            q = [flat(v.co) for v in f.verts]
            b = min(p[0] for p in q), min(p[1] for p in q), max(p[0] for p in q), max(p[1] for p in q)
            if b[0] <= hi[0] and b[2] >= lo[0] and b[1] <= hi[1] and b[3] >= lo[1]:
                boxes[f] = b
        reach = self.longest + .01  # quicker than a look at every face
        x0, x1, y0, y1 = lo[0] - reach, hi[0] + reach, lo[1] - reach, hi[1] + reach
        for f in bm.faces:
            x, y = flat(f.verts[0].co)
            if x0 < x < x1 and y0 < y < y1:
                look(f)
        if axis != "through":
            mid = self.depth(poly, axis)
            boxes = {f: b for f, b in boxes.items() if abs(f.calc_center_median().dot(way) - mid) < far}
        for a, b in zip(poly, poly[1:] + poly[:1]):
            if math.dist(a, b) < 1e-5:
                continue
            x0, x1, y0, y1 = min(a[0], b[0]) - 1e-4, max(a[0], b[0]) + 1e-4, min(a[1], b[1]) - 1e-4, max(a[1], b[1]) + 1e-4
            hit = [f for f, q in boxes.items() if f.is_valid and q[0] <= x1 and q[2] >= x0 and q[1] <= y1 and q[3] >= y0]
            if not hit:
                continue
            # A plane holding the edge and the axis: its normal is flat across the outline.
            n2 = (b[1] - a[1], a[0] - b[0])
            normal = Vector(self.lift(axis, n2)).normalized()  # or the snapping distance grows on short edges
            on = self.point(axis, a)
            geom = list({v for f in hit for v in f.verts}) + list({e for f in hit for e in f.edges}) + hit
            got = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-4, plane_co=on, plane_no=normal)
            for e in got["geom_cut"]:
                if isinstance(e, bmesh.types.BMEdge):
                    for f in e.link_faces:
                        look(f)
        return {f for f in boxes if f.is_valid and inside(poly, flat(f.calc_center_median()))}

    def depth(self, poly, axis):
        """How far along its axis an outline lands on the car: the middle one of a few rays."""
        way = WAY[axis]
        x, y = [sum(p[i] for p in poly) / len(poly) for i in (0, 1)]
        found = []
        for p in [(x, y)] + [((x + a) / 2, (y + b) / 2) for a, b in poly] + grow(poly, -.01):  # the last for a bent band
            if inside(poly, p):
                hit = self.tree.ray_cast(self.point(axis, p) - way * 9, way)[0]
                if hit:
                    found.append(hit.dot(way))
        assert found, "an outline at %.2f %.2f, %s, misses the car" % (*poly[0], axis)
        return sorted(found)[len(found) // 2]

    @staticmethod
    def lift(axis, n):
        """The normal in space of a line across an outline."""
        a, b = n
        return {"top": (a, b, 0), "left": (a, 0, b), "right": (a, 0, b), "through": (a, 0, b), "front": (0, a, b), "back": (0, a, b),
                "corner": (-a * H, a * H, b), "other corner": (-a * H, -a * H, b), "quarter": (b, a, b)}[axis]

    @staticmethod
    def point(axis, p):
        a, b = p
        return Vector({"top": (a, b, 0), "left": (a, 0, b), "right": (a, 0, b), "through": (a, 0, b), "front": (0, a, b), "back": (0, a, b),
                "corner": (-a * H, a * H, b), "other corner": (-a * H, -a * H, b), "quarter": (0, a, b - 2)}[axis])

    def done(self):
        bm = self.bm
        self.longest = max(e.calc_length() for e in bm.edges)
        # Cut everything first: a face cut later keeps no mark from before, so marks come after.
        jobs = []
        for p in self.panels:
            p["outer"], p["inner"] = [self.grown(p["poly"], p["axis"], d * p["gap"] / 2) for d in (1, -1)]
            jobs += [(p["outer"], p), (p["inner"], p)]
        jobs += [(f["poly"], f) for f in self.features]
        for poly, k in jobs:
            self.cut(poly, k["axis"], k["far"])
        bm.normal_update()
        self.tidy()
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
        bm.verts.index_update()
        bm.faces.index_update()
        bm.normal_update()
        self.found = {}
        faces = list(bm.faces)
        part, ring, level = {}, set(), {}
        solo = []
        for i, p in enumerate(self.panels):
            for f in self.on(p, 1):
                part[f] = i
        for p in self.panels:
            ring |= self.on(p) - self.on(p, 1)
        for f in ring:
            part.pop(f, None)
        self.crowded(ring)
        for k in self.features:
            got = self.on(k) if k.get("stripe") else one(self.on(k), "%s at %.2f %.2f" % (k["mat"], *k["poly"][0]))
            if k["solo"]:
                solo.append((k, got - ring))
            else:
                for f in got - ring:
                    level[f] = (k["depth"], k["mat"], k["wall"])
        plain = {f: (0, "black" if f[self.black] else "paint", "seam") for f in faces}
        for f, i in part.items():
            if not f[self.black]:
                plain[f] = (0, self.panels[i]["mat"], "seam")
        plain.update(level)
        # How each corner is lit, and which way is in.
        self.light = {f: self.lit(f) for f in faces}
        self.inward = {}
        for v in bm.verts:
            n = Vector()
            for f in [f for f in v.link_faces if not f[self.black]] or v.link_faces:
                n += self.light[f][list(f.verts).index(v)] * f.calc_area()
            self.inward[v] = n.normalized() if n.length > 0 else Vector((0, 0, 1))
        if not kit.apart:  # the garage's: nothing opens, so shallow things lie flush and only mouths are deep
            for f in ring:
                plain[f] = (0, "seam", "seam")
            for k, got in solo:
                plain.update({f: (0, k["mat"], k["wall"]) for f in got})
            lids = []
            for i, p in enumerate(self.panels):
                if p.get("up"):
                    lid = {f: plain[f] for f, q in part.items() if q == i}
                    plain.update({f: (.03, "black", "black") for f in lid})
                    lids.append((p, lid))
            made = [self.sheet({f: (d if d > SHALLOW else 0, m, w) for f, (d, m, w) in plain.items()}, "body")]
            for p, lid in lids:
                self.sheet(lid, "lid").data.transform(self.housing(p))
            self.finish()
            return made
        pan = {}
        for i, p in enumerate(self.panels):
            pan[i] = max([.028] + [level[f][0] + .012 for f, q in part.items() if q == i and f in level])
        deepest = max(pan.values(), default=.028)
        under = {f: (pan[part[f]], "black", "seam") for f in part}
        hidden = set(under)
        under.update({f: (self.floor(f, part, pan, deepest), "seam", "seam") for f in ring})
        kit.label()
        made = [self.sheet({f: under.get(f) or plain[f] for f in faces}, "body", under=hidden)]
        for i, p in enumerate(self.panels):
            mine = {f: plain[f] for f in one([f for f, q in part.items() if q == i], p["name"] + p["side"])}
            kit.label(p["name"])
            o = self.sheet(mine, p["name"] + p["side"])
            if p["hinge"]:
                o["hinge"] = tuple(p["hinge"])
            if "angle" in p:
                o["angle"] = p["angle"]
                self.housing(p)
            made.append(o)
        for k, got in solo:
            kit.label("" if k["solo"] is True else k["solo"])
            o = self.sheet({f: (k["depth"], k["mat"], k["wall"]) for f in got}, k["mat"], k["depth"] + .008, k["mat"], mat=k["mat"])
            made.append(o)
        self.finish()
        return made

    def crowded(self, ring):
        """A window's seal with a panel's gap in it, or with too little paint between them to be seen."""
        if not ring:
            return
        kd = KDTree(3 * len(ring))
        for i, f in enumerate(ring):
            for j, v in enumerate(f.verts):
                kd.insert(v.co, 3 * i + j)
        kd.balance()
        for k in self.features:
            if k.get("rim"):
                d, v = min(((kd.find(v.co)[2], v) for f in self.on(k) for v in f.verts), key=lambda x: x[0])
                if d < CLEAR:
                    kit.faults.append("a gap %.0f mm from the seal at %.2f %.2f %.2f" % (d * 1000, *v.co))

    def finish(self):
        """The door handles, and what's left to tidy away."""
        bm = self.bm
        kit.label()
        kit.solids += self.solids
        for x, z, name, mat in self.handles:
            at = [kit.Vector((x + d, 3, z + .004)) for d in (-.055, .055)]
            tree = BVHTree.FromBMesh(bm)
            y = [tree.ray_cast(p, kit.Vector((0, -1, 0)))[0].y for p in at]
            kit.label(name)
            for s in (1, -1):
                v = [(p.x, s * (k + o), p.z + h) for p, k in zip(at, y) for o in (-.012, .010) for h in (-.008, .010)]
                kit.bevel(kit.add(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], mat), .005)
        kit.label()
        bm.free()

    def floor(self, f, part, pan, deepest):
        near = [pan[part[g]] for e in f.edges for g in e.link_faces if g in part]
        return max(near) if near else .028 if deepest == .028 else self._far(f, part, pan)

    def _far(self, f, part, pan):
        c = f.calc_center_median()
        if not hasattr(self, "_near"):
            self._near = [(g.calc_center_median(), i) for g, i in part.items()]
        return pan[min(self._near, key=lambda k: (k[0] - c).length_squared)[1]]

    def tidy(self):
        """Cuts run on past their outlines, to the end of each face. Take back what divides nothing."""
        bm = self.bm
        of = {f: [] for f in bm.faces}
        shapes = [(q, p) for p in self.panels for q in (p["outer"], p["inner"])] + [(f["poly"], f) for f in self.features]
        for i, (poly, k) in enumerate(shapes):
            for f in self.marked(poly, k):
                of[f].append(i)
        keys = {}
        mark = self.mark
        for f, on in of.items():
            f[mark] = keys.setdefault(tuple(on), len(keys))
        self.shape = {id(k["poly"]) if "outer" not in k else (id(k), n % 2): n for n, (_, k) in enumerate(shapes)}
        groups = {}
        for f in bm.faces:
            groups.setdefault((f[self.src], f[mark]), []).append(f)
        for g in groups.values():
            going = len(g) > 1
            while going:
                going = False
                for f in list(g):
                    if not f.is_valid:
                        continue
                    for e in list(f.edges):
                        h = next((x for x in e.link_faces if x != f and any(x == y for y in g)), None)
                        if not h:
                            continue
                        same = [x for x in f.edges if h in x.link_faces]
                        both = {v for v in f.verts if v in h.verts}
                        # One unbroken run of edges between them, or joining would leave a hole.
                        if len(both) != len(same) + 1:
                            continue
                        new = bmesh.utils.face_join([f, h])
                        if new:
                            gone = {id(f), id(h)}
                            g[:] = [x for x in g if x.is_valid and id(x) not in gone and x != new] + [new]
                            going = True
                            break
                    if going:
                        break
        for v in list(bm.verts):
            if v.is_valid and len(v.link_edges) == 2 and all(len(f.verts) > 3 for f in v.link_faces):
                ends = [e.other_vert(v) for e in v.link_edges]
                if bm.edges.get(ends):  # they'd get two edges between them
                    continue
                a, b = [w.co - v.co for w in ends]
                if a.length < 1e-7 or b.length < 1e-7 or a.angle(b) > math.pi - .002:
                    bmesh.utils.vert_collapse_edge(v, v.link_edges[0])
        self.keys = {n: set(on) for on, n in keys.items()}

    def on(self, k, which=0):
        """The faces inside a shape, once they're marked. which: 0 a panel's outer line, 1 its inner."""
        n = self.shape[(id(k), which) if "outer" in k else id(k["poly"])]
        if n not in self.found:
            self.found[n] = filled(f for f in self.bm.faces if n in self.keys[f[self.mark]])
        return self.found[n]

    def marked(self, poly, k):
        flat, way, axis = FLAT[k["axis"]], WAY[k["axis"]], k["axis"]
        got = []
        for f in self.bm.faces:
            if f[self.black] or (axis != "through" and f.normal.dot(way) > -.06):
                continue
            c = f.calc_center_median()
            if inside(poly, flat(c)):
                got.append((c.dot(way), f))
        if axis == "through" or not got:
            return {f for _, f in got}
        mid = self.depth(poly, k["axis"])
        return {f for d, f in got if abs(d - mid) < k["far"]}

    def lit(self, f):
        at, n = self.corners[f[self.src]]
        return [barycentric_transform(v.co, *at, *n).normalized() for v in f.verts]

    def sheet(self, levels, name, edge=EDGE, wall="seam", under=(), mat=None):
        """A part: its faces at their depths, walls between those, and its edge turned in."""
        verts, index, faces, mats, light = [], {}, [], [], []

        def corner(v, d):
            key = v, round(d, 5)
            if key not in index:
                index[key] = len(verts)
                verts.append(v.co - self.inward[v] * d)
            return index[key]

        def quiet(some, flip, angle=12):
            """Faces hardly ever seen, in fewer triangles, but never 4 mm from where they were: they'd come
            through a curved door."""
            if not some:
                return []
            pb = bmesh.new()
            back, to = [], {}
            for ids in some:
                for i in ids:
                    if i not in to:
                        to[i] = pb.verts.new(verts[i])
                        back.append(i)
                pb.faces.new([to[i] for i in (reversed(ids) if flip else ids)])
            pb.verts.index_update()
            pb.normal_update()
            inner = [v for v in pb.verts if not v.is_boundary]
            number = {v: i for i, v in zip(back, pb.verts)}
            if angle > 1:
                bmesh.ops.dissolve_limit(pb, angle_limit=math.radians(angle), verts=inner, edges=[e for e in pb.edges if not e.is_boundary])
            bmesh.ops.triangulate(pb, faces=pb.faces)
            out = [[number[v] for v in f.verts] for f in pb.faces]
            tree = BVHTree.FromBMesh(pb)
            pb.free()
            if angle > 1 and max(tree.find_nearest(verts[i])[3] for i in back) > .004:
                return quiet(some, flip, angle / 2)
            return out

        def put(ids, mat, normals=None):
            faces.append(ids)
            mats.append(mat)
            if normals is None:
                a, b, c = [verts[i] for i in ids[:3]]
                n = (b - a).cross(c - a)
                normals = [n.normalized() if n.length > 1e-12 else Vector((0, 0, 1))] * len(ids)
            light.extend(normals)
        back = max(d for d, _, _ in levels.values()) + (.004 if edge > .01 else .001)
        back = max(back, edge)
        hidden = []
        for f, (d, mat, side) in levels.items():
            ids = [corner(v, d) for v in f.verts]
            if f in under:
                hidden.append(ids)
            else:
                put(ids, mat, self.light[f])
            for l in f.loops:
                a, b = l.vert, l.link_loop_next.vert
                others = [g for g in l.edge.link_faces if g is not f]
                g = others[0] if others else None
                to = levels.get(g)
                if to is None:
                    low, m = back, wall
                elif to[0] > d + 1e-6:
                    low, m = to[0], to[2]
                else:
                    continue
                # Down one side and up the other, through whatever depths others meet it at.
                on = lambda v: sorted({levels[h][0] for h in v.link_faces if h in levels and d + 1e-6 < levels[h][0] < low - 1e-6})
                ids = [corner(b, d), corner(a, d), *[corner(a, k) for k in on(a)], corner(a, low), corner(b, low),
                       *[corner(b, k) for k in reversed(on(b))]]
                n = (verts[ids[1]] - verts[ids[0]]).cross(verts[corner(a, low)] - verts[ids[0]])
                put(ids, m, [n.normalized() if n.length > 1e-12 else self.inward[a]] * len(ids))
        got = quiet(hidden, False) if kit.apart else []
        for ids in got:
            put(ids, "black")
        if name != "body" and kit.apart:
            behind = [[corner(v, back) for v in f.verts] for f in levels]
            for ids in quiet(behind, True):
                put(ids, wall)
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in verts], [], faces)
        names = sorted(set(mats))
        for m in names:
            me.materials.append(bpy.data.materials[m])
        for p, m in zip(me.polygons, mats):
            p.material_index, p.use_smooth = names.index(m), True
        assert len(me.loops) == len(light)
        me.normals_split_custom_set([tuple(n) for n in light])
        o = bpy.data.objects.new(name, me)
        o["wheel"], o["mat"], o["decal"], o["label"], o["lit"] = False, mat or "paint", False, kit._label, True
        bpy.context.scene.collection.objects.link(o)
        kit.parts.append(o)
        return o
