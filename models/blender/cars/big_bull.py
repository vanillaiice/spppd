"""A fast super SUV: wedge nose, high waist, a low roof falling to the tail, black angular arches."""
import bpy

import kit
from kit import box, crisp, dome, line, prism, shell, tube
from skin import Skin

SIZE, LOOK = (5.10, 2.02), "cut"
ENGINE = "front"
AXLES = (1.60, -1.40)


def arch(o, x):
    """A six cornered arch, higher off the road than kit.arches cuts."""
    p = [(x - .55, .10), (x - .53, .58), (x - .30, .89), (x + .30, .89), (x + .53, .58), (x + .55, .10)]
    for cut in prism(p, "y", .66, 1.3, "black", both=True):
        kit.parts.remove(cut)
        kit.modify(o, "BOOLEAN", operation="DIFFERENCE", solver="EXACT", object=cut, material_mode="TRANSFER")
        kit.apply(o)
        bpy.data.objects.remove(cut)


def build():
    #     x      sill  wide  low  mid  shoulder w    deck
    rows = [(2.55, .66, .78, .38, .56, .70, .60, .71), (2.47, .80, .91, .32, .57, .78, .70, .80), (2.20, .89, .985, .33, .62, .90, .77, .90),
            (1.65, .91, 1.01, .34, .68, 1.04, .80, 1.01), (1.15, .89, .985, .34, .65, 1.07, .80, 1.10), (.75, .87, .95, .34, .62, 1.07, .79, 1.15),
            (0, .86, .935, .34, .62, 1.08, .78, 1.13), (-.70, .87, .955, .34, .66, 1.11, .77, 1.13), (-1.20, .91, 1.01, .35, .72, 1.17, .76, 1.15),
            (-1.70, .91, 1.01, .37, .74, 1.19, .76, 1.17), (-2.15, .89, .99, .42, .76, 1.18, .75, 1.19), (-2.47, .84, .94, .50, .78, 1.15, .72, 1.18),
            (-2.55, .77, .87, .58, .78, 1.10, .66, 1.14)]
    body = shell([crisp(r) for r in rows])
    base = [(1.08, 0, 1.08), (1.02, .50, 1.08), (.76, .79, 1.07), (0, .815, 1.08), (-1.0, .80, 1.11), (-1.85, .76, 1.14), (-2.30, .64, 1.14), (-2.34, 0, 1.14)]
    roof = [(.20, 0, 1.55), (.16, .40, 1.545), (.01, .56, 1.54), (-.40, .60, 1.575), (-.95, .59, 1.555), (-1.50, .565, 1.47), (-1.79, .49, 1.405), (-1.83, 0, 1.41)]
    under = [(x, y, z - .15) for x, y, z in base]
    near = [tuple(a[i] + (b[i] - a[i]) * .93 for i in range(3)) for a, b in zip(base, roof)]
    crown = [(-.8 + (x + .8) * .93, y * .90, z + .045) for x, y, z in roof]
    middle = [(-.8 + (x + .8) * .7, y * .55, z + .065) for x, y, z in roof]
    cabin = dome([under, base, near, roof, crown, middle], 0)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 5.10, 2.02)
    body["half"] = 1.01
    for x in AXLES:
        arch(body, x)
    # Angular black trims round the arches, black sills the whole length.
    for x in AXLES:
        prism([(x - .66, .36), (x - .62, .66), (x - .34, .985), (x + .34, .985), (x + .62, .66), (x + .66, .36),
               (x + .53, .36), (x + .50, .57), (x + .28, .86), (x - .28, .86), (x - .50, .57), (x - .53, .36)],
              "y", .91, 1.04, "black", edge=.015, both=True)
    box(-.82, 1.02, .80, .985, .30, .50, "black", edge=.03, both=True)
    box(2.14, 2.46, .70, .93, .31, .46, "black", edge=.03, both=True)
    box(-2.45, -1.99, .70, .94, .39, .56, "black", edge=.03, both=True)
    # Splitter and diffuser.
    kit.label("splitter")
    box(2.34, 2.57, -.70, .70, .30, .42, "black", edge=.03)
    kit.label("diffuser")
    box(-2.57, -2.36, -.82, .82, .40, .66, "black", edge=.04)
    kit.label("wing")
    # Roof spoiler and a lip on the tail.
    prism([(-1.66, 1.44), (-1.82, 1.475), (-2.10, 1.43), (-2.10, 1.385), (-1.82, 1.37)], "y", -.58, .58, "black", edge=.012)
    prism([(-2.34, 1.16), (-2.54, 1.235), (-2.56, 1.19), (-2.46, 1.12)], "y", -.50, .50, "paint", edge=.012)
    for s in (1, -1):
        kit.label("mirror")
        prism([(.62, 1.13), (.60, 1.24), (.70, 1.27), (.80, 1.20), (.78, 1.13)], "y", s * .90, s * 1.05, "black", edge=.025)
        tube([(.72, s * (.70), 1.05), (.70, s * .93, 1.18)], .03, "black")
    assembled(body, cabin)
    kit.label("exhaust")
    for y in (.505, .75):
        for s in (1, -1):
            tube([(-2.44, s * y, .53), (-2.63, s * y, .53)], .075, "chrome", 6)
            tube([(-2.62, s * y, .53), (-2.636, s * y, .53)], .052, "black", 6)
    kit.wheels(AXLES, 1.72, .40, .32, 28, 5, "grey")


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.43, 0), (2.42, .44), (1.62, .70), (1.12, .775), (1.10, .52), (1.14, 0)], "top", mirror=True, r=.05, hinge=(1.13, 0, 1.1))
    s.panel("door_front", [(.89, .515), (.92, .80), (.87, 1.05), (.75, 1.168), (.105, 1.512), (-.45, 1.545), (-.45, .515)], "left", both=True, r=.04, hinge=(.91, .95, .8))
    s.panel("door_rear", [(-.45, .515), (-.45, 1.545), (-1.04, 1.525), (-1.30, 1.44), (-1.30, 1.16), (-1.10, 1.02), (-.80, .72), (-.77, .515)], "left", both=True, r=.04,
            hinge=(-.45, .95, .8))
    s.pocket([(1.10, 0), (1.06, .48), (.95, .62), (.865, .62), (.79, .52), (.86, 0)], "top", "black", .004, mirror=True, r=.05)
    s.glass([(0, 1.15), (.505, 1.15), (.492, 1.28), (.476, 1.40), (.45, 1.47), (0, 1.48)], "front", mirror=True)
    s.glass([(.63, 1.19), (.09, 1.467), (-.405, 1.488), (-.405, 1.19)], "left", both=True)
    s.glass([(-.495, 1.195), (-.495, 1.488), (-1.00, 1.468), (-1.25, 1.405), (-1.25, 1.21)], "left", both=True)
    s.glass([(-1.355, 1.225), (-1.355, 1.375), (-1.58, 1.325)], "left", both=True, r=.015)
    s.glass([(-.08, 0), (-.10, .40), (-1.12, .37), (-1.14, 0)], "top", mirror=True)
    s.glass([(-1.95, 0), (-1.95, .43), (-2.20, .46), (-2.21, 0)], "top", mirror=True)
    s.handle(-.33, 1.0, "door_front", "black")
    s.handle(-.97, 1.12, "door_rear", "black")
    # Lamps: a sharp Y in a black housing.
    s.pocket([(2.52, .52), (2.47, .73), (2.21, .91), (1.96, .90), (2.20, .72), (2.40, .50)], "top", "trim", .014, both=True, r=.012)
    s.insert([(2.50, .545), (2.45, .70), (2.33, .80), (2.32, .72), (2.41, .64), (2.42, .52)], "top", "lens", both=True, r=.008)
    s.insert([(2.30, .74), (2.31, .812), (2.19, .885), (2.02, .885), (2.20, .775)], "top", "amber", both=True, r=.008)
    # The big low grille, in angular pieces.
    s.pocket([(0, .435), (.36, .435), (.45, .54), (.37, .65), (0, .65)], "front", depth=.04, mirror=True)
    s.pocket([(.55, .475), (.83, .475), (.82, .585), (.61, .625), (.50, .55)], "front", depth=.04, both=True)
    # Tail: slim lamps and a thin black bar between.
    s.pocket([(0, .945), (.44, .945), (.46, .915), (.83, .885), (.85, 1.03), (.46, 1.02), (.44, 1.005), (0, 1.005)], "back", "trim", .014, mirror=True, r=.01)
    s.insert([(.475, .932), (.815, .902), (.832, 1.013), (.475, 1.004)], "back", "red", both=True, r=.01)
    s.insert([(.488, .943), (.565, .936), (.565, .996), (.488, .993)], "back", "amber", .001, both=True, r=.006)
    s.pocket([(0, .70), (.32, .70), (.32, .86), (0, .86)], "back", "trim", .012, mirror=True)
    s.done()
    kit.surface()
    line([(2.38, .30), (1.18, .44)], "top", w=.022)
    line([(-1.05, .79), (-1.75, .86), (-2.38, .66)], "top", w=.018)
    kit.label()
