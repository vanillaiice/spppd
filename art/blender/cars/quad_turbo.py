"""A wide, heavy, round-shouldered hypercar: a teardrop cab inside a big dark hoop on each side."""
import math

import kit
from mathutils import Vector
from kit import across, both, cabin as make_cabin, half, line, prism, shell

SIZE, LOOK = (4.46, 2.00), "cut"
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
    # A wide black wing just above the tail.
    prism([(-1.80, .86), (-1.92, 1.03), (-2.02, 1.03), (-1.98, .86)], "y", .42, .50, "black", edge=.008, both=True)
    prism([(-1.84, 1.02), (-1.86, 1.05), (-2.10, 1.085), (-2.12, 1.05), (-1.98, 1.005)], "y", -.86, .86, "black", edge=.010)
    # Mirrors.
    for s in (1, -1):
        prism([(.60, .90), (.58, .99), (.66, 1.01), (.76, .96), (.76, .90)], "y", s * .84, s * 1.03, edge=.025)
        kit.tube([(.68, s * .62, .86), (.68, s * .87, .93)], .022, "black", 8)
    # Splitter.
    prism([(2.00, 0), (2.00, .74), (2.16, .68), (2.27, .42), (2.28, 0)], "z", .12, .165, "black", both=True)
    kit.surface(body, cabin)
    # Glass.
    across([(.90, 0), (.85, .36), (.68, .52), (.29, .39), (.30, 0)], "top", "glass", soft=1)
    both([(.54, .885), (.23, 1.05), (-.22, 1.065), (-.22, .885)], "left", "glass", lift=.012)
    both([(-.28, .885), (-.28, 1.06), (-.52, 1.03), (-.74, .90)], "left", "glass", lift=.012)
    across([(-.83, 0), (-.83, .24), (-1.03, .17), (-1.05, 0)], "top", "glass", soft=1)
    # The hoop: a flat band from the roof pillar round behind the door and forward along the sill.
    path = [(.10, 1.118), (-.05, 1.125), (-.30, 1.115), (-.55, 1.07), (-.74, .98), (-.86, .86),
            (-.91, .72), (-.89, .56), (-.81, .42), (-.66, .32), (-.46, .27), (-.10, .255), (.35, .255), (.80, .26)]
    outer, inner = [], []
    for i, (x, z) in enumerate(path):
        (ax, az), (bx, bz) = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        long = math.hypot(bx - ax, bz - az)
        nx, nz = (bz - az) / long, (ax - bx) / long
        w = .062 if 0 < i < len(path) - 1 else .03
        outer.append((x + nx * w, z + nz * w)), inner.append((x - nx * w, z - nz * w))
    both(outer + inner[::-1], "left", "black", far=.9, lift=.016, grid=.03)
    kit.surface(body)
    # The intake inside the hoop.
    both([(-.56, .80), (-.78, .78), (-.80, .56), (-.66, .38), (-.58, .52)], "left", "black", far=.35, soft=1)
    # Vents either side of the spine.
    for x, w in ((-1.18, .40), (-1.40, .42), (-1.62, .40)):
        both([(x, .11), (x, w), (x - .10, w - .02), (x - .10, .11)], "top", "black", lift=.010, far=.3)
    # A horseshoe grille in a chrome rim.
    across([(0, .20), (.20, .215), (.235, .36), (.19, .50), (.11, .565), (0, .58)], "front", "chrome", far=.6, lift=.012)
    across([(0, .245), (.155, .255), (.18, .36), (.145, .46), (.085, .515), (0, .525)], "front", "black", far=.6, lift=.018)
    both([(.34, .21), (.72, .25), (.76, .42), (.46, .36)], "front", "black", far=.6)
    # Four small square lamps a side in a slim row.
    both([(2.135, .40), (2.00, .86), (1.875, .83), (2.01, .39)], "top", "black", lift=.008, far=.3)
    for i in range(4):
        x, y = 2.04 - i * .031, .46 + i * .108
        both([(x + .042, y - .038), (x + .030, y + .042), (x - .046, y + .032), (x - .034, y - .048)], "top", "lens", lift=.018, far=.3)
    # One red bar right across the tail, folding over its top edge.
    across([(0, .50), (.80, .50), (.76, .655), (0, .655)], "quarter", "red", far=.5, lift=.016, grid=.03)
    across([(0, .34), (.80, .36), (.76, .57), (0, .57)], "back", "black", far=.6)
    # Shut lines.
    line([(2.10, .22), (1.85, .30), (1.05, .38), (.93, .48)], "top")
    line([(2.06, 0), (1.00, 0)], "top", w=.022, mirror=False)
    line([(.70, .80), (.76, .52), (.68, .30)], "left", far=.3)
    for y in (.50, .74):
        for s in (1, -1):
            kit.tube([(-2.06, s * y, .42), (-2.28, s * y, .42)], .065, "chrome", 12)
            kit.tube([(-2.27, s * y, .42), (-2.286, s * y, .42)], .048, "black", 12)
    kit.wheels(AXLES, 1.72, .36, .28, 28, 6)
