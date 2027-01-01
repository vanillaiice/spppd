"""A wide, heavy, round-shouldered hypercar: a teardrop cab inside a big dark hoop on each side."""
import math

import kit
from mathutils import Vector
from kit import both, cabin as make_cabin, half, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.46, 2.00), "cut"
ENGINE = "rear"
AXLES = (1.318, -1.392)


def hit(x, z=None, y=None):
    """Where the surface is, looking in from the side at height z, or down at y."""
    if y is None:
        return kit._tree.ray_cast(Vector((x, 5, z)), Vector((0, -1, 0)))[0]
    return kit._tree.ray_cast(Vector((x, y, 5)), Vector((0, 0, -1)))[0]


def build():
    #     x     sill  wide  low  mid  shoulder w    deck
    rows = [(2.23, .48, .60, .22, .40, .52, .48, .52), (2.15, .68, .82, .15, .43, .62, .64, .59),
            (1.88, .82, .95, .13, .47, .73, .76, .66), (1.32, .87, 1.0, .13, .52, .87, .80, .75),
            (.85, .85, .955, .13, .52, .87, .76, .80), (.30, .82, .895, .13, .50, .83, .74, .83),
            (-.40, .82, .885, .14, .50, .83, .72, .86), (-.90, .86, .96, .15, .55, .90, .76, .89),
            (-1.40, .89, 1.0, .17, .60, .95, .80, .91), (-1.85, .86, .975, .22, .62, .93, .80, .91),
            (-2.12, .80, .92, .28, .62, .87, .76, .87), (-2.23, .70, .84, .34, .62, .82, .70, .83)]
    body = shell([half(r) for r in rows])
    base = [(.99, 0, .79), (.92, .40, .79), (.68, .60, .79), (.22, .67, .80), (-.34, .65, .82), (-.84, .50, .85), (-1.24, .27, .87), (-1.40, 0, .87)]
    roof = [(.26, 0, 1.175), (.23, .28, 1.17), (.12, .42, 1.165), (-.08, .46, 1.16), (-.36, .45, 1.155), (-.58, .36, 1.145), (-.74, .22, 1.13), (-.80, 0, 1.135)]
    cabin = make_cabin(base, roof, 1.21)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.46, 2.00)
    body["half"] = 1.0
    kit.arches(body, AXLES, .415, .31)
    kit.surface()

    # A raised spine down the roof and the engine cover.
    xs = [.20, .05, -.15, -.35, -.55, -.75, -.95, -1.15, -1.35, -1.55, -1.75, -1.95]
    top = [(x, hit(x, y=.001).z) for x in xs]
    prism([(x, z + .04) for x, z in top] + [(x, z - .05) for x, z in top[::-1]], "y", -.032, .032, "black", edge=.008)
    kit.label("wing")
    # A wide black wing just above the tail.
    prism([(-1.80, .86), (-1.92, 1.03), (-2.02, 1.03), (-1.98, .86)], "y", .42, .50, "black", edge=.008, both=True)
    prism([(-1.84, 1.02), (-1.86, 1.05), (-2.10, 1.085), (-2.12, 1.05), (-1.98, 1.005)], "y", -.86, .86, "black", edge=.010)
    kit.label("mirror")
    # Mirrors.
    for s in (1, -1):
        prism([(.60, .90), (.58, .99), (.66, 1.01), (.76, .96), (.76, .90)], "y", s * .84, s * 1.03, edge=.025)
        kit.tube([(.68, s * .62, .86), (.68, s * .87, .93)], .022, "black", 8)
    kit.label("splitter")
    # Splitter.
    prism([(2.00, 0), (2.00, .74), (2.16, .68), (2.27, .42), (2.28, 0)], "z", .12, .165, "black", both=True)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    for y in (.50, .74):
        for s in (1, -1):
            kit.tube([(-2.06, s * y, .42), (-2.28, s * y, .42)], .065, "chrome", 12)
            kit.tube([(-2.27, s * y, .42), (-2.286, s * y, .42)], .048, "black", 12)
    kit.wheels(AXLES, 1.72, .36, .28, 28, 6)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.08, 0), (2.06, .24), (1.85, .33), (1.12, .50), (1.035, .46), (1.05, 0)], "top", mirror=True, r=.06, hinge=(1.04, 0, .79))
    s.panel("door", [(.66, .345), (.75, .52), (.72, .78), (.65, .875), (.25, 1.065), (.10, 1.062), (-.05, 1.045), (-.27, 1.038), (-.27, .345)], "left", both=True, r=.04,
            hinge=(.73, .88, .6))
    s.panel("bumper_rear", [(-1.76, 0), (-1.76, .605), (-2.6, .605), (-2.6, 0)], "through", r=0)
    s.pocket([(1.02, 0), (.97, .40), (.85, .51), (.73, .49), (.68, .43), (.72, 0)], "top", "black", .004, mirror=True, r=.05)
    s.glass([(.87, 0), (.83, .31), (.69, .45), (.30, .34), (.31, 0)], "top", mirror=True, r=.05)
    s.glass([(.54, .89), (.22, 1.018), (.05, 1.018), (-.225, 1.0), (-.225, .89)], "left", both=True)
    s.glass([(-.32, .89), (-.32, .995), (-.52, .965), (-.67, .90)], "left", both=True, r=.02)
    s.glass([(-.86, 0), (-.86, .20), (-1.01, .14), (-1.03, 0)], "top", mirror=True)
    # The hoop: a flat band from the roof pillar round behind the door and forward along the sill.
    path = [(.10, 1.118), (-.05, 1.125), (-.30, 1.115), (-.55, 1.07), (-.74, .98), (-.86, .86),
            (-.91, .72), (-.89, .56), (-.81, .42), (-.66, .32), (-.46, .27), (-.10, .255), (.35, .255), (.80, .26)]
    outer, inner = [], []
    for i, (x, z) in enumerate(path):
        (ax, az), (bx, bz) = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        long = math.hypot(bx - ax, bz - az)
        nx, nz = (bz - az) / long, (ax - bx) / long
        w = .055 if 3 < i < len(path) - 1 else .026
        outer.append((x + nx * w, z + nz * w)), inner.append((x - nx * w, z - nz * w))
    s.pocket([(-.52, .80), (-.755, .78), (-.785, .58), (-.66, .42), (-.55, .52)], "left", depth=.05, both=True, r=.05)
    for x, w in ((-1.18, .40), (-1.40, .42), (-1.62, .40)):
        s.pocket([(x, .11), (x, w), (x - .10, w - .02), (x - .10, .11)], "top", depth=.02, both=True, r=.015)
    # A horseshoe grille in a chrome rim.
    s.pocket([(0, .20), (.20, .215), (.235, .36), (.19, .50), (.11, .555), (0, .565)], "front", "chrome", .003, mirror=True, r=.04)
    s.pocket([(0, .235), (.170, .245), (.197, .36), (.158, .475), (.09, .52), (0, .53)], "front", "black", .03, mirror=True, r=.04)
    s.pocket([(.34, .21), (.72, .25), (.75, .41), (.46, .36)], "front", both=True)
    # Four small square lamps a side in a slim row.
    s.pocket([(-1.245, .455), (-.835, .500), (-.845, .590), (-1.235, .540)], "corner", "trim", .014, both=True, r=.02)
    for i in range(4):  # the outermost is the turn signal
        a, z = -1.230 + i * .0985, .470 + i * .0108
        s.insert([(a, z), (a + .085, z + .009), (a + .083, z + .072), (a + .003, z + .061)], "corner", "amber" if i == 3 else "lens", both=True, r=.008)
    # One red bar right across the tail.
    s.pocket([(0, .490), (.81, .490), (.77, .665), (0, .665)], "quarter", "trim", .012, mirror=True)
    s.insert([(0, .508), (.79, .508), (.755, .647), (0, .647)], "quarter", "red", mirror=True, r=.015)
    s.insert([(.655, .520), (.772, .520), (.747, .635), (.655, .635)], "quarter", "amber", .001, both=True, r=.01)
    s.pocket([(0, .34), (.78, .36), (.74, .565), (0, .565)], "back", mirror=True)
    s.done()
    kit.surface()
    both(outer + inner[::-1], "left", "black", far=.9, lift=.008, grid=.03)
    line([(2.04, 0), (1.09, 0)], "top", w=.022, mirror=False)
    kit.label()
