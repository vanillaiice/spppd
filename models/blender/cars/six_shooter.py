"""A grand coupe: a bonnet half the car long, a bubble cabin set well back, round hips and a tall hoop wing."""
import math

import kit
from kit import dome, line, shell
from skin import Skin

SIZE, LOOK = (4.35, 1.76), "cut"
ENGINE = "front"
AXLES = (1.198, -1.351)


def section(row):
    """row: x, sill, widest half width, bottom, mid and shoulder heights, shoulder half width,
    where the wing crests and how high, the deck in the middle."""
    x, ws, wm, zb, zm, zs, wsh, cy, zt, zc = row
    return x, [(0, zb), (ws, zb), (wm, zm), (wm - .02, zm + (zs - zm) * .65), (wsh, zs), (cy, zt), (cy * .55, zc + .004), (0, zc)]


def circle(y, z, r, n=20):
    return [(y + r * math.cos(2 * math.pi * i / n), z + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def build():
    #      x     sill  wide  low  mid  shldr  w    crest      deck
    rows = [(2.175, .26, .38, .23, .35, .43, .30, .20, .45, .45), (2.09, .46, .57, .17, .37, .50, .47, .33, .54, .52),
            (1.90, .66, .76, .14, .43, .60, .65, .47, .65, .59), (1.55, .76, .85, .14, .50, .71, .73, .55, .76, .67),
            (1.20, .78, .875, .14, .53, .76, .75, .57, .815, .725), (.75, .78, .84, .14, .51, .77, .72, .56, .815, .775),
            (.20, .77, .80, .14, .49, .76, .70, .55, .795, .80), (-.35, .77, .80, .14, .50, .78, .70, .55, .81, .81),
            (-.90, .79, .855, .14, .54, .85, .73, .57, .88, .83), (-1.35, .80, .89, .16, .57, .90, .74, .57, .93, .855),
            (-1.75, .76, .865, .22, .58, .87, .72, .54, .895, .855), (-1.99, .68, .80, .27, .58, .83, .67, .49, .85, .84),
            (-2.12, .56, .70, .31, .57, .78, .59, .42, .80, .80), (-2.175, .42, .56, .37, .57, .71, .47, .33, .73, .73)]
    body = shell([section(r) for r in rows])

    base = [(.58, 0, .77), (.52, .36, .77), (.32, .56, .77), (-.10, .65, .78), (-.65, .65, .80), (-1.10, .57, .82), (-1.48, .38, .83), (-1.62, 0, .83)]
    roof = [(-.20, 0, 1.23), (-.23, .28, 1.23), (-.31, .42, 1.22), (-.45, .47, 1.22), (-.66, .46, 1.22), (-.81, .39, 1.22), (-.90, .24, 1.215), (-.93, 0, 1.215)]
    mid = [((a[0] + b[0]) / 2 + (.04 if i < 3 else -.05 if i > 4 else 0), (a[1] + b[1]) / 2 * 1.04, (a[2] + b[2]) / 2 + .05)
           for i, (a, b) in enumerate(zip(base, roof))]
    crown = [(-.56 + (x + .56) * .55, y * .58, 1.275) for x, y, z in roof]
    cabin = dome([[(x, y, .65) for x, y, z in base], base, mid, roof, crown], 0)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], *SIZE)
    body["half"] = .88
    kit.arches(body, AXLES, .378, .30)

    kit.label("wing")
    # The hoop: a tall painted arch from hip to hip with a black blade along its top.
    hoop = [(.00, -1.84, 1.20), (.28, -1.835, 1.19), (.50, -1.81, 1.155), (.66, -1.74, 1.085), (.75, -1.65, .985), (.775, -1.55, .84)]
    path = [(x, -y, z) for y, x, z in hoop[:0:-1]] + [(x, y, z) for y, x, z in hoop]
    for mat, shape in (("paint", [(.07, -.02), (.06, .018), (-.11, .032), (-.13, -.008), (-.04, -.035)]),
                       ("black", [(.06, .012), (.045, .048), (-.15, .066), (-.17, .035), (-.06, .012)])):
        keep = path if mat == "paint" else path[2:-2]
        n = len(shape)
        verts = [(x + u, y, z + v) for x, y, z in keep for u, v in shape]
        faces = [(i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j) for i in range(len(keep) - 1) for j in range(n)]
        faces += [tuple(range(n)), tuple(range(len(keep) * n - 1, (len(keep) - 1) * n - 1, -1))]
        kit.add(verts, faces, mat, smooth=mat == "paint")
    kit.label("mirror")
    # Small mirrors.
    for s in (1, -1):
        kit.prism([(.22, .80), (.22, .90), (.29, .92), (.38, .88), (.38, .80)], "y", s * .73, s * .91, edge=.02)
        kit.tube([(.30, s * .62, .76), (.30, s * .78, .845)], .02, "black", 8)

    assembled(body, cabin)
    y = -.55 * .88
    kit.label("exhaust")
    kit.tube([(-1.98, y, .30), (-2.20, y, .30)], .065, "chrome", 12)
    kit.tube([(-2.19, y, .30), (-2.206, y, .30)], .048, "black", 12)
    kit.wheels(AXLES, 1.52, .34, .26, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(1.98, 0), (1.97, .20), (1.88, .34), (1.30, .42), (.72, .54), (.645, .44), (.66, 0)], "top", mirror=True, r=.07, hinge=(.67, 0, .80))
    s.panel("door", [(.36, .245), (.41, .52), (.35, .78), (.27, .885), (-.02, 1.10), (-.28, 1.205), (-.585, 1.215), (-.585, .84), (-.64, .52), (-.57, .245)], "left", both=True, r=.05,
            hinge=(.38, .78, .6))
    s.panel("tailgate", [(-.95, 0), (-.96, .33), (-1.10, .465), (-1.34, .445), (-1.56, .33), (-1.64, 0)], "top", mirror=True, r=.06, hinge=(-.95, 0, 1.21))
    s.panel("bumper_front", [(1.60, 0), (1.60, .425), (2.4, .425), (2.4, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.70, 0), (-1.70, .515), (-2.4, .515), (-2.4, 0)], "through", r=0)
    s.pocket([(.635, 0), (.62, .40), (.50, .50), (.385, .49), (.34, .43), (.38, 0)], "top", "black", .004, mirror=True, r=.05)
    s.glass([(0, .87), (.43, .87), (.31, 1.155), (0, 1.165)], "front", mirror=True)
    s.glass([(.17, .905), (-.04, 1.06), (-.27, 1.155), (-.54, 1.165), (-.54, .915)], "left", both=True)
    s.glass([(-.63, .92), (-.63, 1.165), (-.82, 1.125), (-1.055, .99), (-1.01, .94)], "left", both=True)
    s.glass([(-1.0, 0), (-1.01, .27), (-1.12, .385), (-1.31, .365), (-1.46, .25), (-1.51, 0)], "top", mirror=True, r=.06)
    s.handle(-.46, .775, mat="chrome")
    # Long teardrop lamps along the tops of the wings, two round ones under each.
    s.pocket([(2.07, .47), (2.01, .62), (1.82, .72), (1.53, .74), (1.48, .69), (1.64, .57), (1.88, .455), (2.02, .42)], "top", "trim", .014, both=True, r=.03)
    s.insert([(2.048, .475), (1.995, .607), (1.815, .705), (1.535, .725), (1.507, .69), (1.65, .582), (1.885, .470), (2.01, .437)], "top", "lens", both=True, r=.03)
    s.pocket([(0, .22), (.26, .23), (.41, .29), (.36, .37), (.18, .405), (0, .41)], "front", mirror=True, far=.7, r=.06)
    s.pocket([(.495, .285), (.62, .31), (.62, .41), (.505, .40)], "front", "trim", .010, both=True, r=.015)
    s.insert([(.507, .30), (.608, .321), (.608, .397), (.516, .388)], "front", "amber", both=True, r=.012)
    # Tail: a dark band wrapping the corners, two round lamps each side.
    band = lambda x, z: z + x + 2
    s.pocket([(0, band(-2.17, .56)), (.50, band(-2.14, .56)), (.77, band(-1.99, .57)), (.78, band(-1.99, .82)), (.55, band(-2.06, .855)), (0, band(-2.08, .85))], "quarter",
             "trim", .012, mirror=True, far=.8)
    for y in (.40, .640):
        s.insert(circle(y, band(-2.09, .72), .10), "quarter", "red", both=True, far=.8, r=0)
    s.insert(circle(.640, band(-2.09, .72), .045), "quarter", "amber", .001, both=True, far=.8, r=0)
    s.pocket([(0, .29), (.46, .31), (.44, .42), (0, .42)], "back", mirror=True, far=.7)
    s.done()
    kit.surface()
    line([(-.72, .215), (.56, .215)], "left", w=.035, mat="black")
    kit.label()
