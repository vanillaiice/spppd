"""A big broad muscle coupe: a blunt full-width nose, a very long bonnet, twin stripes and a short deck."""
import math

import kit
from kit import across, both, box, crisp, line, prism, shell

SIZE, LOOK = (5.00, 1.95), "cut"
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
    # Front splitter and black sills.
    prism([(2.28, 0), (2.28, .82), (2.44, .78), (2.52, .55), (2.52, 0)], "z", .15, .22, "black", both=True)
    box(-1.05, .93, .84, .945, .15, .25, "black", edge=.02, both=True)
    # The scoop in the bonnet.
    prism([(1.42, .90), (1.46, .995), (1.88, 1.01), (1.95, .90)], "y", -.14, .14, "black", edge=.025)
    # A lip on the end of the boot.
    prism([(-2.16, .99), (-2.26, 1.09), (-2.39, 1.085), (-2.36, .97)], "y", -.80, .80, edge=.012)
    for s in (1, -1):
        prism([(.46, .97), (.44, 1.08), (.52, 1.10), (.62, 1.05), (.62, .97)], "y", s * .80, s * 1.005, edge=.02)
    kit.surface()
    # Glass.
    across([(.665, 0), (.635, .49), (.47, .625), (.07, .505), (.09, 0)], "top", "glass")
    both([(.36, 1.045), (-.10, 1.285), (-.82, 1.29), (-1.14, 1.05)], "left", "glass")
    across([(-1.24, 0), (-1.23, .47), (-1.66, .56), (-1.70, 0)], "top", "glass")
    both([(-.48, 1.02), (-.48, 1.31), (-.55, 1.31), (-.55, 1.02)], "left", "black", lift=.012)
    # Twin stripes: bonnet, roof, boot and the lip.
    for x0, x1, on in ((.70, 2.47, body), (-1.17, .03, cabin), (-2.14, -1.79, body)):
        kit.surface(on)
        both([(x0, .05), (x1, .05), (x1, .21), (x0, .21)], "top", "grey", lift=.008)
    kit.surface()
    both([(-2.37, .05), (-2.18, .05), (-2.18, .21), (-2.37, .21)], "top", "grey", lift=.008)
    kit.surface(body)
    # Vents by the windscreen and the bonnet's shut lines.
    both([(.88, .34), (1.14, .37), (1.14, .49), (.88, .50)], "top", "black", lift=.012)
    line([(2.34, .70), (1.50, .68), (.72, .74)], "top", w=.022)
    # Face: one thin dark grille from side to side, two round lamps at each end.
    across([(0, .53), (.86, .53), (.87, .73), (0, .73)], "front", "black", far=.6)
    for y in (.59, .775):
        for r, mat, lift in ((.088, "trim", .014), (.066, "lens", .022)):
            both([(y + r * math.cos(a), .63 + r * math.sin(a)) for a in [math.pi * 2 * i / 20 for i in range(20)]], "front", mat, lift=lift, grid=.03, far=.6)
    # Slim lights along the edge of the nose, for the view from above.
    both([(2.475, .56), (2.475, .82), (2.435, .82), (2.435, .56)], "top", "lens", lift=.012, grid=.03, far=.3)
    across([(0, .29), (.60, .29), (.66, .44), (0, .44)], "front", "black", far=.6)
    # Tail: a dark band the full width, a ring of red each side, wrapping up over the edge.
    across([(0, .22), (.88, .22), (.89, .55), (0, .55)], "quarter", "black", far=.7, lift=.008, grid=.03)
    both([(.34, .27), (.86, .27), (.87, .52), (.34, .52)], "quarter", "red", far=.7, lift=.018, grid=.03)
    both([(.43, .34), (.77, .34), (.77, .43), (.43, .43)], "quarter", "black", far=.7, lift=.026, grid=.03)
    both([(-2.405, .36), (-2.405, .86), (-2.47, .86), (-2.47, .36)], "top", "red", lift=.03, far=.3)
    across([(0, .33), (.66, .33), (.64, .45), (0, .45)], "back", "black", far=.5)
    # One long door and the boot lid.
    line([(.56, .94), (.60, .66), (.56, .27), (-.72, .27), (-.90, .98)], "left")
    both([(-.70, .80), (-.56, .80), (-.56, .845), (-.70, .845)], "left", "black")
    line([(-1.86, .66), (-2.14, .70)], "top", w=.022)
    for y in (-.585, .585):
        kit.tube([(-2.30, y, .30), (-2.54, y, .30)], .07, "chrome", 12)
        kit.tube([(-2.53, y, .30), (-2.546, y, .30)], .052, "black", 12)
    kit.wheels(AXLES, 1.65, .36, .28, 28, 5)
