"""A fast super SUV: wedge nose, high waist, a low roof falling to the tail, black angular arches."""
import bpy

import kit
from kit import across, both, box, crisp, decal, dome, line, prism, shell, tube

SIZE, LOOK = (5.10, 2.02), "cut"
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
    box(2.34, 2.57, -.70, .70, .30, .42, "black", edge=.03)
    box(-2.57, -2.36, -.82, .82, .40, .66, "black", edge=.04)
    # Roof spoiler and a lip on the tail.
    prism([(-1.66, 1.44), (-1.82, 1.475), (-2.10, 1.43), (-2.10, 1.385), (-1.82, 1.37)], "y", -.58, .58, "black", edge=.012)
    prism([(-2.34, 1.16), (-2.54, 1.235), (-2.56, 1.19), (-2.46, 1.12)], "y", -.50, .50, "paint", edge=.012)
    for s in (1, -1):
        prism([(.62, 1.13), (.60, 1.24), (.70, 1.27), (.80, 1.20), (.78, 1.13)], "y", s * .90, s * 1.05, "black", edge=.025)
        tube([(.72, s * .76, 1.10), (.70, s * .93, 1.18)], .03, "black")
    kit.surface()
    # Glass.
    kit.surface(cabin)
    across([(.99, 0), (.94, .50), (.73, .70), (.25, .50), (.27, 0)], "top", "glass")
    both([(.66, 1.19), (.12, 1.47), (-.40, 1.49), (-.40, 1.19)], "left", "glass")
    both([(-.50, 1.195), (-.50, 1.49), (-1.00, 1.47), (-1.62, 1.33), (-1.20, 1.215)], "left", "glass")
    across([(-.08, 0), (-.10, .40), (-1.12, .37), (-1.14, 0)], "top", "glass", lift=.01)
    across([(-1.95, 0), (-1.95, .46), (-2.23, .50), (-2.24, 0)], "top", "glass", far=.6)
    kit.surface(body)
    # Two hard creases down the bonnet, and the shut line round it.
    line([(2.45, .30), (1.08, .46)], "top", w=.034)
    line([(2.42, .46), (1.60, .72), (1.02, .76)], "top", w=.022)
    # Creases over the hips.
    line([(-1.05, .79), (-1.75, .86), (-2.38, .66)], "top", w=.024)
    line([(1.10, .80), (.10, .74), (-.90, .88)], "left", w=.02)
    # Lamps: a sharp Y in a black housing.
    both([(2.55, .52), (2.50, .74), (2.22, .94), (1.93, .93), (2.20, .72), (2.40, .50)][::-1], "top", "trim", far=.4)
    both([(2.52, .66), (2.32, .81), (2.01, .915), (2.02, .85), (2.29, .735), (2.33, .65), (2.46, .54), (2.50, .58), (2.40, .675), (2.39, .72)][::-1],
         "top", "lens", far=.4, lift=.014)
    both([(.55, .63), (.84, .66), (.82, .75), (.56, .72)], "front", "trim", far=.5)
    both([(.57, .66), (.81, .69), (.80, .72), (.58, .695)], "front", "lens", far=.5, lift=.014)
    # The big low grille, in angular pieces.
    across([(0, .38), (.34, .38), (.47, .54), (.38, .66), (0, .66)], "front", "black", far=.5)
    both([(.52, .36), (.85, .42), (.83, .58), (.60, .62), (.44, .54)], "front", "black", far=.5)
    # Tail: slim lamps and a thin black bar between.
    across([(0, .945), (.50, .945), (.50, 1.005), (0, 1.005)], "back", "black", far=.5)
    both([(.46, .91), (.85, .87), (.89, 1.04), (.46, 1.03)], "back", "trim", far=.5, lift=.01)
    both([(.50, .94), (.83, .915), (.85, 1.0), (.50, 1.005)], "back", "red", far=.5, lift=.018)
    # Their top edge runs over the corner, to show from above.
    both([(.54, .43), (.84, .43), (.80, .72), (.54, .72)], "quarter", "red", far=.3, lift=.02)
    across([(0, .72), (.30, .72), (.30, .86), (0, .86)], "back", "trim", far=.5)
    # Door shut lines.
    line([(.90, 1.04), (.96, .52), (-.45, .50), (-.45, 1.09)], "left")
    line([(-.45, .50), (-.82, .53), (-.98, .86), (-1.30, 1.12)], "left")
    for y in (.505, .75):
        for s in (1, -1):
            tube([(-2.44, s * y, .53), (-2.63, s * y, .53)], .075, "chrome", 6)
            tube([(-2.62, s * y, .53), (-2.636, s * y, .53)], .052, "black", 6)
    kit.wheels(AXLES, 1.72, .40, .32, 28, 5, "grey")
