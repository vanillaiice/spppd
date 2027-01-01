"""A short folded paper rally hatch: box flares, a roof scoop, louvres over a mid engine."""
import kit
from kit import across, box, crisp, dome, prism, shell
from skin import Skin

SIZE, LOOK = (3.85, 1.74), "cut"
ENGINE = "rear"
AXLES = (1.224, -1.216)


def build():
    #     x      sill  wide  low  mid  shoulder w    deck
    rows = [(1.925, .66, .74, .28, .46, .66, .69, .685), (1.89, .72, .775, .22, .46, .72, .72, .745), (1.55, .74, .80, .18, .50, .79, .74, .815),
            (.95, .74, .80, .18, .53, .87, .73, .89), (.30, .74, .80, .18, .54, .91, .73, .93), (-.55, .74, .80, .18, .54, .92, .73, .94),
            (-1.20, .74, .80, .19, .55, .94, .74, .955), (-1.65, .73, .80, .23, .56, .945, .74, .96), (-1.88, .72, .785, .29, .56, .94, .72, .955),
            (-1.925, .68, .75, .34, .57, .89, .69, .91)]
    body = shell([crisp(r) for r in rows])
    base = [(.90, 0, .89), (.87, .55, .89), (.78, .74, .90), (0, .755, .91), (-.80, .755, .92), (-1.38, .75, .93), (-1.55, .66, .94), (-1.57, 0, .94)]
    roof = [(.38, 0, 1.385), (.37, .52, 1.385), (.31, .665, 1.385), (-.10, .68, 1.39), (-.70, .68, 1.39), (-1.11, .675, 1.385), (-1.18, .62, 1.38), (-1.19, 0, 1.38)]
    under = [(x, y, z - .13) for x, y, z in base]
    crown = [(-.35 + (x + .35) * .93, y * .92, 1.415) for x, y, z in roof]
    cabin = dome([under, base, roof, crown], 0)
    kit.soften(body)
    kit.bevel(cabin, .045, 2)
    kit.fit([body], 3.85, 1.60)
    body["half"] = .80
    kit.arches(body, AXLES, .37, .30)
    # Bolted on box flares.
    for x in AXLES:
        prism([(x - .57, .22), (x - .53, .64), (x - .38, .83), (x + .38, .83), (x + .53, .64), (x + .57, .22),
               (x + .40, .22), (x + .38, .52), (x + .23, .71), (x - .23, .71), (x - .38, .52), (x - .40, .22)],
              "y", .73, .87, "paint", edge=.025, both=True)
    box(-.66, .66, .78, .83, .18, .30, "black", edge=.012, both=True)
    # The roof scoop, its mouth leaning back so it shows from above.
    prism([(.12, 1.40), (-.04, 1.56), (-.45, 1.54), (-.80, 1.40)], "y", -.25, .25, "paint", edge=.025)
    prism([(.135, 1.41), (.16, 1.425), (-.015, 1.60), (-.04, 1.585)], "y", -.22, .22, "black")
    kit.label("wing")
    # The spoiler off the end of the roof.
    prism([(-1.08, 1.40), (-1.15, 1.475), (-1.38, 1.50), (-1.39, 1.455), (-1.19, 1.385)], "y", -.71, .71, "black", edge=.012)
    for s in (1, -1):
        kit.label()
        # Side intakes behind the doors, standing proud.
        prism([(-.50, .58), (-.56, .90), (-.84, .90), (-.74, .58)], "y", s * .76, s * .845, "black", edge=.015)
        prism([(-.74, .58), (-.84, .90), (-.92, .88), (-.86, .58)], "y", s * .76, s * .845, "paint", edge=.02)
        kit.label("mirror")
        prism([(.62, .93), (.60, 1.04), (.68, 1.06), (.76, 1.00), (.76, .93)], "y", s * .76, s * .91, "black", edge=.018)
        kit.tube([(.70, s * .70, .92), (.70, s * .82, .98)], .02, "black", 8)
    kit.label("exhaust")
    # Two pipes in the middle.
    for y in (-.09, .09):
        kit.tube([(-1.76, y, .32), (-1.99, y, .32)], .058, "chrome", 12)
        kit.tube([(-1.98, y, .32), (-1.996, y, .32)], .043, "black", 12)

    assembled(body, cabin)
    kit.wheels(AXLES, 1.50, .32, .24, 28, 6, "rim", .04)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(1.80, 0), (1.80, .685), (.99, .685), (.99, 0)], "top", mirror=True, r=.03, hinge=(.99, 0, .89))
    s.panel("door", [(.66, .325), (.70, .60), (.735, .96), (.36, 1.345), (-.245, 1.355), (-.245, .325)], "left", both=True, r=.03, hinge=(.72, .80, .6))
    # The whole back lifts, louvres and all.
    s.panel("boot", [(-1.235, 0), (-1.235, .60), (-1.80, .62), (-1.80, 0)], "top", mirror=True, r=.03, hinge=(-1.235, 0, 1.28))
    s.panel("bumper_front", [(1.70, 0), (1.70, .445), (2.4, .445), (2.4, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.70, 0), (-1.70, .535), (-2.4, .535), (-2.4, 0)], "through", r=0)
    s.glass([(.83, 0), (.80, .52), (.755, .63), (.43, .575), (.43, 0)], "top", mirror=True, r=.02)
    s.glass([(.655, 1.0), (.345, 1.305), (-.20, 1.312), (-.20, 1.0)], "left", both=True, r=.02)
    s.glass([(-.29, 1.0), (-.29, 1.312), (-1.01, 1.312), (-1.20, 1.09), (-1.15, 1.0)], "left", both=True, r=.02)
    s.handle(-.12, .82, mat="black")
    for x in (1.38, 1.18):
        s.pocket([(x + .08, .14), (x + .04, .42), (x - .05, .42), (x - .01, .14)], "top", depth=.02, both=True, r=.01)
    # The grille and its four square lamps.
    s.pocket([(0, .48), (.68, .48), (.68, .69), (0, .69)], "front", depth=.016, mirror=True, r=.01)
    for y in (.30, .55):
        s.insert([(y - .10, .50), (y + .10, .50), (y + .10, .67), (y - .10, .67)], "front", "lens", both=True, r=.012)
    s.pocket([(0, .28), (.50, .29), (.48, .41), (0, .41)], "front", mirror=True)
    s.pocket([(.545, .30), (.66, .31), (.66, .41), (.545, .41)], "front", "trim", .010, both=True, r=.01)
    s.insert([(.557, .313), (.648, .322), (.648, .398), (.557, .398)], "front", "amber", both=True, r=.008)
    # Tail: a dark panel with square lamps at its ends.
    s.pocket([(0, .63), (.70, .63), (.70, .865), (0, .865)], "back", depth=.014, mirror=True, r=.01)
    s.insert([(.47, .725), (.685, .725), (.685, .85), (.47, .85)], "back", "red", both=True, r=.01)
    s.insert([(.47, .645), (.685, .645), (.685, .713), (.47, .713)], "back", "amber", both=True, r=.01)
    s.pocket([(0, .36), (.56, .37), (.54, .49), (0, .49)], "back", mirror=True)
    s.done()
    kit.surface()
    # Louvres over the engine.
    for x in (-1.32, -1.44, -1.56, -1.68):
        across([(x + .035, 0), (x + .035, .43), (x - .04, .43), (x - .04, 0)], "top", "black", lift=.010, far=.6, grid=.025)
    kit.label()
