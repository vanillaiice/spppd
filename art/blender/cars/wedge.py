"""The flattest wedge there is: one slope from nose to roof, cab far forward, a V wing over a chopped tail."""
import kit
from kit import across, both, box, crisp, dome, line, prism, shell

SIZE, LOOK = (4.20, 2.00), "cut"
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
    # The V wing on its two stands.
    for s in (1, -1):
        prism([(-1.74, .87), (-1.86, 1.13), (-2.00, 1.13), (-1.94, .87)], "y", s * .40, s * .47, "black", edge=.008)
    prism([(-1.56, 0), (-1.92, 1.00), (-2.23, 1.00), (-1.92, 0)], "z", 1.115, 1.165, "black", edge=.012, both=True)
    # Square black lips round the arches.
    for x in AXLES:
        out = [(-.49, .24), (-.43, .59), (-.25, .745), (.25, .745), (.43, .59), (.49, .24)]
        inner = [(.39, .24), (.36, .55), (.21, .69), (-.21, .69), (-.36, .55), (-.39, .24)]
        prism([(x + u, z) for u, z in out + inner], "y", .93, 1.005, "black", edge=.012, both=True)
    # Splitter.
    prism([(1.90, 0), (1.90, .70), (2.04, .69), (2.16, .55), (2.16, 0)], "z", .12, .16, "black", both=True)
    kit.surface()
    # Three louvres across the engine cover.
    for x in (-1.10, -1.30, -1.50):
        across([(x, 0), (x, .36), (x - .09, .36), (x - .09, 0)], "top", "black", lift=.010, far=.3)
    kit.surface(cabin)
    # Glass: the screen, trapezoid side windows and a slot at the back.
    across([(1.06, 0), (1.01, .44), (.87, .575), (.18, .41), (.17, 0)], "top", "glass")
    both([(.76, .825), (.11, 1.015), (-.27, 1.015), (-.31, .825)], "left", "glass", lift=.014)
    both([(-.37, .83), (-.35, 1.01), (-.46, 1.005), (-.70, .83)], "left", "glass", lift=.014)
    across([(-.62, 0), (-.62, .34), (-.73, .34), (-.73, 0)], "top", "glass")
    kit.surface(body)
    # A sharp duct cut into each door, running up onto the shoulder.
    both([(.42, .66), (-.62, .76), (-.60, .42), (-.40, .42)], "left", "black", far=.3)
    both([(.36, .845), (-.20, .80), (-.78, .80), (-.66, .90), (-.20, .885)], "top", "black", lift=.010, far=.3)
    # Closed pop-up lids and the bonnet's creases.
    line([(1.80, .42), (1.78, .66), (1.38, .73), (1.41, .41), (1.80, .42)], "top", w=.022)
    line([(2.04, .20), (1.18, .22)], "top")
    line([(2.03, .68), (1.82, .78), (1.20, .83)], "top")
    # Lamps along the nose edge: small white inside, amber outside.
    both([(2.085, .16), (2.085, .36), (1.99, .36), (1.99, .16)], "top", "lens", lift=.012, far=.3)
    both([(2.085, .40), (2.085, .60), (2.04, .665), (1.98, .68), (1.98, .40)], "top", "amber", lift=.012, far=.3)
    both([(.16, .31), (.36, .31), (.36, .375), (.16, .375)], "front", "lens", far=.3, lift=.012)
    both([(.40, .31), (.62, .31), (.60, .375), (.40, .375)], "front", "amber", far=.3, lift=.012)
    across([(0, .185), (.52, .19), (.50, .27), (0, .27)], "front", "black", far=.6)
    # Tail: a black panel with wide lamps, their tops folding over the edge.
    across([(0, .53), (.93, .55), (.92, .84), (0, .84)], "back", "black", far=.5)
    both([(.48, .60), (.84, .61), (.86, .80), (.50, .80)], "back", "red", far=.5, lift=.012)
    both([(.86, .61), (.90, .61), (.90, .80), (.88, .80)], "back", "amber", far=.5, lift=.012)
    both([(-2.04, .48), (-2.04, .86), (-2.10, .86), (-2.10, .48)], "top", "red", lift=.014, far=.1)
    across([(0, .33), (.88, .34), (.86, .48), (0, .48)], "back", "black", far=.6)
    # Doors.
    line([(.88, .76), (.90, .50), (.76, .22), (-.66, .22), (-.74, .50), (-.60, .80)], "left", far=.3)
    for y in (.50, .74):
        for s in (1, -1):
            kit.tube([(-1.98, s * y, .39), (-2.21, s * y, .39)], .065, "chrome", 12)
            kit.tube([(-2.20, s * y, .39), (-2.216, s * y, .39)], .048, "black", 12)
    kit.wheels(AXLES, 1.64, .34, .31, 28, 5)
