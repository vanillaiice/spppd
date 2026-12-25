"""A very low coupe all in curves: proud front wings, shut lamp lids, a teardrop cabin and a hoop wing."""
import math

import kit
from kit import across, both, dome, line, shell

SIZE, LOOK = (4.29, 1.76), "cut"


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

    # The hoop: a painted bar arching from hip to hip, a dark strip along its front.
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
    for a, b in zip(path, path[1:]):
        kit.tube([(a[0] + .08, a[1], a[2] + .012), (b[0] + .08, b[1], b[2] + .012)], .028, "trim", 8)
    # Small mirrors.
    for s in (1, -1):
        kit.prism([(.36, .78), (.36, .87), (.43, .89), (.51, .85), (.51, .78)], "y", s * .73, s * .90, edge=.02)

    kit.surface(body, cabin)
    # Glass: a wide curved screen, side glass narrowing back, a big round hatch.
    across([(.66, 0), (.63, .30), (.47, .50), (.22, .535), (.06, .40), (.03, 0)], "top", "glass", soft=1)
    both([(.36, .86), (.14, 1.02), (-.08, 1.115), (-.36, 1.125), (-.36, .87)], "left", "glass")
    both([(-.43, .875), (-.43, 1.125), (-.66, 1.085), (-.96, .93), (-.90, .895)], "left", "glass")
    across([(-.76, 0), (-.77, .30), (-.94, .43), (-1.20, .41), (-1.38, .28), (-1.45, 0)], "top", "glass", soft=2, far=.6)
    kit.surface(body)
    # Pop-up lids shut in the wings.
    line([(1.90, .46), (1.80, .68), (1.46, .72), (1.50, .44), (1.90, .46)], "top", w=.026)
    # Amber at the nose corners, the oval intake, lamps beside it.
    both([(2.085, .34), (1.975, .60), (1.895, .645), (1.93, .48), (2.02, .33)][::-1], "top", "amber", lift=.010)
    across([(2.14, 0), (2.135, .17), (2.09, .25), (2.04, .17), (2.03, 0)], "top", "black", lift=.010, soft=1)
    across([(0, .23), (.20, .24), (.27, .31), (.19, .39), (0, .40)], "front", "black", far=.6, soft=1)
    both([(.42, .28), (.60, .30), (.62, .41), (.44, .42)], "front", "black", far=.5)
    # Tail: a dark band wrapping the corners, the lamps at its ends.
    across([(0, .53), (.45, .53), (.72, .52), (.77, .62), (.66, .715), (0, .72)], "back", "trim", far=.7, lift=.018, grid=.016)
    both([(.32, .555), (.69, .55), (.73, .62), (.64, .69), (.32, .69)], "back", "red", far=.7, lift=.026, grid=.016)
    across([(-2.02, 0), (-2.00, .42), (-1.93, .66), (-2.02, .69), (-2.115, .45), (-2.14, 0)], "top", "trim", far=.35, lift=.012, grid=.035)
    both([(-2.015, .34), (-1.985, .52), (-1.93, .655), (-2.005, .675), (-2.10, .52), (-2.135, .34)], "top", "red", lift=.024, far=.35, grid=.03)
    across([(0, .28), (.46, .30), (.44, .40), (0, .40)], "back", "black", far=.7)
    # Shut lines.
    line([(2.00, 0), (1.99, .22), (1.93, .34), (1.40, .38), (.78, .48), (.70, .40)], "top")
    line([(.48, .73), (.54, .52), (.50, .23), (-.42, .23), (-.56, .50), (-.50, .80)], "left")
    line([(-1.55, 0), (-1.54, .34), (-1.44, .46)], "top")
    line([(-.55, .22), (.62, .22)], "left", w=.04, mat="black")
    for y in (-.528, .528):
        kit.tube([(-1.96, y, .30), (-2.17, y, .30)], .055, "chrome", 12)
        kit.tube([(-2.16, y, .30), (-2.176, y, .30)], .040, "black", 12)
    kit.wheels((1.215, -1.215), 1.46, .33, .26, 28, 5)
