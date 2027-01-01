"""A big broad muscle coupe: a blunt full-width nose, a very long bonnet, twin stripes and a short deck."""
import math

import kit
from kit import both, box, crisp, prism, shell
from skin import Skin

SIZE, LOOK = (5.00, 1.95), "cut"
ENGINE = "front"
AXLES = (1.416, -1.534)


def build():
    rows = [(2.50, .80, .90, .28, .52, .74, .82, .77), (2.455, .84, .945, .20, .52, .80, .86, .83), (2.30, .86, .965, .17, .52, .845, .87, .88),
            (1.85, .87, .975, .16, .54, .91, .85, .93), (1.42, .875, .975, .16, .55, .945, .84, .955), (.95, .87, .95, .16, .55, .96, .82, .975),
            (.30, .86, .925, .16, .55, .975, .80, .99), (-.55, .86, .93, .16, .56, .99, .80, 1.0), (-1.10, .87, .965, .16, .58, 1.025, .83, 1.01),
            (-1.53, .875, .975, .17, .60, 1.05, .85, 1.02), (-2.00, .87, .965, .22, .61, 1.035, .85, 1.025), (-2.38, .85, .945, .28, .60, 1.01, .84, 1.02),
            (-2.455, .83, .925, .31, .60, .99, .83, 1.0), (-2.50, .79, .885, .36, .58, .94, .80, .96)]
    body = shell([crisp(r) for r in rows])
    base = [(.74, 0, .94), (.69, .52, .94), (.48, .735, .94), (-.20, .76, .95), (-1.10, .76, .97), (-1.56, .72, .98), (-1.76, .52, .99), (-1.79, 0, .99)]
    roof = [(.00, 0, 1.36), (-.03, .46, 1.355), (-.14, .58, 1.35), (-.34, .61, 1.345), (-.92, .61, 1.34), (-1.13, .56, 1.33), (-1.19, .36, 1.33), (-1.20, 0, 1.34)]
    cabin = kit.cabin(base, roof, 1.42)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 5.00, 1.95)
    body["half"] = .975
    kit.arches(body, AXLES, .415, .31)
    kit.label("splitter")
    # Front splitter and black sills.
    prism([(2.28, 0), (2.28, .82), (2.44, .78), (2.52, .55), (2.52, 0)], "z", .15, .22, "black", both=True)
    kit.label()
    box(-1.05, .93, .84, .945, .15, .25, "black", edge=.02, both=True)
    # The scoop in the bonnet.
    kit.label("bonnet")
    prism([(1.42, .90), (1.46, .995), (1.88, 1.01), (1.95, .90)], "y", -.14, .14, "black", edge=.025)
    kit.label("wing")
    # A lip on the end of the boot.
    prism([(-2.16, .99), (-2.26, 1.09), (-2.39, 1.085), (-2.36, .97)], "y", -.80, .80, edge=.012)
    for s in (1, -1):
        kit.label("mirror")
        prism([(.46, .97), (.44, 1.08), (.52, 1.10), (.62, 1.05), (.62, .97)], "y", s * .80, s * 1.005, edge=.02)
        kit.tube([(.54, s * .70, .93), (.54, s * .88, 1.02)], .024, "black", 8)
    assembled(body, cabin)
    kit.label("exhaust")
    for y in (-.585, .585):
        kit.tube([(-2.30, y, .30), (-2.54, y, .30)], .07, "chrome", 12)
        kit.tube([(-2.53, y, .30), (-2.546, y, .30)], .052, "black", 12)
    kit.wheels(AXLES, 1.65, .36, .28, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.34, 0), (2.33, .68), (1.50, .67), (.66, .745), (.76, .56), (.79, 0)], "top", mirror=True, r=.04, hinge=(.78, 0, .98))
    s.panel("door", [(.56, .28), (.60, .66), (.52, .94), (.45, 1.04), (-.10, 1.322), (-.53, 1.33), (-.53, .95), (-.68, .82), (-.72, .28)], "left", both=True, r=.05, hinge=(.58, .94, .7))
    s.panel("boot", [(-1.85, 0), (-1.85, .64), (-2.13, .68), (-2.13, 0)], "top", mirror=True, r=.04, hinge=(-1.85, 0, 1.02))
    # Twin stripes: nose, bonnet, roof and boot. They go under the scoop, and on over the lip.
    for x0, x1 in ((.70, 2.44), (-1.22, .02), (-2.19, -1.70)):
        s.paint([(x0, .05), (x1, .05), (x1, .21), (x0, .21)], "top", "grey")
    s.panel("bumper_front", [(1.76, 0), (1.76, .485), (2.8, .485), (2.8, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.88, 0), (-1.88, .60), (-2.8, .60), (-2.8, 0)], "through", r=0)
    s.pocket([(.775, 0), (.745, .55), (.64, .66), (.535, .64), (.485, .51), (.50, 0)], "top", "black", .004, mirror=True, r=.05)
    s.glass([(0, 1.02), (.49, 1.02), (.487, 1.10), (.475, 1.20), (.45, 1.287), (0, 1.30)], "front", mirror=True)
    s.glass([(.345, 1.06), (-.125, 1.282), (-.485, 1.285), (-.485, 1.06)], "left", both=True)
    s.glass([(-.575, 1.06), (-.575, 1.285), (-.81, 1.275), (-1.10, 1.07)], "left", both=True)
    s.glass([(-1.27, 0), (-1.26, .43), (-1.62, .51), (-1.66, 0)], "top", mirror=True)
    s.handle(-.47, .85)
    s.pocket([(.88, .34), (1.14, .37), (1.14, .49), (.88, .50)], "top", depth=.02, both=True, r=.01)
    # Face: one thin dark grille from side to side, two round lamps at each end.
    s.pocket([(0, .53), (.855, .53), (.865, .73), (0, .73)], "front", depth=.02, mirror=True)
    for y in (.59, .765):
        s.insert([(y + .076 * math.cos(math.tau * i / 24), .63 + .076 * math.sin(math.tau * i / 24)) for i in range(24)], "front", "lens", both=True, r=0)
    s.pocket([(0, .29), (.60, .29), (.66, .44), (0, .44)], "front", mirror=True)
    s.lamp([(.70, .355), (.80, .36), (.80, .415), (.70, .41)], "front", "amber", r=.01)
    # Tail: a dark band the full width, a ring of red each side.
    s.pocket([(0, .24), (.85, .24), (.86, .54), (0, .54)], "quarter", "trim", .016, mirror=True, far=.7)
    for q in ([(.34, .43), (.84, .43), (.845, .515), (.34, .515)], [(.34, .265), (.84, .265), (.84, .345), (.34, .345)],
              [(.34, .355), (.43, .355), (.43, .42), (.34, .42)]):
        s.insert(q, "quarter", "red", both=True, far=.7, r=.006)
    s.insert([(.75, .355), (.84, .355), (.84, .42), (.75, .42)], "quarter", "amber", both=True, far=.7, r=.006)
    s.pocket([(0, .36), (.66, .36), (.64, .47), (0, .47)], "back", mirror=True)
    s.done()
    kit.surface()
    both([(-2.37, .05), (-2.18, .05), (-2.18, .21), (-2.37, .21)], "top", "grey", lift=.008)
    kit.label()
