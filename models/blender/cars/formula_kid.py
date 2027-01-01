"""Low poly, like its big brother, but smaller and plainer: a cigar with a raised nose and a roll hoop."""
import kit
from kit import across, both, box, prism, shell

SIZE, LOOK = (4.40, 1.70), "facets"
ENGINE = "none"


def build():
    def ring(x, w, z0, z1, top=.55):
        h = z1 - z0
        return x, [(0, z0), (w * .75, z0), (w, z0 + h * .35), (w * .95, z0 + h * .65), (w * top, z1 - h * .02), (0, z1)]
    # The engine cover falls away from the hoop; the nose stands well up off its wing.
    shell([ring(-1.86, .11, .24, .42), ring(-1.40, .17, .14, .54), ring(-.80, .25, .10, .76), ring(-.36, .29, .10, .86, .45),
           ring(-.18, .30, .10, .84, .45)])
    shell([ring(-.18, .30, .10, .62, .8), ring(.35, .33, .10, .62, .8), ring(.85, .28, .13, .60, .72), ring(1.40, .21, .22, .52, .7),
           ring(1.80, .165, .258, .452, .7)])
    # A pale tip to the nose.
    shell([ring(1.80, .165, .258, .452, .7), ring(1.95, .15, .27, .43, .7), ring(2.13, .08, .30, .38, .7)], "grey")
    # Short plain pods.
    def pod(x, y0, y1, z0, z1, cut):
        return x, [(y0, z0), (y1 - cut * .4, z0), (y1, z0 + cut * .7), (y1, z1 - cut), (y1 - cut, z1 - cut * .15), (y0, z1)]
    for s in (1, -1):
        rows = [pod(.10, .26, .58, .14, .50, .08), pod(-.12, .26, .62, .11, .53, .11), pod(-.62, .24, .54, .10, .48, .12), pod(-1.02, .18, .28, .10, .36, .07)]
        v, f = [], []
        for x, p in rows:
            v += [(x, y * s, z) for y, z in p]
        for i in range(3):
            for j in range(5):
                a = i * 6 + j
                f.append((a, a + 1, a + 7, a + 6))
            f.append((i * 6 + 5, i * 6, i * 6 + 6, i * 6 + 11))
        f += [tuple(range(6)), tuple(range(23, 17, -1))]
        kit.add(v, f, "paint")
    kit.surface()
    prism([(.50, 0), (.50, .34), (.12, .62), (-.80, .62), (-1.35, .32), (-1.35, 0)], "z", .06, .11, "black", both=True)
    kit.label("wing_front")
    # One thick blade in front, on two posts under the nose, and a small wing behind.
    prism([(1.90, .22), (2.20, .15), (2.20, .11), (1.90, .15)], "y", -.80, .80)
    prism([(1.86, .09), (1.86, .33), (2.06, .31), (2.20, .20), (2.20, .09)], "y", .80, .85, both=True)
    box(1.96, 2.08, .07, .10, .17, .32, "black", both=True)
    kit.label("wing")
    prism([(-1.88, .74), (-2.16, .86), (-2.16, .80), (-1.88, .69)], "y", -.48, .48)
    prism([(-1.80, .50), (-1.80, .84), (-1.96, .94), (-2.20, .94), (-2.20, .50)], "y", .48, .54, "black", both=True)
    box(-1.96, -1.88, -.04, .04, .36, .74, "black")
    kit.label()
    # Arms out to the wheels.
    for hub, ins in ((1.566, ((1.86, .15), (1.22, .23))), (-1.134, ((-.80, .24), (-1.50, .15)))):
        for x, y in ins:
            for s in (1, -1):
                for z, d in ((.42, .02), (.22, .0)):
                    kit.tube([(x, y * s, z), (hub, .70 * s, z + d)], .020, "black", 4)
    kit.label("driver")
    # The driver sits out in the open, under a hoop.
    kit.ball(.10, 0, .74, .155, "helmet", 1, False)
    kit.label()
    box(.24, .32, -.09, .09, .66, .73, "black", .01)
    for s in (1, -1):
        kit.tube([(-.20, .17 * s, .78), (-.20, .13 * s, .98), (-.20, 0, 1.04)], .034, "black", 6)
        kit.tube([(-.20, .10 * s, .98), (-.62, .10 * s, .78)], .024, "black", 5)
    kit.prism([(.62, .20), (.58, .22), (.36, .24), (.36, .20)], "z", .60, .70, "black", both=True)
    across([(.64, 0), (.56, .15), (.05, .21), (-.17, .19), (-.17, 0)], "top", "black", smooth=False, far=.12, grid=.12)
    both([(.30, .28), (.55, .28), (.55, .43), (.30, .46)], "front", "black", far=.2, smooth=False)
    across([(0, .25), (.05, .25), (.05, .36), (0, .36)], "back", "red", far=.2, smooth=False)
    # A stripe down the engine cover.
    across([(-.42, 0), (-.42, .055), (-1.80, .05), (-1.80, 0)], "top", "grey", smooth=False, grid=.07, lift=.012)
    kit.label("exhaust")
    kit.tube([(-1.8, 0, .30), (-1.98, 0, .30)], .055, "chrome", 8)
    kit.tube([(-1.97, 0, .30), (-1.99, 0, .30)], .038, "black", 8)
    kit.wheels((1.566,), 1.60, .30, .28, 14, 5, "grey", .04)
    kit.wheels((-1.134,), 1.60, .31, .32, 14, 5, "grey", .04)
