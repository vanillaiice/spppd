"""A big crew cab desert pickup: long square bonnet, upright cab, open bed, black flares and steps."""
import bpy

import kit
from kit import across, both, box, dome, line, prism, shell, tube

SIZE, LOOK = (5.90, 2.20), "cut"
AXLES = (1.628, -2.072)
BED = -1.30  # where the cab's body stops and the bed starts


def prof(x, w, zb, zs, zc):
    return x, [(0, zb), (w - .09, zb), (w, zb + .08), (w, zs - .10), (w - .065, zs), (w * .5, zc), (0, zc)]


def arch(o, x):
    """A square-shouldered arch, high off the road."""
    p = [(x - .58, .10), (x - .58, .70), (x - .38, 1.01), (x + .38, 1.01), (x + .58, .70), (x + .58, .10)]
    for cut in prism(p, "y", .66, 1.4, "black", both=True):
        kit.parts.remove(cut)
        kit.modify(o, "BOOLEAN", operation="DIFFERENCE", solver="EXACT", object=cut, material_mode="TRANSFER")
        kit.apply(o)
        bpy.data.objects.remove(cut)


def build():
    rows = [(2.88, .96, .66, 1.28, 1.31), (2.80, 1.04, .54, 1.33, 1.36), (2.30, 1.06, .48, 1.36, 1.41), (1.30, 1.06, .48, 1.38, 1.43),
            (1.05, 1.03, .48, 1.38, 1.43), (BED, 1.04, .48, 1.37, 1.40)]
    body = shell([prof(*r) for r in rows])
    kit.bevel(body, .06, 2)
    base = [(1.34, 0, 1.37), (1.33, .60, 1.37), (1.24, .99, 1.37), (.40, .99, 1.37), (-.40, .99, 1.37), (-1.20, .99, 1.37), (-1.29, .90, 1.37), (-1.30, 0, 1.37)]
    roof = [(.82, 0, 1.92), (.81, .50, 1.92), (.73, .87, 1.92), (.20, .87, 1.92), (-.40, .87, 1.92), (-1.07, .87, 1.92), (-1.15, .80, 1.92), (-1.16, 0, 1.92)]
    under = [(x, y, z - .16) for x, y, z in base]
    crown = [(-.17 + (x + .17) * .93, y * .90, 1.96) for x, y, z in roof]
    cabin = dome([under, base, roof, crown], 0)
    kit.bevel(cabin, .07, 2)
    body["half"] = 1.06
    arch(body, AXLES[0])
    # The bed: two walls, a floor, a front board and the tailgate.
    x = AXLES[1]
    prism([(BED, .48), (BED, 1.29), (-2.90, 1.29), (-2.90, .64), (x - .58, .64), (x - .58, .70), (x - .38, 1.01), (x + .38, 1.01),
           (x + .58, .70), (x + .58, .48)], "y", .90, 1.06, edge=.035, both=True)
    box(-2.82, BED, -.92, .92, .86, 1.02, "trim")
    box(BED - .12, BED + .02, -.92, .92, .86, 1.29, "paint", edge=.025)
    box(-2.90, -2.78, -.92, .92, .66, 1.29, "paint", edge=.035)
    box(-2.70, -1.45, -.70, .70, .55, .87, "black")
    for y in (-.56, -.28, 0, .28, .56):
        box(-2.76, -1.46, y - .055, y + .055, 1.01, 1.055, "black", edge=.012)
    box(-2.905, -2.89, -.66, .66, .90, 1.12, "trim", edge=.005)
    # Black flares over all four wheels, steps between them.
    for x in AXLES:
        prism([(x - .72, .56), (x - .72, .80), (x - .45, 1.15), (x + .45, 1.15), (x + .72, .80), (x + .72, .56),
               (x + .56, .56), (x + .56, .70), (x + .37, .99), (x - .37, .99), (x - .56, .70), (x - .56, .56)], "y", .95, 1.10, "black", edge=.02, both=True)
    box(-1.38, .93, .93, 1.10, .42, .54, "black", edge=.03, both=True)
    # Bumpers.
    box(2.74, 2.95, -1.02, 1.02, .58, .84, "black", edge=.06)
    box(-2.95, -2.84, -1.02, 1.02, .58, .76, "black", edge=.035)
    # Tail lamps stand proud of the corners.
    box(-2.94, -2.78, .78, 1.04, .84, 1.31, "red", edge=.025, both=True)
    # Raised middle of the bonnet.
    prism([(1.36, 1.38), (1.40, 1.48), (2.70, 1.44), (2.82, 1.33), (2.6, 1.30)], "y", -.46, .46, edge=.035)
    # Mirrors.
    for s in (1, -1):
        box(.98, 1.18, s * 1.20 - .12, s * 1.20 + .12, 1.42, 1.74, "black", edge=.05)
        tube([(1.12, s * .98, 1.42), (1.08, s * 1.14, 1.50)], .04, "black")
    # Three ambers along the top of the grille, proud of the nose.
    for y in (-.24, 0, .24):
        box(2.83, 2.93, y - .065, y + .065, 1.17, 1.27, "amber", edge=.012)
    # Amber lamps along the front of the roof.
    for y in (-.46, -.23, 0, .23, .46):
        box(.64, .76, y - .06, y + .06, 1.93, 2.00, "amber", edge=.015)
    kit.surface()
    # Glass.
    kit.surface(cabin)
    across([(1.29, 0), (1.27, .83), (.87, .79), (.87, 0)], "top", "glass")
    across([(0, 1.50), (.74, 1.50), (.72, 1.82), (0, 1.82)], "back", "glass", far=.2)
    both([(1.11, 1.46), (.72, 1.84), (-.02, 1.85), (-.02, 1.46)], "left", "glass")
    both([(-.14, 1.46), (-.14, 1.85), (-1.00, 1.84), (-1.06, 1.46)], "left", "glass")
    kit.surface(body)
    # Face: a big black grille with three ambers, lamps at the corners running over the lip.
    across([(0, .86), (.66, .86), (.72, 1.26), (0, 1.26)], "front", "black")
    across([(0, .95), (.60, .95), (.60, .99), (0, .99)], "front", "trim", lift=.012)
    both([(.76, 1.02), (.99, 1.02), (.99, 1.24), (.76, 1.24)], "front", "trim", lift=.01)
    both([(.79, 1.07), (.96, 1.07), (.96, 1.22), (.79, 1.22)], "front", "lens", lift=.016)
    kit.surface()
    both([(2.875, .74), (2.875, .98), (2.72, .98), (2.72, .76)], "top", "lens", lift=.016, far=.2)
    # A vent each side of the raised middle.
    both([(2.10, .56), (2.10, .76), (1.68, .80), (1.68, .60)], "top", "black")
    line([(2.74, .88), (1.40, .92)], "top", w=.03)
    # Four doors.
    line([(1.16, 1.34), (1.12, .60), (-.08, .60), (-.08, 1.36)], "left")
    line([(-.08, .60), (-1.14, .60), (-1.14, 1.36)], "left")
    for s in (1, -1):
        y = s * .66
        tube([(-2.66, y, .52), (-2.96, y, .52)], .07, "chrome", 12)
        tube([(-2.95, y, .52), (-2.965, y, .52)], .05, "black", 12)
    kit.wheels(AXLES, 1.80, .44, .32, 28, 6, "grey", .06)
