"""A very low coupe all in curves: proud front wings, shut lamp lids, a teardrop cabin and a hoop wing."""

import kit
from kit import dome, line, shell
from skin import Skin

SIZE, LOOK = (4.29, 1.76), "cut"
ENGINE = "front"


def section(row):
    """row: x, sill, widest half width, bottom, mid and shoulder heights, shoulder half width,
    where the wing crests and how high, the deck in the middle."""
    x, ws, wm, zb, zm, zs, wsh, cy, zt, zc = row
    return x, [(0, zb), (ws, zb), (wm, zm), (wm - .02, zm + (zs - zm) * .65), (wsh, zs), (cy, zt), (cy * .55, zc + .004), (0, zc)]


def build():
    #      x     sill  wide  low  mid  shldr  w    crest      deck
    rows = [(2.145, .28, .40, .22, .34, .42, .32, .22, .44, .44), (2.06, .50, .62, .17, .36, .49, .52, .37, .52, .50),
            (1.84, .68, .79, .14, .42, .60, .68, .49, .65, .55), (1.50, .76, .86, .14, .50, .71, .74, .55, .77, .61),
            (1.15, .78, .875, .14, .52, .76, .75, .57, .815, .66), (.70, .78, .835, .14, .50, .755, .71, .56, .80, .71),
            (.20, .77, .79, .14, .48, .74, .69, .55, .775, .76), (-.30, .77, .80, .14, .50, .77, .70, .55, .80, .79),
            (-.80, .79, .86, .14, .53, .83, .74, .57, .865, .82), (-1.22, .80, .89, .15, .55, .86, .74, .57, .89, .84),
            (-1.62, .76, .86, .19, .55, .84, .71, .54, .865, .83), (-1.90, .66, .78, .25, .55, .79, .64, .47, .81, .79),
            (-2.07, .52, .64, .31, .55, .73, .52, .37, .75, .74), (-2.145, .36, .46, .37, .55, .67, .38, .27, .69, .68)]
    rows[:3] = [(2.145, .44, .56, .19, .33, .42, .46, .30, .45, .45), (2.07, .62, .72, .15, .35, .50, .60, .42, .54, .515),
                (1.84, .72, .82, .14, .41, .61, .69, .50, .655, .565)]
    body = shell([section(r) for r in rows])

    base = [(.72, 0, .73), (.66, .36, .73), (.45, .57, .74), (.0, .65, .75), (-.50, .65, .77), (-1.00, .57, .80), (-1.42, .37, .82), (-1.58, 0, .82)]
    roof = [(.00, 0, 1.19), (-.03, .27, 1.19), (-.12, .42, 1.18), (-.28, .47, 1.18), (-.50, .46, 1.18), (-.66, .39, 1.18), (-.76, .24, 1.18), (-.79, 0, 1.18)]
    mid = [((a[0] + b[0]) / 2 + (.04 if i < 3 else -.05 if i > 4 else 0), (a[1] + b[1]) / 2 * 1.04, (a[2] + b[2]) / 2 + .05)
           for i, (a, b) in enumerate(zip(base, roof))]
    crown = [(-.40 + (x + .40) * .55, y * .58, 1.235) for x, y, z in roof]
    cabin = dome([[(x, y, .60) for x, y, z in base], base, mid, roof, crown], 0)
    kit.soften(body), kit.soften(cabin)
    # Two shallow bubbles in the roof.
    for v in cabin.data.vertices:
        if v.co.z > 1.10 and -.85 < v.co.x < .05:
            v.co.z -= .045 * max(0, 1 - (v.co.y / .20) ** 2) * min(1, (v.co.z - 1.10) / .08)
    kit.fit([body], 4.29, 1.76)
    body["half"] = .88
    kit.arches(body, (1.215, -1.215), .372, .30)

    kit.label("wing")
    # The hoop: a painted bar arching from hip to hip, a dark strip along its front to show from above.
    hoop = [(.00, -1.83, 1.035), (.28, -1.82, 1.03), (.50, -1.77, 1.005), (.66, -1.66, .955), (.74, -1.52, .86), (.75, -1.42, .78)]
    path = [(x, -y, z) for y, x, z in hoop[:0:-1]] + [(x, y, z) for y, x, z in hoop]
    verts, faces = [], []
    for x, y, z in path:
        verts += [(x + .085, y, z - .012), (x + .07, y, z + .022), (x - .10, y, z + .035), (x - .12, y, z - .005), (x - .03, y, z - .028)]
    for i in range(len(path) - 1):
        faces += [(i * 5 + j, i * 5 + (j + 1) % 5, i * 5 + 5 + (j + 1) % 5, i * 5 + 5 + j) for j in range(5)]
    faces += [tuple(range(5)), tuple(range(len(path) * 5 - 1, len(path) * 5 - 6, -1))]
    wing = kit.add(verts, faces, "paint")
    for p in wing.data.polygons:
        p.use_smooth = True
    for a, b in ():
        kit.tube([(a[0] + .08, a[1], a[2] + .012), (b[0] + .08, b[1], b[2] + .012)], .028, "trim", 8)
    kit.label("mirror")
    # Small mirrors.
    for s in (1, -1):
        a, b = .70, .86
        kit.prism([(.36, .78), (.36, .87), (.43, .89), (.51, .85), (.51, .78)], "y", s * a, s * b, edge=.02)
        kit.prism([(.38, .785), (.38, .815), (.46, .815), (.46, .785)], "y", s * .52, s * .72, "black")
    kit.label("splitter")
    kit.prism([(1.70, 0), (1.70, .72), (1.78, .755), (1.95, .655), (2.06, .50), (2.135, .26), (2.155, 0)], "z", .13, .20, "black", both=True)

    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    for y in (-.528, .528):
        kit.tube([(-1.96, y, .30), (-2.17, y, .30)], .055, "chrome", 12)
        kit.tube([(-2.16, y, .30), (-2.176, y, .30)], .040, "black", 12)
    kit.wheels((1.215, -1.215), 1.46, .33, .26, 28, 5)


def assembled(body, cabin):
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.00, 0), (1.99, .22), (1.93, .36), (1.40, .39), (.80, .475), (.845, .30), (.86, 0)], "top", mirror=True, r=.06, hinge=(.86, 0, .72))
    s.panel("door", [(.50, .25), (.54, .52), (.47, .78), (.31, .865), (.10, 1.045), (-.07, 1.14), (-.36, 1.16), (-.525, 1.145), (-.525, .87), (-.60, .50), (-.50, .25)],
            "left", both=True, r=.14, hinge=(.52, .75, .55))
    s.panel("tailgate", [(-.80, 0), (-.81, .30), (-.95, .46), (-1.22, .46), (-1.50, .37), (-1.62, .24), (-1.64, 0)], "top", mirror=True, r=.08, hinge=(-.80, 0, 1.14))
    s.panel("bumper_front", [(1.50, 0), (1.50, .50), (2.5, .50), (2.5, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.50, 0), (-1.50, .485), (-2.5, .485), (-2.5, 0)], "through", r=0)
    # Glass: a wide curved screen in a black strip, side glass narrowing back, a big round hatch.
    s.pocket([(.835, 0), (.82, .28), (.73, .43), (.62, .49), (.50, .475), (.38, .43), (.38, 0)], "top", "black", .004, mirror=True, r=.12)
    s.glass([(.65, 0), (.625, .25), (.55, .385), (.43, .43), (.22, .405), (.10, .35), (.075, 0)], "top", mirror=True, r=.12)
    s.glass([(.23, .87), (.06, 1.01), (-.08, 1.095), (-.36, 1.118), (-.485, 1.105), (-.485, .875)], "left", both=True, r=.07)
    s.glass([(-.565, .88), (-.565, 1.095), (-.70, 1.055), (-.93, .93), (-.88, .90)], "left", both=True, r=.07)
    s.glass([(-.85, 0), (-.86, .27), (-.97, .41), (-1.20, .405), (-1.38, .28), (-1.45, 0)], "top", mirror=True, r=.09)
    s.handle(-.43, .775)
    # Pop-up lids shut in the wings, fog lamps and turn signals low in the nose, an amber marker on each side of it.
    s.popup([(1.88, .44), (1.925, .47), (1.92, .53), (1.86, .62), (1.76, .69), (1.52, .71), (1.47, .67), (1.46, .50), (1.51, .44)], 24)
    s.pocket([(-1.21, .385), (-.90, .395), (-.865, .43), (-.91, .47), (-1.19, .46)], "corner", "trim", .014, both=True, r=.015)
    s.insert([(-1.197, .397), (-1.010, .403), (-1.010, .452), (-1.18, .448)], "corner", "lens", name="fog", both=True, r=.012)
    s.insert([(-.998, .404), (-.905, .407), (-.883, .431), (-.917, .458), (-.998, .453)], "corner", "amber", both=True, r=.012)
    s.lamp([(1.72, .40), (1.83, .40), (1.82, .445), (1.72, .445)], "left", "amber", rim=.006, r=.008, name="marker")
    # One wide mouth, and a small intake each side.
    s.pocket([(0, .205), (.27, .21), (.37, .25), (.375, .345), (.28, .355), (0, .335)], "front", depth=.03, mirror=True, r=.06)
    s.pocket([(.45, .225), (.58, .25), (.61, .325), (.46, .32)], "front", both=True)
    # Tail: a dark band round to the corners, the lamps at its ends.
    s.pocket([(0, .53), (.50, .53), (.735, .55), (.72, .63), (.62, .66), (0, .66)], "back", "trim", .010, mirror=True, far=.8)
    s.insert([(.33, .543), (.50, .543), (.722, .562), (.708, .622), (.615, .648), (.33, .648)], "back", "red", .002, both=True, far=.8)
    s.insert([(.342, .555), (.42, .555), (.42, .637), (.342, .637)], "back", "amber", .0005, both=True, far=.8, r=.006)
    s.pocket([(0, .28), (.46, .30), (.44, .40), (0, .40)], "back", mirror=True)
    s.done()
    kit.surface()
    line([(-.55, .212), (.55, .212)], "left", w=.035, mat="black")
