"""Low poly: a handful of flat planes, fat pods, fat wings, tyres in full view."""
import kit
from kit import across, both, box, prism, shell

SIZE, LOOK = (5.30, 2.00), "facets"
ENGINE = "none"


def build():
    def ring(x, w, z0, z1, top=.55):
        h = z1 - z0
        return x, [(0, z0), (w * .8, z0), (w, z0 + h * .35), (w * .95, z0 + h * .65), (w * top, z1 - h * .02), (0, z1)]
    shell([ring(-2.30, .13, .22, .46), ring(-1.70, .20, .12, .62), ring(-1.0, .28, .10, .86), ring(-.42, .33, .10, 1.02, .42),
           ring(-.22, .34, .10, .98, .42)])
    shell([ring(-.22, .34, .10, .70, .8), ring(.35, .38, .10, .70, .8), ring(.95, .34, .12, .66, .72), ring(1.75, .26, .16, .54, .7),
           ring(2.35, .17, .22, .42, .7), ring(2.56, .10, .26, .36, .7)])
    # Fat pods with their mouths open to the front.
    def pod(x, y0, y1, z0, z1, cut):
        return x, [(y0, z0), (y1 - cut * .4, z0), (y1, z0 + cut * .7), (y1, z1 - cut), (y1 - cut, z1 - cut * .15), (y0, z1)]
    for s in (1, -1):
        rows = [pod(.16, .30, .73, .16, .60, .10), pod(-.10, .30, .78, .12, .64, .13), pod(-.75, .28, .72, .10, .60, .16), pod(-1.50, .20, .34, .10, .42, .08)]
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
    prism([(1.0, 0), (1.0, .70), (.90, .78), (-.90, .78), (-1.0, .68), (-1.04, .46), (-1.75, .40), (-1.75, 0)], "z", .06, .11, "black", both=True)
    kit.label("wing_front")
    # Wings: thick blades and tall end plates.
    for x0, x1, z0, z1 in ((2.10, 2.40, .22, .30), (2.36, 2.65, .15, .21)):
        prism([(x0, z1), (x1, z0 + .02), (x1, z0), (x0, z1 - .05)], "y", -.90, .90)
    prism([(2.02, .10), (2.02, .40), (2.45, .34), (2.65, .20), (2.65, .10)], "y", .90, .98, both=True)
    kit.label("wing")
    prism([(-2.20, .86), (-2.42, .95), (-2.42, .89), (-2.20, .81)], "y", -.62, .62, "black")
    prism([(-2.36, .96), (-2.62, 1.10), (-2.62, 1.04), (-2.36, .91)], "y", -.62, .62)
    prism([(-2.14, .52), (-2.14, .96), (-2.42, 1.16), (-2.65, 1.16), (-2.65, .52)], "y", .62, .70, "black", both=True)
    box(-2.34, -2.26, -.05, .05, .42, .90, "black")
    kit.label()
    # Arms out to the wheels.
    for hub, ins in ((1.705, ((2.05, .16), (1.35, .26))), (-1.395, ((-1.05, .24), (-1.80, .16)))):
        for x, y in ins:
            for s in (1, -1):
                for z, d in ((.44, .05), (.22, .0)):
                    kit.tube([(x, y * s, z), (hub, .74 * s, z + d - .02)], .022, "black", 4)
    # Cockpit: driver, halo, airbox.
    kit.label("driver")
    kit.ball(.12, 0, .80, .165, "helmet", 1, False)
    kit.label()
    box(.20, .30, -.10, .10, .76, .84, "black", .01)
    kit.tube([(.82, 0, .66), (.60, 0, .95), (.44, .20, .97), (-.06, .29, .93), (-.20, .27, .80)], .034, "black", 6)
    kit.tube([(.60, 0, .95), (.44, -.20, .97), (-.06, -.29, .93), (-.20, -.27, .80)], .034, "black", 6)
    across([(.70, 0), (.60, .15), (.05, .22), (-.20, .20), (-.20, 0)], "top", "black", smooth=False, far=.12, grid=.12)
    across([(0, .84), (.13, .86), (.10, .97), (0, .99)], "front", "black", far=.15, smooth=False)
    both([(.36, .33), (.70, .33), (.70, .50), (.36, .54)], "front", "black", far=.2, smooth=False)
    across([(0, .24), (.05, .24), (.05, .36), (0, .36)], "back", "red", far=.2, smooth=False)
    # A stripe down the nose and the airbox, so the planes have something to break.
    across([(2.50, 0), (2.50, .045), (1.75, .10), (.92, .14), (.92, 0)], "top", "grey", smooth=False, grid=.2)
    across([(-.44, 0), (-.44, .06), (-1.70, .05), (-1.70, 0)], "top", "grey", smooth=False, grid=.2)
    kit.label("exhaust")
    kit.tube([(-2.2, 0, .32), (-2.42, 0, .32)], .07, "chrome", 8)
    kit.tube([(-2.41, 0, .32), (-2.43, 0, .32)], .05, "black", 8)
    kit.wheels((1.705,), 1.66, .35, .34, 14, 5, "grey", .045)
    kit.wheels((-1.395,), 1.64, .36, .40, 14, 5, "grey", .045)
