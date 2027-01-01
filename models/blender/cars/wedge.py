"""The flattest wedge there is: one slope from nose to roof, cab far forward, a V wing over a chopped tail."""
import kit
from kit import box, crisp, dome, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.20, 2.00), "cut"
ENGINE = "rear"
AXLES = (1.130, -1.370)


def build():
    #     x     sill  wide  low  mid  shoulder w    deck
    rows = [(2.12, .54, .64, .22, .31, .39, .58, .40), (2.05, .60, .72, .16, .32, .425, .65, .435),
            (1.80, .72, .84, .14, .36, .52, .75, .53), (1.45, .83, .955, .13, .45, .65, .85, .645),
            (1.13, .87, .995, .13, .50, .755, .87, .735), (.80, .86, .955, .13, .50, .765, .84, .775),
            (.40, .84, .89, .13, .48, .745, .78, .79), (-.40, .84, .89, .14, .48, .76, .78, .80),
            (-.80, .87, .96, .15, .52, .83, .84, .845), (-1.10, .89, 1.0, .16, .55, .885, .89, .885),
            (-1.70, .89, 1.0, .18, .57, .90, .89, .90), (-2.00, .86, .98, .26, .58, .89, .87, .89),
            (-2.10, .83, .95, .30, .58, .87, .84, .875)]
    body = shell([crisp(r) for r in rows])
    base = [(1.16, 0, .73), (1.10, .46, .73), (.88, .66, .73), (.45, .70, .74), (-.30, .70, .75), (-.68, .65, .77), (-.90, .44, .79), (-.92, 0, .79)]
    roof = [(.12, 0, 1.05), (.11, .34, 1.048), (.06, .45, 1.04), (-.08, .49, 1.04), (-.36, .49, 1.04), (-.46, .46, 1.035), (-.52, .32, 1.035), (-.53, 0, 1.045)]
    crown = [(-.2 + (x + .2) * .6, y * .6, 1.07) for x, y, z in roof]
    cabin = dome([[(x, y, z - .14) for x, y, z in base], base, roof, crown], 0)
    # Flat planes: the edges are only just taken off.
    kit.bevel(body, .035, 2), kit.bevel(cabin, .035, 2)
    kit.fit([body], 4.20, 2.00)
    body["half"] = 1.0
    kit.arches(body, AXLES, .385, .32)

    # A square air box standing on each shoulder behind the cab.
    prism([(-.60, .78), (-.68, 1.04), (-1.04, 1.04), (-1.12, .85)], "y", .56, .86, "black", edge=.018, both=True)
    box(-.685, -.665, .60, .82, .91, 1.005, "trim", both=True)
    kit.label("wing")
    # The V wing on its two stands.
    for s in (1, -1):
        prism([(-1.74, .87), (-1.86, 1.13), (-2.00, 1.13), (-1.94, .87)], "y", s * .40, s * .47, "black", edge=.008)
    prism([(-1.56, 0), (-1.92, 1.00), (-2.23, 1.00), (-1.92, 0)], "z", 1.115, 1.165, "black", edge=.012, both=True)
    kit.label()
    # Square black lips round the arches.
    for x in AXLES:
        out = [(-.49, .24), (-.43, .59), (-.25, .745), (.25, .745), (.43, .59), (.49, .24)]
        inner = [(.39, .24), (.36, .55), (.21, .69), (-.21, .69), (-.36, .55), (-.39, .24)]
        prism([(x + u, z) for u, z in out + inner], "y", .93, 1.005, "black", edge=.012, both=True)
    kit.label("splitter")
    # Splitter.
    prism([(1.90, 0), (1.90, .70), (2.04, .69), (2.16, .55), (2.16, 0)], "z", .12, .16, "black", both=True)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    for y in (.50, .74):
        for s in (1, -1):
            kit.tube([(-1.98, s * y, .39), (-2.21, s * y, .39)], .065, "chrome", 12)
            kit.tube([(-2.20, s * y, .39), (-2.216, s * y, .39)], .048, "black", 12)
    kit.wheels(AXLES, 1.64, .34, .31, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin, blend=.03, turns=6)
    s.panel("bonnet", [(1.93, 0), (1.93, .36), (1.35, .37), (1.33, .72), (1.25, .72), (1.215, .50), (1.23, 0)], "top", mirror=True, r=.03, hinge=(1.22, 0, .73))
    s.panel("door", [(.60, .24), (.65, .60), (.68, .745), (.62, .815), (.15, .992), (.03, 1.010), (-.335, 1.010), (-.335, .24)], "left", both=True, r=.03, hinge=(.75, .86, .6))
    # The engine's cover, with its three louvres.
    s.panel("boot", [(-.97, 0), (-.97, .42), (-1.66, .42), (-1.66, 0)], "top", mirror=True, r=.03, hinge=(-.97, 0, .88))
    s.panel("bumper_front", [(1.47, 0), (1.47, .29), (2.6, .29), (2.6, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.70, 0), (-1.70, .505), (-2.6, .505), (-2.6, 0)], "through", r=0)
    s.pocket([(1.195, 0), (1.15, .46), (1.04, .55), (.95, .45), (.98, 0)], "top", "black", .004, mirror=True)
    s.glass([(1.05, 0), (1.0, .40), (.86, .49), (.24, .34), (.23, 0)], "top", mirror=True, r=.02)
    s.glass([(.49, .830), (.10, .960), (.05, .968), (-.285, .968), (-.285, .825)], "left", both=True, r=.02)
    s.glass([(-.40, .86), (-.40, .96), (-.435, .96), (-.485, .90), (-.485, .86)], "left", both=True, r=.015)
    s.glass([(-.635, 0), (-.635, .32), (-.72, .32), (-.72, 0)], "top", mirror=True, r=.01)
    for x in (-1.10, -1.30, -1.50):
        s.pocket([(x, 0), (x, .36), (x - .09, .36), (x - .09, 0)], "top", depth=.02, mirror=True, r=.01)
    # A sharp duct cut into each door, opening behind it.
    s.pocket([(.42, .655), (-.29, .712), (-.29, .56)], "left", depth=.02, both=True, r=.01)
    s.pocket([(-.38, .715), (-.60, .735), (-.585, .42), (-.41, .42), (-.38, .52)], "left", depth=.05, both=True, r=.01)
    s.popup([(1.80, .42), (1.78, .65), (1.38, .67), (1.41, .41)], 24)
    # The nose's lamps: fogs inside, turn signals outside.
    s.pocket([(.14, .305), (.63, .305), (.61, .380), (.14, .380)], "front", "trim", .010, both=True, r=.006)
    s.insert([(.152, .316), (.37, .316), (.37, .369), (.152, .369)], "front", "lens", name="fog", both=True, r=.005)
    s.insert([(.38, .316), (.616, .316), (.60, .369), (.38, .369)], "front", "amber", both=True, r=.005)
    s.pocket([(0, .185), (.52, .19), (.50, .262), (0, .262)], "front", mirror=True)
    # Tail: a black panel with wide lamps.
    s.pocket([(0, .53), (.90, .55), (.89, .835), (0, .835)], "back", depth=.014, mirror=True, r=.01)
    s.insert([(.46, .60), (.80, .61), (.815, .80), (.48, .80)], "back", "red", both=True, r=.01)
    s.insert([(.812, .61), (.875, .612), (.87, .80), (.827, .80)], "back", "amber", both=True, r=.008)
    s.pocket([(0, .33), (.88, .34), (.86, .475), (0, .475)], "back", mirror=True)
    s.done()
    kit.surface()
    line([(1.90, .20), (1.26, .215)], "top")
    kit.label()
