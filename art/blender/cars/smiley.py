"""A tiny round roadster with the roof down: egg nose and tail, a low waist, two seats in the open."""
import math

import bpy

import kit
from kit import across, both, half, line, prism, shell

SIZE, LOOK = (3.97, 1.68), "cut"


def cut(body, outline, floor):
    """A tub cut into the body from above, trim inside."""
    tool = prism(kit.round_poly(outline, 2), "z", floor, 1.4, "trim")[0]
    kit.parts.remove(tool)
    kit.modify(body, "BOOLEAN", operation="DIFFERENCE", solver="EXACT", object=tool, material_mode="TRANSFER")
    kit.apply(body)
    bpy.data.objects.remove(tool)


def build():
    #     x      sill  wide  low  mid  shoulder w    deck
    rows = [(1.985, .22, .34, .28, .40, .47, .26, .485), (1.93, .46, .57, .21, .41, .54, .45, .565), (1.77, .62, .73, .17, .43, .62, .59, .645),
            (1.48, .71, .805, .15, .47, .70, .66, .715), (1.12, .74, .84, .15, .50, .75, .69, .755), (.65, .74, .815, .15, .50, .77, .70, .795),
            (.20, .735, .795, .15, .50, .775, .69, .805), (-.40, .735, .795, .15, .50, .78, .69, .81), (-.85, .745, .82, .15, .52, .80, .70, .825),
            (-1.20, .75, .84, .16, .53, .81, .70, .835), (-1.55, .72, .815, .19, .52, .80, .67, .825), (-1.80, .63, .745, .23, .51, .755, .60, .785),
            (-1.93, .48, .60, .29, .50, .69, .47, .72), (-1.985, .24, .36, .36, .49, .61, .28, .64)]
    body = shell([half(r) for r in rows])
    kit.soften(body)
    kit.fit([body], 3.97, 1.68)
    body["half"] = .84
    kit.arches(body, (1.135, -1.135), .335, .28)
    cut(body, [(.36, -.60), (.42, -.30), (.42, .30), (.36, .60), (.10, .65), (-.66, .65), (-.80, .52), (-.80, -.52), (-.66, -.65), (.10, -.65)], .40)

    # Dash, tunnel, two seats with their headrests standing up.
    prism([(.44, .66), (.44, .81), (.30, .80), (.24, .72), (.26, .66)], "y", -.60, .60, "black", edge=.02)
    prism([(.30, .40), (.28, .60), (-.62, .62), (-.66, .40)], "y", -.075, .075, "black", edge=.025)
    for y in (.33, -.33):
        prism([(.04, .40), (.03, .54), (-.42, .53), (-.42, .40)], "y", y - .21, y + .21, "tan", edge=.04)
        prism([(-.34, .44), (-.48, .93), (-.60, .92), (-.54, .44)], "y", y - .22, y + .22, "tan", edge=.05)
        prism([(-.49, .93), (-.50, 1.06), (-.62, 1.07), (-.65, .94)], "y", y - .13, y + .13, "tan", edge=.05)
    # Steering wheel, on the left.
    ring = [(.14 - .07 * math.sin(a), .33 + .185 * math.cos(a), .80 + .165 * math.sin(a)) for a in [math.tau * i / 16 for i in range(17)]]
    kit.tube(ring, .027, "black", 6)
    kit.tube([(.30, .33, .72), (.14, .33, .80)], .025, "black", 6)
    for y in (-.185, .185):
        kit.tube([(.14, .33, .80), (.14, .33 + y, .80)], .018, "black", 6)

    # The windscreen: a raked pane in a thin black frame.
    low, high = [(.56, .60, .79), (.60, 0, .80)], [(.25, .545, 1.13), (.29, 0, 1.14)]
    path = [(low[0][0], -low[0][1], low[0][2]), (high[0][0], -high[0][1], high[0][2]), (high[1]), (high[0]), (low[0])]
    kit.tube(path, .033, "black", 8)
    for p in path:
        kit.ball(*p, .033, "black")
    pane = [path[0], path[1], path[2], path[3], path[4], low[1]]
    kit.add(pane, [(0, 1, 2, 5), (5, 2, 3, 4)], "glass")

    # The hood folded down: a soft roll behind the seats.
    roll = [(-.76, .80), (-.80, .89), (-.90, .925), (-1.03, .895), (-1.09, .82), (-.95, .77)]
    prism(roll, "y", -.66, .66, "black", edge=.05)

    for s in (1, -1):
        prism([(.35, .81), (.34, .90), (.46, .91), (.49, .87), (.48, .81)], "y", s * .77, s * .875, edge=.022)
        kit.tube([(.42, s * .70, .78), (.42, s * .80, .83)], .022, "black", 6)

    kit.surface(body)
    # Pop-up lids, shut.
    lid = [(1.80, .36), (1.79, .60), (1.47, .63), (1.46, .36)]
    line(lid + lid[:1], "top", w=.022)
    line([(1.80, 0), (1.76, .30), (1.62, .34)], "top")
    line([(1.46, .66), (.62, .66)], "top")
    # The smile, amber lamps beside it.
    across([(0, .265), (.15, .275), (.29, .325), (.33, .385), (.24, .395), (.12, .37), (0, .36)], "front", "black", far=.7, soft=1, lift=.012, grid=.025)
    both([(.40, .365), (.55, .385), (.57, .46), (.42, .45)], "front", "amber", far=.6, soft=1, lift=.012, grid=.025)
    # Oval tail lamps wrapping the round corners.
    oval = [(.55 + .19 * math.cos(a), .675 + .12 * math.sin(a)) for a in [math.tau * i / 14 for i in range(14)]]
    rim = [(.55 + (y - .55) * 1.14, .675 + (z - .675) * 1.2) for y, z in oval]
    both(rim, "quarter", "trim", far=.6, lift=.012, grid=.025)
    both(oval, "quarter", "red", far=.6, lift=.020, grid=.025)
    both([(.47 + .05 * math.cos(a), .655 + .045 * math.sin(a)) for a in [math.tau * i / 10 for i in range(10)]], "quarter", "amber", far=.6, lift=.030, grid=.02)
    across([(0, .50), (.20, .50), (.20, .60), (0, .60)], "back", "grey", far=.5)
    across([(0, .30), (.52, .34), (.50, .40), (0, .40)], "back", "black", far=.7)
    # Boot lid, doors and handles.
    line([(-1.16, 0), (-1.17, .52), (-1.27, .57), (-1.66, .52), (-1.72, .40), (-1.73, 0)], "top")
    line([(.55, .76), (.66, .52), (.58, .23), (-.62, .23), (-.70, .45), (-.68, .78)], "left")
    both([(-.40, .62), (-.55, .62), (-.55, .665), (-.40, .665)], "left", "chrome")
    kit.tube([(-1.76, -.46, .28), (-1.975, -.46, .28)], .05, "chrome", 12)
    kit.tube([(-1.965, -.46, .28), (-1.981, -.46, .28)], .036, "black", 12)
    kit.wheels((1.135, -1.135), 1.41, .29, .23, 28, 5)
