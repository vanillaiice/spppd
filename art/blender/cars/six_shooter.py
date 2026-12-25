"""A grand coupe: a bonnet half the car long, a bubble cabin set well back, round hips and a tall hoop wing."""
import math

import kit
from kit import across, both, dome, line, shell

SIZE, LOOK = (4.35, 1.76), "cut"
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
    # Small mirrors.
    for s in (1, -1):
        kit.prism([(.22, .80), (.22, .90), (.29, .92), (.38, .88), (.38, .80)], "y", s * .73, s * .91, edge=.02)

    kit.surface(body, cabin)
    # Glass: a curved screen, side glass narrowing back, a long sloping rear window.
    across([(.51, 0), (.48, .31), (.33, .49), (.05, .525), (-.13, .40), (-.16, 0)], "top", "glass", soft=1)
    both([(.19, .90), (-.04, 1.06), (-.27, 1.16), (-.55, 1.17), (-.55, .91)], "left", "glass")
    both([(-.62, .915), (-.62, 1.17), (-.84, 1.13), (-1.14, .975), (-1.08, .935)], "left", "glass")
    across([(-.95, 0), (-.96, .29), (-1.10, .42), (-1.32, .40), (-1.48, .28), (-1.53, 0)], "top", "glass", soft=2, far=.6)
    kit.surface(body)
    # Long teardrop lamps lying along the tops of the front wings.
    both([(2.085, .46), (2.02, .63), (1.82, .735), (1.50, .755), (1.45, .70), (1.62, .57), (1.88, .45), (2.03, .41)], "top", "black", lift=.008, soft=1)
    both([(2.055, .47), (2.00, .61), (1.82, .71), (1.53, .73), (1.50, .70), (1.65, .59), (1.89, .475), (2.01, .44)], "top", "lens", lift=.018, soft=1)
    for x, y, r in ((1.93, .555, .062), (1.74, .645, .052)):
        both(circle(x, y, r), "top", "chrome", lift=.028, grid=.03)
    # A wide low oval mouth.
    across([(0, .22), (.26, .23), (.41, .29), (.36, .37), (.18, .41), (0, .42)], "front", "black", far=.6, soft=1, lift=.012)
    across([(2.165, 0), (2.155, .15), (2.115, .25), (2.08, .18), (2.07, 0)], "top", "black", lift=.012, soft=1)
    both([(.50, .29), (.62, .32), (.62, .40), (.51, .39)], "front", "amber", far=.5)
    # Tail: a dark band wrapping the corners, two round lamps each side, reaching over the top edge.
    band = lambda x, z: z + x + 2
    across([(0, band(-2.17, .55)), (.50, band(-2.14, .54)), (.79, band(-1.99, .56)), (.80, band(-1.99, .83)),
            (.55, band(-2.06, .865)), (0, band(-2.08, .86))], "quarter", "trim", far=.8, lift=.012, grid=.025)
    for y in (.40, .655):
        both(circle(y, band(-2.09, .73), .115), "quarter", "black", far=.8, lift=.020, grid=.025)
        both(circle(y, band(-2.09, .73), .095), "quarter", "red", far=.8, lift=.028, grid=.022)
    across([(0, .29), (.46, .31), (.44, .42), (0, .42)], "back", "black", far=.7)
    # Shut lines.
    line([(2.02, 0), (2.01, .20), (1.93, .34), (1.30, .39), (.66, .50), (.56, .42)], "top")
    line([(.36, .76), (.42, .52), (.38, .23), (-.58, .23), (-.72, .50), (-.66, .84)], "left")
    line([(-1.66, 0), (-1.65, .34), (-1.55, .46)], "top")
    line([(-.72, .22), (.56, .22)], "left", w=.04, mat="black")
    y = -.55 * .88
    kit.tube([(-1.98, y, .30), (-2.20, y, .30)], .065, "chrome", 12)
    kit.tube([(-2.19, y, .30), (-2.206, y, .30)], .048, "black", 12)
    kit.wheels(AXLES, 1.52, .34, .26, 28, 5)
