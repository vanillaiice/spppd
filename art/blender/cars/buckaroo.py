"""A short upright two door off-roader: round lamps in a dark band, flat painted hardtop, spare on the back."""
import math

import bpy

import kit
from kit import across, both, box, decal, dome, line, prism, shell, tube

SIZE, LOOK = (4.41, 1.93), "cut"
AXLES = (1.347, -1.203)


def prof(x, w, zb, zw, zc):
    """Slab sides; zw is the top of the wings, zc the deck between them."""
    return x, [(0, zb), (w - .09, zb), (w, zb + .08), (w, zw - .09), (w - .06, zw), (w - .20, zw), (w - .28, zc), (0, zc)]


def arch(o, x):
    p = [(x - .51, .10), (x - .51, .74), (x - .33, .93), (x + .33, .93), (x + .51, .74), (x + .51, .10)]
    for cut in prism(p, "y", .62, 1.3, "black", both=True):
        kit.parts.remove(cut)
        kit.modify(o, "BOOLEAN", operation="DIFFERENCE", solver="EXACT", object=cut, material_mode="TRANSFER")
        kit.apply(o)
        bpy.data.objects.remove(cut)


def build():
    rows = [(2.205, .84, .60, 1.14, 1.08), (2.13, .915, .50, 1.23, 1.13), (1.80, .965, .44, 1.27, 1.15), (1.00, .965, .42, 1.27, 1.17),
            (.90, .93, .42, 1.23, 1.23), (-.60, .93, .42, 1.23, 1.24), (-2.12, .93, .44, 1.23, 1.24), (-2.205, .89, .54, 1.21, 1.22)]
    body = shell([prof(*r) for r in rows])
    kit.bevel(body, .065, 3)
    base = [(.94, 0, 1.22), (.93, .50, 1.22), (.87, .89, 1.22), (.20, .90, 1.22), (-1.0, .90, 1.22), (-2.08, .90, 1.22), (-2.18, .80, 1.22), (-2.19, 0, 1.22)]
    roof = [(.70, 0, 1.75), (.69, .46, 1.75), (.62, .80, 1.75), (.20, .815, 1.75), (-1.0, .815, 1.75), (-2.02, .815, 1.75), (-2.12, .72, 1.75), (-2.13, 0, 1.75)]
    under = [(x, y, z - .15) for x, y, z in base]
    crown = [(-.7 + (x + .7) * .93, y * .89, 1.80) for x, y, z in roof]
    cabin = dome([under, base, roof, crown], 0)
    kit.bevel(cabin, .085, 3)
    kit.fit([body], 4.41, 1.93)
    body["half"] = .965
    for x in AXLES:
        arch(body, x)
    # Black flares and steps.
    for x in AXLES:
        prism([(x - .64, .50), (x - .62, .80), (x - .39, 1.06), (x + .39, 1.06), (x + .62, .80), (x + .64, .50),
               (x + .50, .50), (x + .50, .74), (x + .32, .92), (x - .32, .92), (x - .50, .74), (x - .50, .50)],
              "y", .88, 1.035, "black", edge=.025, both=True)
    box(-.60, .75, .82, 1.01, .40, .50, "black", edge=.025, both=True)
    # Bumpers.
    box(2.14, 2.34, -.90, .90, .52, .76, "black", edge=.05)
    box(-2.32, -2.14, -.93, .93, .52, .74, "black", edge=.05)
    # Round lamps standing out of the grille in their rings, so they show from above too.
    for s in (1, -1):
        tube([(2.10, s * .66, .985), (2.245, s * .66, .985)], .158, "chrome", 20)
        tube([(2.12, s * .66, .985), (2.285, s * .66, .985)], .122, "lens", 20)
    # Sight blocks on the front wings.
    box(1.66, 1.90, .76, .86, 1.23, 1.31, "black", edge=.025, both=True)
    # Spare wheel.
    tube([(-2.19, 0, 1.10), (-2.45, 0, 1.10)], .42, "tyre", 24)
    tube([(-2.44, 0, 1.10), (-2.47, 0, 1.10)], .24, "grey", 20)
    tube([(-2.46, 0, 1.10), (-2.49, 0, 1.10)], .08, "black", 12)
    # Tall tail lamps, proud of the corners.
    box(-2.29, -2.15, .70, .87, .86, 1.36, "red", edge=.03, both=True)
    # Mirrors.
    for s in (1, -1):
        box(.82, .98, s * 1.07 - .09, s * 1.07 + .09, 1.30, 1.52, "black", edge=.05)
        tube([(.93, s * .88, 1.28), (.90, s * 1.04, 1.34)], .035, "black")
    kit.surface()
    # Glass.
    kit.surface(cabin)
    across([(0, 1.33), (.74, 1.33), (.69, 1.66), (0, 1.66)], "front", "glass", far=.3)
    both([(.74, 1.32), (.57, 1.65), (-.36, 1.66), (-.36, 1.32)], "left", "glass")
    both([(-.52, 1.32), (-.52, 1.66), (-1.90, 1.66), (-1.96, 1.32)], "left", "glass")
    across([(0, 1.36), (.68, 1.36), (.65, 1.67), (0, 1.67)], "back", "glass", far=.2)
    # The hardtop's panels.
    line([(.54, 0), (-2.0, 0)], "top", w=.03, mirror=False)
    for x in (-.30, -1.25):
        line([(x, -.70), (x, .70)], "top", w=.03, mirror=False)
    kit.surface(body)
    # Bonnet.
    line([(2.10, .60), (1.02, .64)], "top", w=.03)
    line([(2.02, .27), (1.12, .31)], "top", w=.022)
    # Face: the dark band.
    across([(0, .82), (.86, .82), (.91, .88), (.91, 1.09), (.85, 1.15), (0, 1.15)], "front", "black", far=.3)
    across([(0, .955), (.34, .955), (.34, 1.02), (0, 1.02)], "front", "grey", lift=.012)
    # Doors.
    line([(.84, 1.21), (.80, .56), (-.44, .56), (-.44, 1.21)], "left")
    line([(.44, 1.10), (.62, 1.10)], "left", w=.04, mat="black")
    tube([(-2.10, -.53, .48), (-2.34, -.53, .48)], .065, "chrome", 12)
    tube([(-2.33, -.53, .48), (-2.346, -.53, .48)], .045, "black", 12)
    kit.wheels(AXLES, 1.70, .42, .31, 28, 6, "grey", .05)
