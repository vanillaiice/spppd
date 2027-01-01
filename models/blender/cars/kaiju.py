"""A big square-shouldered coupe: blunt nose, long flat bonnet, four round lamps and a tall wing."""
import math

import kit
from kit import across, crisp, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.60, 1.785), "cut"
ENGINE = "front"
AXLES = (1.299, -1.366)


def build():
    rows = [(2.30, .70, .775, .22, .44, .60, .71, .63), (2.25, .75, .835, .17, .45, .68, .75, .71), (2.08, .77, .865, .16, .47, .755, .76, .79),
            (1.70, .78, .89, .16, .50, .845, .765, .875), (1.31, .79, .895, .16, .52, .885, .765, .905), (.92, .79, .865, .16, .52, .90, .75, .93),
            (.55, .785, .83, .16, .52, .915, .73, .945), (.0, .785, .825, .16, .52, .93, .725, .955), (-.62, .785, .84, .16, .53, .95, .73, .97),
            (-.98, .79, .885, .16, .54, .975, .755, .985), (-1.37, .795, .91, .17, .56, .995, .775, 1.0), (-1.75, .79, .90, .20, .57, .995, .775, 1.01),
            (-2.02, .775, .88, .25, .58, .99, .785, 1.005),
            (-2.09, .77, .875, .27, .57, .965, .785, .985), (-2.30, .72, .825, .34, .50, .65, .76, .67)]
    body = shell([crisp(r) for r in rows])
    base = [(.90, 0, .90), (.85, .48, .90), (.62, .665, .90), (.0, .685, .90), (-.95, .68, .91), (-1.33, .62, .93), (-1.45, .40, .94), (-1.47, 0, .94)]
    roof = [(.20, 0, 1.32), (.17, .40, 1.315), (.06, .515, 1.31), (-.15, .53, 1.305), (-.66, .53, 1.30), (-.80, .48, 1.29), (-.86, .32, 1.29), (-.87, 0, 1.30)]
    cabin = kit.cabin(base, roof, 1.36)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.60, 1.785)
    body["half"] = .8925
    kit.arches(body, AXLES, .395, .30)
    kit.label("wing")
    # The wing: a flat black blade on two stands.
    prism([(-1.68, .98), (-1.82, 1.25), (-1.95, 1.25), (-1.88, .98)], "y", .50, .56, both=True, edge=.008)
    prism([(-1.66, 1.265), (-1.70, 1.295), (-2.05, 1.315), (-2.07, 1.285), (-1.80, 1.235)], "y", -.78, .78, "black", edge=.008)
    prism([(-1.64, 1.22), (-1.66, 1.32), (-2.08, 1.36), (-2.10, 1.23)], "y", .78, .81, edge=.008, both=True)
    for s in (1, -1):
        kit.label("mirror")
        a, b = .73, .89
        prism([(.54, .93), (.52, 1.04), (.60, 1.06), (.70, 1.01), (.70, .93)], "y", s * a, s * b, edge=.02)
        prism([(.57, .945), (.57, .975), (.65, .975), (.65, .945)], "y", s * .58, s * .75, "black")
    kit.label("splitter")
    # A lip under the nose.
    prism([(2.10, 0), (2.10, .74), (2.27, .68), (2.33, .45), (2.33, 0)], "z", .13, .22, "black", both=True)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    kit.tube([(-2.08, -.49, .29), (-2.37, -.49, .29)], .065, "chrome", 12)
    kit.tube([(-2.36, -.49, .29), (-2.376, -.49, .29)], .048, "black", 12)
    kit.wheels(AXLES, 1.48, .34, .26, 28, 6)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.10, 0), (2.09, .40), (1.90, .56), (.99, .645), (1.02, .42), (1.04, 0)], "top", mirror=True, r=.07, hinge=(1.03, 0, .92))
    s.panel("door", [(.56, .24), (.60, .62), (.655, .955), (.15, 1.288), (-.555, 1.292), (-.605, .97), (-.64, .24)], "left", both=True, r=.05,
            hinge=(.58, .80, .6))
    s.panel("boot", [(0, 1.48), (.60, 1.48), (.64, .93), (.26, .86), (.26, .42), (0, .42)], "quarter", mirror=True, hinge=(-1.52, 0, 1.0))
    s.panel("bumper_front", [(1.60, 0), (1.60, .475), (2.6, .475), (2.6, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.65, 0), (-1.65, .66), (-2.6, .66), (-2.6, 0)], "through", r=0)
    s.pocket([(1.015, 0), (.99, .42), (.90, .60), (.70, .585), (.74, 0)], "top", "black", .004, mirror=True)
    s.glass([(.80, 0), (.785, .24), (.75, .37), (.70, .47), (.26, .41), (.28, 0)], "top", mirror=True)
    s.glass([(.515, .99), (.14, 1.248), (-.505, 1.255), (-.555, .99)], "left", both=True)
    s.glass([(-.655, .995), (-.61, 1.25), (-.76, 1.232), (-1.05, 1.01)], "left", both=True)
    s.glass([(-.94, 0), (-.93, .41), (-1.31, .48), (-1.345, 0)], "top", mirror=True)
    s.handle(-.50, .80)
    # Two slanted vents behind each front wheel.
    for x in (.76, .64):
        s.pocket([(x, .66), (x + .075, .66), (x + .165, .82), (x + .09, .82)], "top", depth=.012, both=True, r=.01)
    # Face: a wide mouth, square lamps with an amber corner in one housing.
    s.pocket([(0, .23), (.46, .23), (.56, .34), (.50, .44), (0, .44)], "front", mirror=True)
    s.pocket([(0, .50), (.28, .50), (.26, .555), (0, .555)], "front", depth=.02, mirror=True)
    s.pocket([(.62, .25), (.73, .27), (.72, .39), (.64, .38)], "front", depth=.02, both=True)
    s.pocket([(-1.335, .503), (-.865, .515), (-.885, .668), (-1.315, .623)], "corner", "trim", .014, both=True, r=.012)
    s.insert([(-1.322, .516), (-1.03, .523), (-1.03, .640), (-1.303, .611)], "corner", "lens", both=True, r=.012)
    s.insert([(-1.017, .524), (-.88, .528), (-.898, .653), (-1.017, .641)], "corner", "amber", both=True, r=.012)
    # Tail: two big round lamps a side, each in a dark ring.
    round_ = lambda y, r: [(y + r * math.cos(a), .815 + r * math.sin(a)) for a in [math.pi * 2 * i / 24 for i in range(24)]]
    for y in (.41, .665):
        s.pocket(round_(y, .112), "back", depth=.012, both=True, r=0)
        s.insert(round_(y, .092), "back", "red", both=True, r=0)
        s.insert(round_(y, .035), "back", "trim" if y > .5 else "amber", .001, both=True, r=0)
    s.pocket([(0, .30), (.54, .32), (.54, .44), (0, .44)], "back", mirror=True)
    s.done()
    kit.surface()
    across([(0, .50), (.20, .50), (.20, .62), (0, .62)], "back", "grey", far=.6)
    line([(1.95, .22), (1.05, .30)], "top", grid=.03, lift=.007)  # a broad low bulge on the bonnet
    kit.label()
