"""A round shell with a teardrop cabin, its lamps standing on the wings."""
import math

import kit
from kit import across, dome, half, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.25, 1.74), "cut"
ENGINE = "rear"


def build():
    #     x     sill  wide  low  mid  shoulder w    deck
    rows = [(2.13, .30, .40, .24, .42, .50, .30, .50), (2.02, .56, .68, .18, .44, .60, .50, .56),
            (1.80, .70, .82, .15, .46, .74, .62, .62), (1.45, .76, .875, .15, .50, .84, .66, .69),
            (.95, .78, .86, .15, .50, .875, .67, .78), (.45, .78, .815, .15, .50, .87, .69, .85),
            (.0, .78, .80, .15, .50, .86, .71, .87), (-.45, .78, .825, .15, .50, .89, .72, .90),
            (-.90, .80, .90, .15, .52, .93, .73, .93), (-1.35, .80, .91, .17, .55, .92, .70, .92),
            (-1.75, .70, .83, .24, .58, .84, .62, .87), (-2.0, .56, .67, .32, .60, .74, .52, .78),
            (-2.13, .40, .48, .38, .58, .66, .40, .68)]
    body = shell([half(r) for r in rows])
    base = [(.80, 0, .82), (.74, .40, .82), (.52, .62, .82), (.05, .70, .82), (-.45, .69, .82), (-.98, .56, .82), (-1.42, .34, .82), (-1.58, 0, .82)]
    roof = [(.10, 0, 1.25), (.06, .28, 1.24), (-.06, .45, 1.21), (-.26, .50, 1.21), (-.50, .49, 1.21), (-.72, .40, 1.21), (-.86, .24, 1.21), (-.90, 0, 1.21)]
    mid = [((a[0] + b[0]) / 2 + (.02 if i < 3 else -.03 if i > 4 else 0), (a[1] + b[1]) / 2 * 1.05, 1.06) for i, (a, b) in enumerate(zip(base, roof))]
    crown = [(-.38 + (x + .38) * .55, y * .55, 1.30) for x, y, z in roof]
    cabin = dome([[(x * 1.0, y, .70) for x, y, z in base], base, mid, roof, crown], 0)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.25, 1.74)
    body["half"] = .87
    kit.arches(body, (1.195, -1.075), .375, .30)
    kit.label("wing")
    # A tail kicked up off the engine lid.
    prism([(-1.66, .84), (-1.72, .92), (-2.03, 1.01), (-2.05, .97), (-1.98, .80)], "y", -.60, .60, edge=.012)
    for s in (1, -1):
        kit.label("mirror")
        prism([(.40, .90), (.40, 1.0), (.47, 1.02), (.54, .98), (.54, .90)], "y", s * .74, s * .90, edge=.02)
        kit.tube([(.47, s * .60, .86), (.47, s * .80, .93)], .025, "paint", 8)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    z = .37  # out through the tail, where the car's seen from behind
    for y in (-.50, .50):
        kit.tube([(-1.95, y, z), (-2.17, y, z)], .045, "chrome", 12)
        kit.tube([(-2.16, y, z), (-2.176, y, z)], .032, "black", 12)
    kit.wheels((1.195, -1.075), 1.46, .33, .27, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin, blend=.07)
    s.panel("bonnet", [(1.93, 0), (1.92, .24), (1.82, .38), (1.25, .46), (.90, .56), (.86, .40), (.86, 0)], "top", mirror=True, r=.06, hinge=(.87, 0, .80))
    s.panel("door", [(.44, .24), (.50, .60), (.435, .90), (.08, 1.18), (-.36, 1.205), (-.36, .24)], "left", both=True, r=.05, hinge=(.47, .80, .6))
    s.panel("boot", [(-1.42, 0), (-1.42, .30), (-1.50, .345), (-1.655, .335), (-1.655, 0)], "top", mirror=True, r=.03, hinge=(-1.42, 0, .93))
    s.panel("bumper_front", [(1.62, 0), (1.62, .40), (2.4, .40), (2.4, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.50, 0), (-1.50, .555), (-2.4, .555), (-2.4, 0)], "through", r=0)
    s.pocket([(.84, 0), (.80, .38), (.68, .56), (.52, .59), (.60, 0)], "top", "black", .004, mirror=True)
    s.glass([(.70, 0), (.675, .25), (.61, .40), (.51, .48), (.33, .435), (.20, .392), (.135, .345), (.14, 0)], "top", mirror=True)
    s.glass([(.33, .93), (.07, 1.125), (-.32, 1.155), (-.32, .93)], "left", both=True)
    s.glass([(-.40, .94), (-.40, 1.155), (-.66, 1.12), (-.94, .985), (-.90, .96)], "left", both=True)
    s.glass([(-.92, 0), (-.92, .28), (-1.28, .21), (-1.34, .16), (-1.35, 0)], "top", mirror=True, r=.05)
    s.handle(-.22, .80)
    # The lamps, round, on the tips of the wings.
    ring = lambda r: [(1.785 + r * .98 * math.cos(a), .590 + r * .95 * math.sin(a)) for a in [math.pi * 2 * i / 24 for i in range(24)]]
    s.pocket(ring(.150), "top", "trim", .014, both=True, r=0)
    s.insert(ring(.130), "top", "lens", both=True, r=0)
    s.pocket([(0, .20), (.42, .20), (.46, .27), (.40, .335), (0, .335)], "front", mirror=True, far=.9)
    s.pocket([(.50, .23), (.68, .25), (.66, .36), (.52, .345)], "front", both=True, far=.9)
    s.lamp([(.48, .425), (.66, .425), (.65, .465), (.49, .465)], "front", "amber", rim=.008, r=.008, far=.9)
    # Tail: one thin lamp across it, bent at the corners.
    s.pocket([(0, .652), (.462, .652), (.71, .585), (.735, .685), (.485, .743), (0, .743)], "back", "trim", .012, mirror=True, far=.9)
    s.insert([(0, .665), (.46, .665), (.70, .60), (.72, .675), (.48, .73), (0, .73)], "back", "red", mirror=True, far=.9, r=.01)
    s.insert([(.59, .641), (.69, .614), (.697, .670), (.59, .694)], "back", "amber", .001, both=True, far=.9, r=.006)
    s.pocket([(0, .28), (.50, .30), (.50, .40), (0, .40)], "back", mirror=True, far=.9)
    s.pocket([(-.50, .60), (-.60, .74), (-.72, .72), (-.64, .58)], "left", both=True)
    s.done()
    kit.surface()
    for x in (-1.49, -1.535, -1.58):
        across([(x, 0), (x, .25), (x - .022, .25), (x - .022, 0)], "top", "black", lift=.006)
    line([(-.47, .215), (.60, .215)], "left", w=.03, mat="black")
    kit.label()
