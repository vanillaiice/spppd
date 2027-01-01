"""Turns props.py's flat pictures into props/<name>.png: flat colours in three hard tones, and a
dark line round each. python3 props_ink.py <work> <name...>"""
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as nd

from props_list import MATS, SIZES

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets")
OVER = 4
# "tint" is what the game paints: white here.
COLORS = {
    "tint": (.94, .94, .94), "white": (.95, .94, .89), "cream": (.89, .82, .69), "grey": (.72, .75, .80), "steel": (.50, .55, .64),
    "dark": (.24, .27, .36), "black": (.11, .12, .17), "red": (.90, .23, .17), "orange": (.98, .49, .11), "yellow": (1, .74, .13),
    "green": (.22, .66, .36), "blue": (.13, .46, .84), "pink": (.95, .40, .58), "wood": (.85, .59, .33), "wood2": (.74, .47, .26),
    "brick": (.79, .37, .24), "brick2": (.70, .31, .21), "tile": (.94, .51, .30), "tile2": (.86, .43, .25), "glass": (.52, .80, .92),
    "water": (.38, .85, .88), "water2": (.20, .64, .80), "skin": (.96, .74, .57), "slate": (.42, .55, .69), "slate2": (.37, .49, .63),
    "sand": (.90, .67, .45), "rubber": (.20, .20, .25), "leaf": (.48, .73, .27),
}
WARM, COOL = np.array((1.04, 1.02, .92)), np.array((.84, .92, 1.10))
INK = np.array((.13, .14, .21))
EVEN = ("cone", "tyres")  # turned any way by the game: hardly any light painted on


def main(work, name):
    form, sun = np.load(f"{work}/{name}-form.npy"), np.load(f"{work}/{name}-sun.npy")[..., 0]
    ao = np.load(f"{work}/{name}-ao.npy")[..., 0].repeat(2, 0).repeat(2, 1)
    solid = form[..., 3] > .5
    mat = np.where(solid, np.rint(form[..., 0] * 32).astype(int) - 1, -1)
    ppm = SIZES[name][2]
    ao, sun = nd.gaussian_filter(ao, 2), nd.median_filter(sun, 5)
    tone = np.full(mat.shape, 1.0)
    tone[sun < .52] = .84
    tone[sun < .20] = .70
    tone[sun > .90] = 1.08
    if name in EVEN:
        tone = np.where(sun < .52, .88 if name == "tyres" else 1.0, 1.0)
    tone = np.where(ao < .45, np.minimum(tone, .72), tone)
    rgb = np.zeros(mat.shape + (3,))
    for i, m in enumerate(MATS):
        rgb[mat == i] = COLORS[m]
    plain = np.isin(mat, [MATS.index("tint")])
    tint = np.where((tone > 1)[..., None], WARM, np.where((tone < 1)[..., None], COOL, 1.0))
    rgb *= tone[..., None] * np.where(plain[..., None], 1.0, tint)
    line = max(4, round((.03 if name == "gantry" else .055) * ppm * OVER))
    rgb[(nd.distance_transform_edt(np.pad(solid, 1, mode="edge"))[1:-1, 1:-1] < line) & solid] = INK
    h, w = solid.shape
    down = lambda x: x.reshape(h // OVER, OVER, w // OVER, OVER, -1).mean((1, 3))
    alpha = down(solid.astype(float))
    out = np.where(alpha > 0, down(rgb * solid[..., None]) / np.maximum(alpha, 1e-6), INK)
    os.makedirs(f"{ROOT}/props", exist_ok=True)
    Image.fromarray((np.clip(np.dstack([out, alpha]), 0, 1) * 255 + .5).astype("uint8"), "RGBA").save(
        f"{ROOT}/props/{name}.png", optimize=True)


if __name__ == "__main__":
    for piece in sys.argv[2:]:
        main(sys.argv[1], piece)
