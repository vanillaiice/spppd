"""A low short nose, a long flat roof and a hatch dropping steeply at the back."""
import kit
from kit import across, box, crisp, prism, shell
from skin import Skin

SIZE, LOOK = (4.20, 1.72), "cut"
ENGINE = "front"


def build():
    #     x      sill  wide  low  mid  shoulder w    deck
    rows = [(2.10, .60, .68, .26, .42, .56, .56, .59), (2.05, .70, .77, .19, .43, .62, .63, .645), (1.82, .75, .825, .17, .46, .70, .68, .725),
            (1.45, .76, .855, .16, .50, .79, .71, .815), (1.17, .77, .86, .16, .52, .83, .72, .855), (.80, .765, .84, .16, .52, .87, .73, .90),
            (.25, .765, .825, .16, .52, .90, .735, .925), (-.45, .765, .825, .16, .52, .915, .74, .94), (-1.10, .77, .845, .16, .53, .93, .74, .95),
            (-1.45, .77, .86, .17, .54, .94, .735, .96), (-1.80, .765, .845, .20, .55, .945, .735, .965), (-2.04, .74, .815, .27, .56, .94, .72, .96),
            (-2.10, .69, .77, .34, .57, .88, .68, .91)]
    body = shell([crisp(r) for r in rows])
    base = [(.98, 0, .88), (.93, .50, .88), (.68, .675, .89), (0, .70, .90), (-.90, .70, .92), (-1.70, .685, .93), (-2.02, .58, .93), (-2.05, 0, .93)]
    roof = [(.22, 0, 1.30), (.18, .42, 1.29), (.04, .54, 1.285), (-.30, .565, 1.29), (-.95, .565, 1.29), (-1.56, .545, 1.28), (-1.72, .46, 1.265), (-1.74, 0, 1.27)]
    cabin = kit.cabin(base, roof, 1.345)
    kit.soften(body), kit.soften(cabin)
    kit.fit([body], 4.20, 1.72)
    body["half"] = .86
    kit.arches(body, (1.168, -1.452), .365, .30)
    kit.label("wing")
    # A lip over the rear window.
    prism([(-1.60, 1.27), (-1.70, 1.32), (-1.91, 1.29), (-1.91, 1.245), (-1.74, 1.23)], "y", -.54, .54, "black", edge=.012)
    for s in (1, -1):
        kit.label("mirror")
        prism([(.58, .93), (.57, 1.03), (.65, 1.05), (.73, 1.0), (.73, .93)], "y", s * .73, s * .89, edge=.02)
        kit.tube([(.66, s * .64, .90), (.66, s * .78, .97)], .025, "paint", 8)
    kit.label()
    kit.label("brake_light")
    box(-1.925, -1.905, 0, .34, 1.252, 1.287, "red", both=True)
    kit.label()
    assembled(body, cabin)
    kit.label("exhaust")
    kit.tube([(-1.90, -.47, .27), (-2.14, -.47, .27)], .055, "chrome", 12)
    kit.tube([(-2.13, -.47, .27), (-2.146, -.47, .27)], .04, "black", 12)
    kit.wheels((1.168, -1.452), 1.48, .31, .24, 28, 5)


def assembled(body, cabin):
    kit.label()
    s = Skin(body, cabin)
    s.panel("bonnet", [(2.0, 0), (1.99, .34), (1.84, .42), (1.40, .585), (1.01, .625), (1.05, .42), (1.075, 0)], "top", mirror=True, r=.06,
            hinge=(1.07, 0, .87), mat="black")
    s.panel("door", [(.72, .24), (.765, .62), (.71, .925), (.165, 1.27), (-.38, 1.278), (-.38, .24)], "left", both=True, r=.05, hinge=(.74, .80, .6))
    # The hatch: from the roof's end down between the lamps.
    s.panel("tailgate", [(0, 1.52), (.49, 1.52), (.60, .97), (.60, .90), (.49, .83), (.49, .53), (0, .53)], "quarter", mirror=True, hinge=(-1.74, 0, 1.26))
    s.panel("bumper_front", [(1.45, 0), (1.45, .465), (2.5, .465), (2.5, 0)], "through", r=0)
    s.panel("bumper_rear", [(-1.70, 0), (-1.70, .60), (-2.5, .60), (-2.5, 0)], "through", r=0)
    s.pocket([(1.05, 0), (1.025, .42), (.94, .61), (.74, .60), (.80, 0)], "top", "black", .004, mirror=True)
    s.glass([(.875, 0), (.86, .24), (.82, .38), (.765, .49), (.275, .42), (.30, 0)], "top", mirror=True)
    s.glass([(.545, .98), (.14, 1.228), (-.335, 1.238), (-.335, .98)], "left", both=True)
    s.glass([(-.425, .98), (-.425, 1.238), (-1.16, 1.230), (-1.48, 1.05), (-1.43, .995)], "left", both=True)
    s.glass([(0, 1.44), (.45, 1.42), (.51, 1.07), (0, 1.07)], "quarter", mirror=True)
    s.handle(-.27, .80)
    # Face: a lamp round each corner of the nose, a slot, a wide mouth, and amber beside it.
    s.lamp([(-1.19, .495), (-.80, .515), (-.785, .615), (-1.17, .575)], "corner")
    s.pocket([(0, .49), (.28, .49), (.30, .555), (0, .555)], "front", depth=.02, mirror=True)
    s.pocket([(0, .24), (.44, .24), (.48, .31), (.42, .40), (0, .40)], "front", mirror=True)
    s.lamp([(.55, .28), (.68, .29), (.67, .37), (.55, .37)], "front", "amber")
    # Tail: red behind the amber.
    s.lamp([(.53, .68), (.755, .68), (.745, .91), (.55, .91)], "back", "red", rim=.010)
    s.insert([(.55, .695), (.735, .695), (.735, .755), (.55, .755)], "back", "amber", .001, both=True, r=.008)
    s.pocket([(0, .30), (.56, .32), (.56, .42), (0, .42)], "back", mirror=True)
    s.done()
    kit.surface()
    across([(0, .68), (.24, .68), (.24, .80), (0, .80)], "back", "grey", far=.5)
    kit.label()
