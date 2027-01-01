"""A short upright two door off-roader: round lamps in a dark band, flat painted hardtop, spare on the back."""

import bpy

import kit
from kit import across, box, dome, line, prism, shell, tube
from skin import Skin

SIZE, LOOK = (4.41, 1.93), "cut"
ENGINE = "front"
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
    rows = [(2.205, .84, .60, 1.14, 1.135), (2.13, .915, .50, 1.23, 1.13), (1.80, .965, .44, 1.27, 1.15), (1.00, .965, .42, 1.27, 1.17),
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
    kit.label("bumper_front")
    box(2.14, 2.34, -.90, .90, .52, .76, "black", edge=.05)
    kit.label("bumper_rear")
    box(-2.32, -2.14, -.93, .93, .52, .74, "black", edge=.05)
    kit.label()
    # Round lamps standing out of the grille in their rings, so they show from above too.
    for s in (1, -1):
        tube([(2.10, s * .66, .985), (2.245, s * .66, .985)], .142, "chrome", 20)
        tube([(2.12, s * .66, .985), (2.285, s * .66, .985)], .122, "lens", 20)
    # Sight blocks on the front wings.
    box(1.66, 1.90, .76, .86, 1.23, 1.31, "black", edge=.025, both=True)
    kit.label("spare")
    # Spare wheel.
    tube([(-2.19, 0, 1.10), (-2.45, 0, 1.10)], .42, "tyre", 24)
    tube([(-2.44, 0, 1.10), (-2.47, 0, 1.10)], .24, "grey", 20)
    tube([(-2.46, 0, 1.10), (-2.49, 0, 1.10)], .08, "black", 12)
    kit.label()
    # Tall tail lamps, proud of the corners.
    for z0, z1, mat in ((1.1, 1.36, "red"), (0.98, 1.1 - .008, "amber"), (0.86, 0.98 - .008, "lens")):
        box(-2.29, -2.15, 0.7, 0.87, z0, z1, mat, edge=.015, both=True)
    kit.label("mirror")
    # Mirrors.
    for s in (1, -1):
        box(.82, .98, s * 1.07 - .09, s * 1.07 + .09, 1.30, 1.52, "black", edge=.05)
        tube([(.93, s * .80, 1.24), (.90, s * 1.04, 1.34)], .035, "black")
    assembled(body, cabin)
    kit.label("exhaust")
    tube([(-2.10, -.53, .48), (-2.34, -.53, .48)], .065, "chrome", 12)
    tube([(-2.33, -.53, .48), (-2.346, -.53, .48)], .045, "black", 12)
    kit.wheels(AXLES, 1.70, .42, .31, 28, 6, "grey", .05)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin, turns=0)
    s.panel("bonnet", [(2.09, 0), (2.09, .60), (1.04, .64), (1.04, 0)], "top", mirror=True, r=.03, hinge=(1.04, 0, 1.2))
    s.panel("door", [(.70, .57), (.78, .80), (.80, 1.27), (.60, 1.700), (-.44, 1.700), (-.44, .57)], "left", both=True, r=.03, hinge=(.79, .93, .9))
    s.panel("tailgate", [(0, .79), (.655, .79), (.655, 1.375), (.765, 1.385), (.735, 1.695), (0, 1.695)], "back", mirror=True, r=.03, hinge=(-2.19, .65, 1.2))
    s.glass([(0, 1.33), (.72, 1.33), (.68, 1.65), (0, 1.65)], "front", mirror=True)
    s.glass([(0, 1.42), (.685, 1.42), (.665, 1.645), (0, 1.645)], "back", mirror=True)
    s.glass([(.74, 1.32), (.575, 1.655), (-.395, 1.655), (-.395, 1.32)], "left", both=True)
    s.glass([(-.52, 1.32), (-.52, 1.655), (-1.90, 1.655), (-1.95, 1.32)], "left", both=True)
    s.handle(-.32, 1.07, mat="black")
    # Face: the dark band the round lamps stand in.
    s.pocket([(0, .80), (.81, .80), (.84, .84), (.84, 1.005), (0, 1.005)], "front", depth=.014, mirror=True, far=.4)
    s.insert([(.445, .835), (.525, .835), (.525, .97), (.445, .97)], "front", "amber", both=True, r=.01, far=.4)
    s.done()
    kit.surface()
    for z in (.835, .888, .941):
        across([(0, z), (.42, z), (.42, z + .03), (0, z + .03)], "front", "grey", lift=.012)
    # The hardtop's panels.
    line([(.54, 0), (-2.0, 0)], "top", w=.02, mirror=False)
    for x in (-.30, -1.25):
        line([(x, -.70), (x, .70)], "top", w=.02, mirror=False)
    line([(2.02, .27), (1.12, .31)], "top", w=.018)
    kit.label()
