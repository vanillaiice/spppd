"""Turns world.py's flat pictures of a tree or a rock into plants/<name>.png: a few hard
tones and a thin dark line round it, like the cars. python3 world_ink.py <work> <name>"""
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets")
MATS = ["leaf", "leaf2", "leaf3", "leaf4", "leaf5", "leaf6", "flower", "wood", "stone", "stone2"]
OVER = 4
# The colour of its leaves (or stone), and of its flowers. The line round it is the colour, dark.
COLORS = {
    "tree1": ((.10, .58, .30),), "tree2": ((.08, .50, .36),), "tree3": ((.26, .62, .20),), "pine": ((.32, .56, .24),),
    "cypress": ((.06, .38, .27),), "conifer": ((.08, .40, .24),), "palm": ((.13, .74, .36),), "shrub": ((.50, .68, .20),),
    "oleander": ((.18, .50, .30), (.98, .45, .62)), "heather": ((.52, .34, .56), (.80, .50, .82)),
    "gorse": ((.30, .50, .18), (1, .84, .16)), "rock": ((.62, .62, .65),),
}
LIFT = {"leaf": .92, "leaf2": 1.0, "leaf3": 1.08, "stone": 1.0, "stone2": .93}  # higher up is lighter
# What the game turns at random has its light in its colours: dark skirts, one side of a branch darker.
OWN = {"conifer": dict(leaf=.50, leaf2=.68, leaf3=.86, leaf4=1.06, leaf5=1.26, leaf6=1.46), "palm": dict(leaf=.80, leaf2=1.14)}
WARM, COOL = np.array((1.06, 1.02, .86)), np.array((.80, .90, 1.12))
LINE = 5  # px of the big picture


def main(work, name):
    form, sun = np.load(f"{work}/{name}-form.npy"), np.load(f"{work}/{name}-sun.npy")[..., 0]
    ao = np.load(f"{work}/{name}-ao.npy")[..., 0].repeat(2, 0).repeat(2, 1)
    solid = nd.binary_opening(form[..., 3] > .5, iterations=2)
    mat = np.where(solid, np.rint(form[..., 0] * 32).astype(int) - 1, -1)
    ao = nd.gaussian_filter(ao, 3)
    sun = nd.median_filter(nd.gaussian_filter(sun, 1.5), 7)
    base = np.array(COLORS[name][0])
    lift = OWN.get(name, LIFT)
    rgb = np.zeros(mat.shape + (3,))
    for i, m in enumerate(MATS):
        c = np.array(COLORS[name][-1]) if m == "flower" else np.array((.72, .42, .16)) if m == "wood" else base * lift.get(m, 1)
        rgb[mat == i] = c
    even = name in ("palm", "conifer")
    steps = ((9, 1.0),) if even else ((.30, .72), (.62, 1.0), (9, 1.26))
    tone = np.zeros(mat.shape)
    for under, value in reversed(steps):
        tone[sun < under] = value
    tone = np.where(ao < .42, np.minimum(tone, .60), tone)
    tone = np.where(mat == MATS.index("flower"), np.maximum(tone, .85), tone)
    warm, cool = (WARM, COOL) if name != "rock" else ((WARM + 2) / 3, (COOL + 1) / 2)
    tint = np.where((tone > 1)[..., None], warm, np.where((tone < 1)[..., None], cool, 1.0))
    rgb = rgb * tone[..., None] * tint
    rgb[nd.distance_transform_edt(solid) < LINE] = base * .30 * COOL
    a = solid.astype(float)
    h, w = a.shape
    down = lambda x: x.reshape(h // OVER, OVER, w // OVER, OVER, -1).mean((1, 3))
    alpha = down(a)
    out = down(rgb * a[..., None]) / np.maximum(alpha, 1e-6)
    # Clear pixels carry the line's colour, so no pale fringe shows when it's drawn small.
    out = np.where(alpha > 0, out, base * .30 * COOL)
    os.makedirs(f"{ROOT}/textures", exist_ok=True)
    Image.fromarray((np.clip(np.dstack([out, alpha]), 0, 1) * 255 + .5).astype("uint8"), "RGBA").save(
        f"{ROOT}/textures/{name}.png", optimize=True)


if __name__ == "__main__":
    main(*sys.argv[1:3])
