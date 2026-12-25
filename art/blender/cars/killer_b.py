"""A short folded paper rally hatch: box flares, a roof scoop, louvres over a mid engine."""
import kit
from kit import across, both, box, crisp, dome, line, prism, shell

SIZE, LOOK = (3.85, 1.74), "cut"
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
    # The spoiler off the end of the roof.
    prism([(-1.08, 1.40), (-1.15, 1.475), (-1.38, 1.50), (-1.39, 1.455), (-1.19, 1.385)], "y", -.71, .71, "black", edge=.012)
    for s in (1, -1):
        # Side intakes behind the doors, standing proud.
        prism([(-.50, .58), (-.56, .90), (-.84, .90), (-.74, .58)], "y", s * .76, s * .845, "black", edge=.015)
        prism([(-.74, .58), (-.84, .90), (-.92, .88), (-.86, .58)], "y", s * .76, s * .845, "paint", edge=.02)
        prism([(.62, .93), (.60, 1.04), (.68, 1.06), (.76, 1.00), (.76, .93)], "y", s * .76, s * .91, "black", edge=.018)
    # Two pipes in the middle.
    for y in (-.09, .09):
        kit.tube([(-1.76, y, .32), (-1.99, y, .32)], .058, "chrome", 12)
        kit.tube([(-1.98, y, .32), (-1.996, y, .32)], .043, "black", 12)

    kit.surface(cabin)
    # Glass: an upright screen, deep side windows.
    across([(.86, 0), (.83, .54), (.77, .68), (.41, .61), (.41, 0)], "top", "glass", far=.6)
    both([(.68, .99), (.34, 1.31), (-.20, 1.32), (-.20, .99)], "left", "glass")
    both([(-.29, .99), (-.29, 1.32), (-1.02, 1.32), (-1.24, 1.08), (-1.18, .99)], "left", "glass")
    # Stripes over the roof and down the back, louvres between them.
    kit.surface(body, cabin)
    bands = [("crimson", .500, .553), ("sky", .553, .607), ("navy", .607, .660)]
    for mat, a, b in bands:
        for x0, x1 in ((.90, 1.92), (-1.18, .36), (-1.57, -1.18), (-1.92, -1.57)):
            both([(x0, a), (x1, a), (x1, b), (x0, b)], "top", mat, lift=.010, far=.9, grid=.03)
    for x in (-1.29, -1.41, -1.53, -1.65, -1.77):
        across([(x + .035, 0), (x + .035, .43), (x - .04, .43), (x - .04, 0)], "top", "black", lift=.014, far=.6, grid=.025)

    kit.surface(body)
    # Vents in the bonnet.
    for x in (1.38, 1.18):
        both([(x + .08, .14), (x + .04, .42), (x - .05, .42), (x - .01, .14)], "top", "black", lift=.010)
    # The black grille with four square lamps, carried over the lip to show from above.
    across([(0, .47), (.70, .47), (.70, .70), (0, .70)], "front", "black", far=.6)
    for y in (.30, .55):
        both([(y - .095, .515), (y + .095, .515), (y + .095, .665), (y - .095, .665)], "front", "lens", lift=.016, far=.6)
        both([(1.905, y - .09), (1.905, y + .09), (1.815, y + .09), (1.815, y - .09)], "top", "lens", lift=.016, far=.3)
    across([(0, .28), (.55, .29), (.52, .41), (0, .41)], "front", "black", far=.6)
    both([(.58, .30), (.70, .31), (.70, .40), (.58, .40)], "front", "amber", far=.6)
    # Tail: a black panel, square lamps over its corners.
    across([(0, .68), (.55, .68), (.55, .84), (0, .84)], "back", "black", far=.6)
    both([(.52, .66), (.73, .66), (.73, 1.03), (.52, 1.03)], "quarter", "red", far=.7, lift=.016, grid=.025)
    both([(.54, .68), (.71, .68), (.71, .745), (.54, .745)], "back", "amber", lift=.026, far=.6)
    across([(0, .36), (.58, .37), (.56, .50), (0, .50)], "back", "black", far=.6)
    # Shut lines.
    line([(.80, .90), (.72, .60), (.68, .32), (-.38, .32), (-.42, .95)], "left")
    line([(1.84, .44), (.96, .47)], "top")
    kit.wheels(AXLES, 1.50, .32, .24, 28, 6, "rim", .04)
