"""A square two box hatch: four doors, long straight roof, thick back pillar, a red line across the nose."""
import kit
from kit import across, box, crisp, line, prism, shell
from skin import Skin

SIZE, LOOK = (4.27, 1.79), "cut"
ENGINE = "front"
AXLES = (1.256, -1.374)


def build():
    #     x       sill  wide  low  mid  shoulder w    deck
    rows = [(2.135, .64, .70, .27, .46, .66, .60, .705), (2.08, .73, .80, .20, .47, .72, .66, .755), (1.86, .77, .855, .17, .50, .78, .70, .81),
            (1.45, .78, .885, .16, .52, .86, .72, .89), (1.12, .79, .895, .16, .54, .90, .73, .93), (.75, .79, .875, .16, .54, .93, .74, .96),
            (.20, .79, .865, .16, .55, .94, .745, .965), (-.55, .79, .865, .16, .55, .95, .745, .97), (-1.15, .79, .885, .16, .55, .96, .745, .975),
            (-1.50, .79, .895, .17, .56, .97, .74, .98), (-1.85, .78, .88, .20, .57, .975, .74, .99), (-2.07, .75, .85, .26, .58, .97, .73, .985),
            (-2.135, .70, .79, .34, .59, .91, .69, .94)]
    body = shell([crisp(r) for r in rows])
    base = [(1.00, 0, .91), (.95, .50, .91), (.72, .70, .92), (.05, .725, .93), (-.90, .725, .95), (-1.82, .715, .95), (-2.09, .62, .95), (-2.12, 0, .95)]
    roof = [(.24, 0, 1.40), (.20, .43, 1.39), (.06, .565, 1.385), (-.30, .59, 1.39), (-.95, .59, 1.39), (-1.62, .575, 1.385), (-1.78, .50, 1.37), (-1.80, 0, 1.375)]
    cabin = kit.cabin(base, roof, 1.445)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], *SIZE)
    body["half"] = SIZE[1] / 2
    kit.arches(body, AXLES, .39, .30)
    kit.label("wing")
    # Roof spoiler, black on top so it reads over the hatch glass.
    prism([(-1.56, 1.375), (-1.66, 1.43), (-1.90, 1.40), (-1.90, 1.355), (-1.75, 1.33)], "y", -.55, .55, "black", edge=.012)
    for s in (1, -1):
        kit.label("mirror")
        prism([(.62, .96), (.61, 1.08), (.70, 1.10), (.79, 1.05), (.79, .96)], "y", s * .77, s * .93, edge=.025)
        kit.tube([(.70, s * .68, .93), (.70, s * .82, 1.00)], .028, "black", 8)
    kit.label()
    kit.label("brake_light")
    box(-1.915, -1.895, 0, .26, 1.363, 1.393, "red", both=True)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    for s in (1, -1):
        y = s * .537
        kit.tube([(-1.93, y, .29), (-2.175, y, .29)], .06, "chrome", 12)
        kit.tube([(-2.165, y, .29), (-2.18, y, .29)], .043, "black", 12)
    kit.wheels(AXLES, 1.54, .33, .24, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(1.95, 0), (1.94, .56), (1.80, .66), (1.05, .69), (1.09, .50), (1.10, 0)], "top", mirror=True, r=.05, hinge=(1.09, 0, .93))
    s.panel("door_front", [(.72, .245), (.79, .62), (.77, .93), (.70, 1.03), (.15, 1.380), (-.39, 1.392), (-.39, .245)], "left", both=True, r=.05, hinge=(.78, .86, .6))
    s.panel("door_rear", [(-.39, .245), (-.39, 1.392), (-1.07, 1.378), (-1.35, 1.19), (-1.385, 1.0), (-1.20, .78), (-.985, .62), (-.95, .245)], "left", both=True, r=.05,
            hinge=(-.39, .86, .6))
    s.panel("tailgate", [(0, .70), (.43, .70), (.47, 1.02), (.555, 1.06), (.51, 1.325), (0, 1.335)], "back", mirror=True, far=.7, hinge=(-1.80, 0, 1.36))
    s.panel("bumper_front", [(1.66, 0), (1.66, .505), (2.5, .505), (2.5, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.76, 0), (-1.76, .585), (-2.5, .585), (-2.5, 0)], "through", r=0)
    s.pocket([(1.075, 0), (1.05, .51), (.96, .62), (.76, .58), (.82, 0)], "top", "black", .004, mirror=True)
    s.glass([(0, .99), (.47, .99), (.448, 1.05), (.44, 1.16), (.42, 1.27), (.385, 1.32), (0, 1.33)], "front", mirror=True)
    s.glass([(.625, 1.03), (.125, 1.335), (-.345, 1.342), (-.345, 1.03)], "left", both=True)
    s.glass([(-.435, 1.03), (-.435, 1.342), (-1.055, 1.328), (-1.30, 1.17), (-1.325, 1.03)], "left", both=True)
    s.glass([(0, 1.085), (.50, 1.085), (.465, 1.285), (0, 1.293)], "back", mirror=True, far=.7)
    s.handle(-.27, .87, "door_front")
    s.handle(-1.13, .89, "door_rear")
    # The grille with its lamps, and the red line through it into them.
    s.pocket([(0, .545), (.745, .575), (.755, .705), (0, .715)], "front", depth=.016, mirror=True)
    s.insert([(.50, .60), (.665, .604), (.668, .693), (.50, .693)], "front", "lens", both=True, r=.012)
    s.insert([(.677, .604), (.725, .605), (.735, .693), (.680, .693)], "front", "amber", both=True, r=.008)
    s.pocket([(0, .25), (.46, .25), (.56, .31), (.46, .47), (0, .47)], "front", mirror=True)
    s.pocket([(.62, .30), (.70, .31), (.68, .43), (.62, .43)], "front", both=True)
    # Tail: square lamps, dark edged.
    s.pocket([(.49, .625), (.81, .635), (.80, .835), (.49, .835)], "back", "trim", .012, both=True)
    s.insert([(.503, .710), (.795, .713), (.788, .822), (.503, .822)], "back", "red", both=True, r=.01)
    s.insert([(.503, .638), (.635, .642), (.635, .699), (.503, .699)], "back", "lens", both=True, r=.008)
    s.insert([(.646, .643), (.797, .647), (.795, .701), (.646, .699)], "back", "amber", both=True, r=.008)
    s.pocket([(0, .30), (.62, .34), (.62, .50), (0, .50)], "back", mirror=True)
    s.done()
    kit.surface()
    line([(1.92, .43), (1.13, .53)], "top", w=.02, lift=.007)  # two pressed lines down the bonnet
    across([(0, .632), (.485, .640), (.485, .662), (0, .656)], "front", "crimson", far=.5, lift=.008)
    across([(0, .76), (.22, .76), (.22, .88), (0, .88)], "back", "grey", far=.5)
    kit.label()
