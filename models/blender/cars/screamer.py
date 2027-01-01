"""A mid-engined wedge in sharp folds: cab far forward, scooped flanks, the engine under glass."""
import kit
from kit import across, both, box, crisp, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.68, 2.02), "cut"
ENGINE = "rear"


def build():
    #     x     sill  wide  low  mid  shoulder w    deck
    rows = [(2.34, .40, .50, .20, .30, .40, .42, .41), (2.22, .64, .76, .16, .34, .48, .66, .475),
            (1.90, .84, .955, .14, .42, .66, .76, .58), (1.45, .88, .99, .14, .50, .80, .76, .67),
            (1.05, .88, .965, .14, .50, .82, .74, .75), (.55, .86, .90, .14, .48, .80, .72, .80),
            (.0, .85, .875, .14, .48, .80, .70, .83), (-.40, .85, .89, .14, .50, .84, .68, .86),
            (-.80, .88, .995, .15, .54, .93, .74, .89), (-1.35, .89, 1.01, .16, .58, .97, .80, .92),
            (-1.80, .87, 1.0, .22, .60, .97, .82, .93), (-2.20, .82, .97, .28, .62, .95, .82, .93),
            (-2.34, .76, .91, .34, .64, .90, .77, .89)]
    body = shell([crisp(r) for r in rows])
    base = [(1.22, 0, .78), (1.13, .42, .78), (.82, .64, .78), (.30, .68, .79), (-.15, .67, .81), (-.45, .62, .83), (-.66, .44, .84), (-.68, 0, .84)]
    roof = [(.42, 0, 1.195), (.39, .32, 1.19), (.29, .45, 1.18), (.02, .48, 1.175), (-.18, .47, 1.17), (-.30, .42, 1.165), (-.36, .28, 1.17), (-.37, 0, 1.18)]
    cabin = kit.cabin(base, roof, 1.232)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.68, 2.02)
    body["half"] = 1.01
    kit.arches(body, (1.332, -1.388), .40, .32)

    # Buttresses running back from the roof beside the engine glass.
    for s in (1, -1):
        prism([(-.30, .85), (-.34, 1.145), (-.60, 1.09), (-1.50, .93), (-1.50, .85)], "y", s * .46, s * .66, edge=.035)
    kit.label("wing")
    # A black blade right across the tail, and the splitter.
    prism([(-1.92, .99), (-1.96, 1.045), (-2.21, 1.085), (-2.24, 1.045), (-2.16, .99)], "y", -.90, .90, "black", edge=.010)
    box(-2.14, -2.02, .55, .63, .86, 1.03, "black", both=True)
    kit.label("splitter")
    prism([(2.00, 0), (2.00, .90), (2.18, .84), (2.37, .48), (2.39, 0), ], "z", .12, .20, "black", both=True)
    for s in (1, -1):
        kit.label("mirror")
        a, b = .80, .98
        prism([(.82, .82), (.80, .93), (.88, .95), (.97, .90), (.97, .82)], "y", s * a, s * b, edge=.015)
        kit.tube([(.86, s * .68, .77), (.88, s * .84, .875)], .02, "black", 8)
    assembled(body, cabin)
    kit.label("exhaust")
    for y in (.505, .747):
        for s in (1, -1):
            kit.tube([(-2.20, s * y, .39), (-2.42, s * y, .39)], .065, "chrome", 12)
            kit.tube([(-2.41, s * y, .39), (-2.426, s * y, .39)], .048, "black", 12)
    kit.wheels((1.332, -1.388), 1.68, .35, .30, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.14, 0), (2.11, .42), (1.80, .60), (1.25, .62), (1.27, .42), (1.285, 0)], "top", mirror=True, r=.06, hinge=(1.28, 0, .72))
    s.panel("door", [(.84, .235), (.89, .55), (.83, .83), (.37, 1.15), (-.055, 1.158), (-.055, .86), (-.08, .72), (-.40, .585), (-.50, .40), (-.46, .235)],
            "left", both=True, r=.05, hinge=(.86, .88, .6))
    # The engine's cover, with its window.
    s.panel("boot", [(-.77, 0), (-.77, .44), (-1.67, .42), (-1.73, 0)], "top", mirror=True, r=.05, hinge=(-.77, 0, .88))
    s.panel("bumper_front", [(1.65, 0), (1.65, .425), (2.6, .425), (2.6, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.70, 0), (-1.70, .56), (-2.6, .56), (-2.6, 0)], "through", r=0)
    s.pocket([(1.255, 0), (1.235, .40), (1.10, .58), (.92, .61), (.95, 0)], "top", "black", .004, mirror=True)
    s.glass([(1.10, 0), (1.08, .22), (1.01, .38), (.87, .485), (.69, .445), (.54, .402), (.47, .37), (.48, 0)], "top", mirror=True)
    s.glass([(.63, .90), (.32, 1.112), (-.015, 1.118), (-.015, .90)], "left", both=True)
    s.glass([(-.10, .90), (-.10, 1.118), (-.24, 1.108), (-.45, .94), (-.41, .90)], "left", both=True)
    s.glass([(-.82, 0), (-.82, .40), (-1.62, .37), (-1.67, 0)], "top", mirror=True)
    s.handle(.02, .795)
    s.pocket([(1.70, 0), (1.70, .26), (1.42, .36), (1.345, .30), (1.36, 0)], "top", depth=.03, mirror=True)
    # Big curved scoops behind the doors.
    s.pocket([(-.12, .74), (-.50, .60), (-.62, .34), (-.88, .34), (-.86, .72), (-.56, .76)], "left", depth=.05, both=True, r=.09)
    # Slim lamps swept back along the wings.
    s.pocket([(2.22, .52), (2.17, .72), (1.94, .885), (1.78, .90), (1.95, .785), (2.10, .62)], "top", "trim", .014, both=True, r=.015)
    s.insert([(2.20, .553), (2.155, .705), (2.02, .806), (1.995, .760), (2.11, .635)], "top", "lens", both=True, r=.010)
    s.insert([(2.007, .816), (1.94, .866), (1.84, .876), (1.98, .775)], "top", "amber", both=True, r=.010)
    s.pocket([(0, .19), (.34, .19), (.40, .33), (0, .34)], "front", mirror=True)
    s.pocket([(.50, .20), (.80, .24), (.82, .36), (.56, .35)], "front", both=True)
    # Tail: a dark panel with two angled lamps each side.
    s.pocket([(0, .60), (.66, .62), (.88, .70), (.85, .865), (0, .865)], "back", depth=.012, mirror=True)
    s.insert([(.50, .68), (.64, .68), (.71, .83), (.57, .83)], "back", "red", both=True, r=.01)
    s.insert([(.69, .69), (.82, .715), (.835, .825), (.76, .825)], "back", "amber", both=True, r=.01)
    s.pocket([(0, .30), (.86, .34), (.84, .48), (0, .48)], "back", mirror=True)
    s.done()
    kit.surface()
    # Louvres behind the roof, and under the glass a spine with a ribbed cover each side of it.
    across([(-.50, 0), (-.50, .40), (-.74, .42), (-.74, 0)], "top", "black", lift=.010, far=.3)
    for x in (-.565, -.645):
        across([(x, 0), (x, .37), (x - .03, .37), (x - .03, 0)], "top", "trim", lift=.016, far=.3)
    across([(-.94, 0), (-.94, .075), (-1.50, .065), (-1.50, 0)], "top", "trim", lift=.008, far=.3)
    both([(-.98, .13), (-.98, .31), (-1.44, .28), (-1.44, .13)], "top", "trim", lift=.008, far=.3)
    for x in (-1.07, -1.20, -1.33):
        both([(x, .15), (x, .28), (x - .045, .28), (x - .045, .15)], "top", "black", lift=.014, far=.3)
    line([(-.45, .20), (.74, .20)], "left", w=.035, mat="black")
    kit.label()
