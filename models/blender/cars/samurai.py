"""A tall square two box off-roader: rack on the roof, spare on the back door, bar on the nose."""
import bpy

import kit
from kit import box, dome, line, prism, shell, tube
from skin import Skin

SIZE, LOOK = (4.90, 1.98), "cut"
ENGINE = "front"
AXLES = (1.491, -1.359)


def prof(x, w, zb, zs, zc):
    return x, [(0, zb), (w - .09, zb), (w, zb + .08), (w, zs - .09), (w - .055, zs), (w * .5, zc), (0, zc)]


def arch(o, x):
    """A square-shouldered arch, higher off the road than kit.arches cuts."""
    p = [(x - .53, .10), (x - .53, .58), (x - .35, .91), (x + .35, .91), (x + .53, .58), (x + .53, .10)]
    for cut in prism(p, "y", .62, 1.3, "black", both=True):
        kit.parts.remove(cut)
        kit.modify(o, "BOOLEAN", operation="DIFFERENCE", solver="EXACT", object=cut, material_mode="TRANSFER")
        kit.apply(o)
        bpy.data.objects.remove(cut)


def build():
    rows = [(2.45, .91, .55, 1.10, 1.12), (2.38, .96, .46, 1.18, 1.21), (1.95, .99, .40, 1.20, 1.25), (1.02, .99, .38, 1.21, 1.26),
            (.86, .945, .38, 1.21, 1.26), (-.74, .945, .38, 1.22, 1.26), (-.90, .99, .38, 1.22, 1.26), (-2.38, .99, .44, 1.22, 1.26),
            (-2.45, .95, .52, 1.20, 1.23)]
    body = shell([prof(*r) for r in rows])
    kit.bevel(body, .055, 2)
    base = [(1.20, 0, 1.22), (1.19, .55, 1.22), (1.12, .93, 1.22), (.30, .93, 1.22), (-1.0, .93, 1.22), (-2.32, .93, 1.22), (-2.41, .85, 1.22), (-2.42, 0, 1.22)]
    roof = [(.68, 0, 1.81), (.67, .50, 1.81), (.60, .815, 1.81), (.20, .815, 1.81), (-1.0, .815, 1.81), (-2.24, .815, 1.81), (-2.33, .74, 1.81), (-2.34, 0, 1.81)]
    under = [(x, y, z - .15) for x, y, z in base]
    crown = [(-.82 + (x + .82) * .93, y * .90, 1.85) for x, y, z in roof]
    cabin = dome([under, base, roof, crown], 0)
    kit.bevel(cabin, .07, 2)
    kit.fit([body], 4.90, 1.98)
    body["half"] = .99
    for x in AXLES:
        arch(body, x)
    # Black square trims round the arches, steps between them.
    for x in AXLES:
        prism([(x - .63, .42), (x - .63, .63), (x - .40, 1.01), (x + .40, 1.01), (x + .63, .63), (x + .63, .42),
               (x + .51, .42), (x + .51, .58), (x + .34, .89), (x - .34, .89), (x - .51, .58), (x - .51, .42)], "y", .90, 1.03, "black", both=True)
    box(-.80, .93, .86, 1.04, .34, .45, "black", edge=.02, both=True)
    # Bumpers and the bull bar.
    kit.label("bumper_front")
    box(2.34, 2.55, -.98, .98, .50, .76, "black", edge=.04)
    kit.label("bumper_rear")
    box(-2.56, -2.36, -.98, .98, .52, .76, "black", edge=.04)
    kit.label("bumper_front")
    for y in (-.36, .36):
        tube([(2.58, y, .55), (2.64, y, 1.04)], .045, "chrome", 10)
    tube([(2.55, -.80, .80), (2.64, -.66, 1.02), (2.64, .66, 1.02), (2.55, .80, .80)], .045, "chrome", 10)
    kit.label("spare")
    # Spare wheel.
    tube([(-2.43, 0, 1.08), (-2.68, 0, 1.08)], .41, "tyre", 24)
    tube([(-2.67, 0, 1.08), (-2.70, 0, 1.08)], .22, "grey", 20)
    tube([(-2.69, 0, 1.08), (-2.72, 0, 1.08)], .08, "black", 12)
    kit.label()
    # Tail lamps stand proud of the corners.
    for z0, z1, mat in ((1.1, 1.34, "red"), (1.0, 1.1 - .008, "amber"), (0.9, 1.0 - .008, "lens")):
        box(-2.5, -2.38, 0.66, 0.89, z0, z1, mat, edge=.015, both=True)
    kit.label("mirror")
    # Mirrors.
    for s in (1, -1):
        box(.84, .99, s * 1.06 - .11, s * 1.06 + .11, 1.30, 1.58, "black", edge=.04)
        tube([(.95, s * .92, 1.30), (.91, s * 1.06, 1.36)], .03, "black")
    kit.label("rack")
    # Rack.
    for s in (1, -1):
        tube([(.46, s * .70, 1.97), (-2.14, s * .70, 1.97)], .048, "black", 8)
        for x in (.36, -1.22, -2.04):
            tube([(x, s * .70, 1.80), (x, s * .70, 1.97)], .035, "black")
    for x in (.42, -.42, -1.26, -2.10):
        box(x - .055, x + .055, -.70, .70, 1.94, 2.02, "black", edge=.015)
    kit.label("snorkel")
    # Snorkel up the right hand pillar.
    tube([(1.55, -.97, 1.14), (1.16, -.99, 1.24), (.70, -.91, 1.80), (.52, -.91, 1.86)], .055, "black", 8)
    assembled(body, cabin)
    kit.label("exhaust")
    tube([(-2.30, -.545, .47), (-2.60, -.545, .47)], .065, "chrome", 12)
    tube([(-2.59, -.545, .47), (-2.605, -.545, .47)], .045, "black", 12)
    kit.wheels(AXLES, 1.68, .41, .30, 28, 6, "grey", .05)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin, turns=0)
    s.panel("bonnet", [(2.33, 0), (2.33, .66), (1.27, .70), (1.27, 0)], "top", mirror=True, r=.03, hinge=(1.27, 0, 1.26))
    s.panel("door_front", [(.835, .49), (.835, 1.27), (.56, 1.750), (-.20, 1.750), (-.20, .49)], "left", both=True, r=.03, hinge=(.835, .945, .9))
    s.panel("door_rear", [(-.20, .49), (-.20, 1.750), (-1.26, 1.750), (-1.26, 1.13), (-.955, 1.045), (-.70, .64), (-.70, .49)], "left", both=True, r=.03, hinge=(-.20, .945, .9))
    s.panel("tailgate", [(0, .80), (.63, .80), (.63, 1.745), (0, 1.745)], "back", mirror=True, r=.03, hinge=(-2.42, .63, 1.2))
    s.glass([(1.11, 0), (1.09, .72), (.74, .68), (.74, 0)], "top", mirror=True)
    s.glass([(0, 1.34), (.58, 1.34), (.57, 1.69), (0, 1.69)], "back", mirror=True)
    s.glass([(.78, 1.31), (.535, 1.705), (-.155, 1.705), (-.155, 1.31)], "left", both=True)
    s.glass([(-.245, 1.31), (-.245, 1.705), (-1.215, 1.705), (-1.215, 1.31)], "left", both=True)
    s.glass([(-1.33, 1.31), (-1.33, 1.705), (-2.16, 1.705), (-2.21, 1.31)], "left", both=True)
    s.handle(-.09, 1.08, "door_front", "black")
    s.handle(-.90, 1.09, "door_rear", "black")
    # Face: a dark panel, square lamps in it, ambers outside.
    s.pocket([(0, .80), (.88, .80), (.88, 1.08), (0, 1.08)], "front", "trim", .014, mirror=True, r=.02)
    s.insert([(.45, .825), (.70, .825), (.70, 1.055), (.45, 1.055)], "front", "lens", both=True, r=.015)
    s.insert([(.73, .825), (.86, .825), (.86, 1.055), (.73, 1.055)], "front", "amber", both=True, r=.015)
    for z in (.835, .915, .995):
        s.insert([(0, z), (.40, z), (.40, z + .045), (0, z + .045)], "front", "black", mirror=True, r=.008)
    s.done()
    kit.surface()
    line([(2.29, .27), (1.31, .30)], "top", w=.028)
    kit.label()
