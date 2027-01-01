"""A boxy liftback: a wedge nose with its lamps popped up, an upright cabin and a small ducktail."""
import kit
from kit import across, both, crisp, prism, shell
from skin import Skin

SIZE, LOOK = (4.20, 1.64), "cut"
ENGINE = "front"
LAMPS_UP = True  # in the race its pop-ups are up


def build():
    #     x      sill  wide  low  mid  shoulder w    deck
    rows = [(2.10, .68, .74, .25, .41, .54, .66, .56), (2.06, .73, .785, .20, .42, .60, .71, .62), (1.75, .74, .81, .18, .45, .69, .735, .71),
            (1.35, .75, .82, .17, .48, .77, .745, .79), (.90, .75, .815, .17, .50, .84, .745, .865), (.30, .75, .805, .17, .50, .86, .745, .885),
            (-.50, .75, .805, .17, .50, .87, .745, .89), (-1.20, .75, .82, .17, .51, .88, .75, .90), (-1.65, .75, .815, .19, .52, .89, .745, .91),
            (-1.90, .745, .81, .22, .53, .895, .74, .915), (-2.05, .73, .795, .26, .54, .895, .73, .915), (-2.10, .70, .755, .31, .55, .85, .70, .88)]
    body = shell([crisp(r) for r in rows])
    base = [(.88, 0, .84), (.84, .55, .84), (.66, .675, .84), (0, .685, .85), (-.80, .685, .86), (-1.50, .655, .87), (-1.78, .56, .87), (-1.80, 0, .87)]
    roof = [(.24, 0, 1.29), (.21, .46, 1.285), (.11, .545, 1.28), (-.15, .56, 1.285), (-.55, .56, 1.285), (-.74, .54, 1.27), (-.83, .46, 1.255), (-.85, 0, 1.26)]
    cabin = kit.cabin(base, roof, 1.33)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.20, 1.64)
    body["half"] = .82
    kit.arches(body, (1.128, -1.272), .355, .28)
    kit.label("wing")
    # The ducktail.
    prism([(-1.78, .88), (-1.90, .93), (-2.09, .97), (-2.10, .94), (-2.06, .86)], "y", -.70, .70, edge=.012)
    kit.label()
    for s in (1, -1):
        kit.label("mirror")
        prism([(.52, .88), (.52, .99), (.62, 1.0), (.68, .96), (.68, .88)], "y", s * .72, s * .85, "black", edge=.018)
        kit.tube([(.60, s * .65, .86), (.60, s * .76, .92)], .022, "black", 8)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    kit.tube([(-1.90, -.45, .27), (-2.14, -.45, .27)], .052, "chrome", 12)
    kit.tube([(-2.13, -.45, .27), (-2.146, -.45, .27)], .038, "black", 12)
    kit.wheels((1.128, -1.272), 1.42, .30, .23, 28, 8)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(1.98, 0), (1.97, .285), (1.46, .305), (1.45, .655), (1.0, .66), (.93, .62), (.93, 0)], "top", mirror=True, r=.03, hinge=(.93, 0, .87), mat="black")
    s.panel("door", [(.62, .235), (.64, .60), (.62, .93), (.18, 1.265), (-.345, 1.275), (-.345, .235)], "left", both=True, r=.04, hinge=(.63, .80, .6))
    s.panel("tailgate", [(-.87, 0), (-.87, .505), (-1.66, .525), (-1.70, 0)], "top", mirror=True, r=.04, hinge=(-.87, 0, 1.26))
    s.panel("bumper_front", [(1.50, 0), (1.50, .455), (2.4, .455), (2.4, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.62, 0), (-1.62, .485), (-2.4, .485), (-2.4, 0)], "through", r=0)
    s.pocket([(.915, 0), (.90, .55), (.80, .63), (.62, .60), (.68, 0)], "top", "black", .004, mirror=True)
    s.glass([(.785, 0), (.75, .49), (.285, .42), (.30, 0)], "top", mirror=True)
    s.glass([(.50, .955), (.155, 1.215), (-.30, 1.225), (-.30, .955)], "left", both=True)
    s.glass([(-.39, .955), (-.39, 1.225), (-.78, 1.20), (-1.20, .985), (-1.15, .955)], "left", both=True)
    s.glass([(-.92, 0), (-.92, .45), (-1.58, .465), (-1.60, 0)], "top", mirror=True)
    s.handle(-.22, .80, mat="black")
    s.popup([(1.86, .325), (1.855, .635), (1.50, .650), (1.50, .340)], 28, up=True)
    # Nose: a slot, amber at the corners, the mouth.
    s.pocket([(0, .485), (.36, .485), (.36, .54), (0, .54)], "front", mirror=True, r=.01)
    s.pocket([(.43, .475), (.71, .475), (.70, .57), (.44, .57)], "front", "trim", .010, both=True, r=.01)
    s.insert([(.442, .487), (.697, .487), (.688, .558), (.452, .558)], "front", "amber", both=True, r=.006)
    s.pocket([(0, .25), (.60, .26), (.61, .41), (0, .41)], "front", mirror=True)
    # Tail: a dark panel, each lamp with its amber end.
    s.pocket([(0, .63), (.72, .63), (.72, .82), (0, .82)], "back", depth=.012, mirror=True)
    s.insert([(.45, .655), (.70, .655), (.70, .795), (.45, .795)], "back", "red", both=True, r=.01)
    s.insert([(.35, .655), (.44, .655), (.44, .795), (.35, .795)], "back", "amber", both=True, r=.01)
    s.pocket([(0, .29), (.60, .30), (.61, .44), (0, .44)], "back", mirror=True)
    s.done()
    kit.surface()
    # Black below a straight line, between the arches and past them.
    for x0, x1 in ((-.90, -.360), (-.330, .605), (.655, .755), (-1.98, -1.645), (1.50, 1.96)):
        both([(x0, .24 if abs(x0) < 1 else .29), (x1, .24 if abs(x1) < 1 else .29), (x1, .445), (x0, .445)], "left", "black", far=.3)
    across([(0, .515), (.20, .515), (.20, .605), (0, .605)], "back", "grey", far=.5)
    kit.label()
