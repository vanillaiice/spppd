"""A four-door rally saloon: round flared arches, a soft nose, a big bonnet scoop, hawk's-eye lamps and a tall wing."""
import math

import kit
from kit import across, both, box, line, prism, shell

SIZE, LOOK = (4.58, 1.80), "cut"
AXLES = (1.305, -1.325)


def section(row):
    """row: x, sill, widest half width, bottom, mid and shoulder heights, shoulder half width,
    where the wing crests and how high, the deck in the middle."""
    x, ws, wm, zb, zm, zs, wsh, cy, zt, zc = row
    return x, [(0, zb), (ws, zb), (wm, zm), (wm - .015, zm + (zs - zm) * .7), (wsh, zs), (cy, zt), (cy * .55, zc + .004), (0, zc)]


def circle(y, z, r, n=20):
    return [(y + r * math.cos(2 * math.pi * i / n), z + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def build():
    #      x     sill  wide  low  mid  shldr  w    crest      deck
    rows = [(2.29, .42, .52, .25, .42, .55, .44, .32, .57, .58), (2.20, .60, .70, .19, .44, .65, .60, .45, .69, .68),
            (2.00, .73, .82, .16, .48, .75, .71, .54, .81, .775), (1.68, .78, .895, .15, .51, .85, .76, .60, .915, .855),
            (1.31, .79, .915, .15, .53, .89, .77, .62, .955, .90), (.95, .785, .885, .15, .52, .895, .75, .60, .945, .935),
            (.55, .775, .835, .15, .51, .90, .72, .57, .935, .95), (-.10, .775, .825, .15, .51, .915, .72, .57, .945, .96),
            (-.62, .775, .835, .15, .52, .935, .72, .57, .96, .975), (-.98, .785, .885, .15, .54, .965, .75, .60, 1.01, .99),
            (-1.33, .79, .915, .17, .56, .99, .77, .62, 1.045, 1.005), (-1.70, .78, .89, .21, .57, .98, .76, .60, 1.035, 1.015),
            (-2.05, .74, .84, .27, .58, .965, .73, .56, 1.01, 1.02), (-2.22, .68, .78, .31, .59, .94, .68, .52, .995, 1.01),
            (-2.29, .58, .68, .36, .59, .86, .58, .45, .93, .94)]
    body = shell([section(r) for r in rows])

    base = [(1.02, 0, .91), (.96, .42, .91), (.74, .66, .91), (.1, .69, .91), (-.80, .68, .93), (-1.22, .62, .96), (-1.38, .40, .97), (-1.41, 0, .97)]
    roof = [(.30, 0, 1.43), (.26, .38, 1.425), (.15, .50, 1.41), (-.10, .53, 1.405), (-.55, .52, 1.405), (-.72, .46, 1.40), (-.80, .30, 1.405), (-.82, 0, 1.41)]
    cabin = kit.cabin(base, roof, 1.47)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], *SIZE)
    body["half"] = .90
    kit.arches(body, AXLES, .39, .30)

    # The scoop: a wedge standing up off the bonnet, its mouth leaning back to be seen from above.
    prism([(.96, .85), (1.00, .93), (1.56, 1.035), (1.64, 1.025), (1.73, .88), (1.71, .80)], "y", -.36, .36, edge=.025)
    prism([(1.640, 1.012), (1.668, 1.022), (1.750, .888), (1.722, .876)], "y", -.30, .30, "black", edge=.006)
    # The wing: two raked posts, a swept black blade and an end plate each side.
    fwd = lambda pts: [(x + .08, y) for x, y in pts]
    prism(fwd([(-1.80, .96), (-2.02, 1.355), (-2.17, 1.355), (-2.02, .96)]), "y", .50, .56, edge=.012, both=True)
    prism(fwd([(-1.90, 0), (-1.93, .45), (-2.04, .80), (-2.27, .80), (-2.20, .42), (-2.18, 0), (-2.20, -.42), (-2.27, -.80), (-2.04, -.80), (-1.93, -.45)]),
          "z", 1.345, 1.39, "black", edge=.008)
    prism(fwd([(-1.99, 1.31), (-2.02, 1.43), (-2.28, 1.45), (-2.29, 1.22), (-2.16, 1.22)]), "y", .795, .84, edge=.012, both=True)
    for s in (1, -1):
        prism([(.62, .94), (.60, 1.05), (.68, 1.08), (.79, 1.02), (.79, .94)], "y", s * .76, s * .93, edge=.025)

    kit.surface(body, cabin)
    # Glass: screen, two side windows, rear window.
    across([(.92, 0), (.875, .42), (.71, .575), (.36, .455), (.38, 0)], "top", "glass", soft=1)
    both([(.66, .99), (.24, 1.35), (-.20, 1.36), (-.20, .99)], "left", "glass")
    both([(-.29, .99), (-.29, 1.36), (-.68, 1.34), (-1.03, 1.035), (-.97, .995)], "left", "glass")
    across([(-.87, 0), (-.88, .42), (-1.24, .53), (-1.32, .36), (-1.34, 0)], "top", "glass", soft=1, far=.6)
    kit.surface(body)
    # Hawk's-eye lamps swept back along the wings.
    both([(2.25, .36), (2.215, .60), (2.02, .755), (1.73, .82), (1.86, .69), (1.99, .64), (2.08, .50), (2.16, .37)], "top", "black", lift=.010, far=.4)
    both([(2.225, .39), (2.19, .585), (2.015, .725), (1.84, .77), (1.91, .71), (2.03, .665), (2.11, .52), (2.17, .40)], "top", "lens", lift=.020, far=.4)
    both(circle(2.10, .60, .058), "top", "chrome", lift=.030, grid=.025)
    # A small grille, a wide low mouth and a lamp each side of it.
    across([(0, .50), (.26, .52), (.29, .60), (0, .62)], "front", "black", far=.5, lift=.012)
    across([(0, .24), (.44, .25), (.52, .33), (.42, .43), (0, .44)], "front", "black", far=.5, soft=1, lift=.012)
    both([(.60, .28), (.71, .31), (.70, .42), (.59, .40)], "front", "black", far=.5, lift=.012)
    both(circle(.65, .35, .038), "front", "lens", far=.5, lift=.022, grid=.02)
    # Tail lamps wrapping round the corners and over the top edge.
    band = lambda x, z: z + x + 2
    both([(.50, band(-2.26, .72)), (.75, band(-2.22, .70)), (.84, band(-2.05, .74)), (.82, band(-2.02, 1.00)),
          (.62, band(-2.08, 1.09)), (.48, band(-2.12, 1.04))], "quarter", "red", far=.8, lift=.016, grid=.025, soft=1)
    both(circle(.66, band(-2.25, .80), .06), "quarter", "lens", far=.8, lift=.026, grid=.02)
    across([(0, .29), (.76, .34), (.70, .48), (0, .49)], "back", "black", far=.7)
    across([(0, .73), (.27, .73), (.27, .86), (0, .86)], "back", "grey", far=.5)
    # Shut lines.
    line([(2.08, 0), (2.06, .30), (1.88, .46), (1.06, .60), (.98, .55)], "top")
    line([(.72, .86), (.78, .62), (.74, .23), (-.24, .23), (-.24, .97)], "left")
    line([(-.24, .23), (-.82, .23), (-.90, .60), (-1.10, .92)], "left")
    line([(-1.50, 0), (-1.50, .56), (-2.12, .57)], "top")
    line([(-.82, .22), (.80, .22)], "left", w=.04, mat="black")
    for y in (.45, .666):
        for s in (1, -1):
            kit.tube([(-2.06, s * y, .30), (-2.31, s * y, .30)], .058, "chrome", 12)
            kit.tube([(-2.30, s * y, .30), (-2.316, s * y, .30)], .043, "black", 12)
    kit.wheels(AXLES, 1.53, .34, .26, 28, 5, "chrome")
