"""A folded sheet hot hatch: glass roof, a black spoiler over the hatch, square pixel lamps."""
import kit
from kit import across, box, crisp, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.45, 1.88), "cut"
ENGINE = "none"


def build():
    rows = [(2.225, .72, .79, .25, .45, .62, .68, .65), (2.18, .80, .87, .19, .46, .69, .76, .72), (1.92, .83, .92, .18, .50, .77, .79, .81),
            (1.42, .84, .94, .17, .52, .85, .81, .89), (.95, .83, .90, .17, .52, .89, .78, .94), (.35, .83, .875, .17, .52, .91, .76, .96),
            (-.45, .83, .875, .17, .53, .93, .76, .97), (-1.02, .84, .91, .17, .55, .96, .79, .99), (-1.47, .85, .94, .19, .57, .98, .81, 1.0),
            (-1.90, .83, .915, .24, .59, .99, .79, 1.01), (-2.17, .80, .875, .30, .60, .97, .76, .99), (-2.225, .75, .82, .35, .60, .92, .72, .95)]
    body = shell([crisp(r) for r in rows])
    base = [(1.24, 0, .91), (1.18, .52, .91), (.92, .73, .91), (.0, .765, .91), (-1.10, .76, .92), (-1.85, .72, .94), (-2.09, .56, .95), (-2.13, 0, .95)]
    roof = [(.36, 0, 1.46), (.33, .42, 1.455), (.22, .56, 1.445), (-.10, .60, 1.445), (-.90, .595, 1.45), (-1.58, .57, 1.44), (-1.76, .42, 1.42), (-1.79, 0, 1.425)]
    cabin = kit.cabin(base, roof, 1.50)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.45, 1.88)
    body["half"] = .94
    kit.arches(body, (1.381, -1.469), .41, .30)
    # Black sills and the lip with its red line.
    box(-1.04, .96, .80, .915, .16, .31, "black", edge=.02, both=True)
    kit.label("splitter")
    box(2.06, 2.24, -.72, .72, .20, .27, "black", edge=.01)
    box(2.21, 2.26, -.66, .66, .27, .31, "red")
    kit.label("diffuser")
    box(-2.25, -2.08, -.72, .72, .27, .46, "black", edge=.02)
    kit.label("wing")
    # The spoiler off the back of the roof.
    prism([(-1.56, 1.42), (-1.62, 1.51), (-1.99, 1.50), (-2.0, 1.46), (-1.74, 1.38)], "y", -.64, .64, "black", edge=.012)
    for s in (1, -1):
        kit.label("mirror")
        prism([(.74, .99), (.72, 1.08), (.80, 1.10), (.88, 1.05), (.88, .99)], "y", s * .86, s * 1.07, "black", edge=.02)
        kit.tube([(.80, s * (.66), .94), (.80, s * .90, 1.02)], .025, "black")
    kit.label()
    # Square tail lamps in a row.
    for y in (.13, .34, .56):
        box(-2.245, -2.19, y - .065, y + .065, .80, .90, "red" if y < .5 else "amber", both=True)
    assembled(body, cabin)
    kit.wheels((1.381, -1.469), 1.62, .35, .27, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.09, 0), (2.07, .50), (1.70, .68), (1.21, .735), (1.28, .50), (1.30, 0)], "top", mirror=True, r=.06, hinge=(1.30, 0, .90))
    s.panel("door_front", [(.925, .345), (.975, .62), (.98, .90), (.91, 1.0), (.355, 1.400), (-.355, 1.412), (-.355, .345)], "left", both=True, r=.05,
            hinge=(.96, .86, .6))
    s.panel("door_rear", [(-.355, .345), (-.355, 1.412), (-1.24, 1.402), (-1.27, 1.0), (-1.20, .84), (-1.04, .70), (-.985, .345)], "left", both=True,
            r=.05, hinge=(-.355, .86, .6))
    s.panel("tailgate", [(0, 1.58), (.50, 1.57), (.62, 1.0), (.66, .90), (.64, .80), (0, .80)], "quarter", mirror=True, hinge=(-1.80, 0, 1.40))
    s.panel("bumper_front", [(1.70, 0), (1.70, .475), (2.5, .475), (2.5, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.80, 0), (-1.80, .70), (-2.5, .70), (-2.5, 0)], "through", r=0)
    # Glass: screen, a great roof, the hatch.
    s.pocket([(1.275, 0), (1.255, .48), (1.18, .66), (.98, .64), (1.02, 0)], "top", "black", .004, mirror=True)
    s.glass([(0, .99), (.53, .99), (.505, 1.13), (.465, 1.27), (.40, 1.38), (0, 1.395)], "front", mirror=True)
    s.glass([(.24, 0), (.20, .50), (-1.42, .49), (-1.45, 0)], "top", mirror=True)
    s.glass([(0, 1.49), (.44, 1.49), (.51, 1.04), (0, 1.04)], "quarter", mirror=True)
    s.glass([(.835, 1.005), (.325, 1.36), (-.315, 1.368), (-.315, 1.005)], "left", both=True)
    s.glass([(-.395, 1.005), (-.395, 1.368), (-1.195, 1.355), (-1.225, 1.005)], "left", both=True)
    s.glass([(-1.32, 1.01), (-1.285, 1.352), (-1.38, 1.345), (-1.76, 1.08), (-1.66, 1.015)], "left", both=True)
    s.handle(-.23, .85, "door_front", "black")
    s.handle(-1.09, .87, "door_rear", "black")
    # Face: a dark band with three square lenses a side, and a wide mouth.
    s.pocket([(0, .50), (.80, .50), (.80, .60), (0, .60)], "front", depth=.012, mirror=True)
    for y in (.45, .58, .71):
        s.insert([(y - .045, .512), (y + .045, .512), (y + .045, .588), (y - .045, .588)], "front", "lens" if y < .7 else "amber", both=True, r=.006)
    s.pocket([(0, .30), (.62, .32), (.55, .44), (0, .44)], "front", mirror=True)
    # Tail: the dark band the squares sit in.
    s.pocket([(0, .765), (.76, .765), (.76, .915), (0, .915)], "back", depth=.006, mirror=True)
    s.done()
    kit.surface()
    across([(-.50, 0), (-.50, .48), (-.55, .48), (-.55, 0)], "top", "black")
    # The crease falling across the doors.
    fine = dict(grid=.03, lift=.007)
    line([(.90, .417), (-.335, .678)], "left", w=.03, **fine)
    line([(-.375, .687), (-.98, .815)], "left", w=.03, **fine)
    kit.label()
