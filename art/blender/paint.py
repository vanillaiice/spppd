"""Turns Blender's two pictures of a car into the game's: paint.png (white, to be tinted),
detail.png (everything with a colour of its own) and normal.png (which way each spot faces,
so the game's light can fall on it). Plain Python: python3 paint.py <work> <car>
"""
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MATS = ["paint", "glass", "black", "trim", "lens", "red", "amber", "seam", "chrome", "helmet", "tyre", "rim", "grey",
        "navy", "sky", "crimson", "tan"]
COLORS = {"glass": (.085, .125, .18), "black": (.045, .045, .055), "trim": (.13, .13, .155), "lens": (.90, .95, 1),
          "red": (.93, .10, .08), "amber": (.95, .56, .10), "chrome": (.72, .75, .80), "helmet": (.96, .84, .16),
          "grey": (.93, .93, .95), "rim": (.8, .8, .84), "tyre": (.1, .1, .11),
          "navy": (.06, .13, .36), "sky": (.26, .60, .86), "crimson": (.82, .10, .10), "tan": (.62, .43, .27)}
# What a car's LOOK means. cut: three tones and a thin outline. facets: a tone a plane, no outline.
# edge is the outline in metres and how bright; hard is how sharply the game's light breaks into tones.
LOOKS = {"cut": dict(tones=((.93, .92), (.74, .80)), edge=(.026, .44), hard=1.0),
         "facets": dict(tones=None, edge=(0, 1), hard=0.0)}
PPM, OVER = 88, 4


def down(rgb, a):
    h, w = a.shape
    s = lambda x: x.reshape(h // OVER, OVER, w // OVER, OVER, -1).mean((1, 3))
    a4 = s(a)
    return s(rgb * a[..., None]) / np.maximum(a4, 1e-6), a4[..., 0]


def save(path, rgb, a):
    Image.fromarray((np.clip(np.dstack([rgb, a]), 0, 1) * 255 + .5).astype("uint8"), "RGBA").save(path, optimize=True)


def main(work, name):
    look = LOOKS[open(f"{work}/{name}-look").read()]
    form = np.load(f"{work}/{name}-form.npy")
    ao = np.load(f"{work}/{name}-ao.npy")[..., 0].repeat(2, 0).repeat(2, 1)
    ao = nd.gaussian_filter(ao, OVER * 1.2)
    solid = form[..., 3] > .5
    mat = np.where(solid, np.rint(form[..., 0] * 32).astype(int) - 1, -1)
    n = np.stack([form[..., 1] * 2 - 1, -(form[..., 2] * 2 - 1)], -1) * solid[..., None]
    nz = np.sqrt(np.clip(1 - (n ** 2).sum(-1), 0, 1))
    ppm = PPM * OVER
    is_mat = lambda k: mat == MATS.index(k)

    tone = np.ones(nz.shape)
    if look["tones"]:
        flat = nd.gaussian_filter(nz, .010 * ppm)
        for under, value in look["tones"]:
            tone[flat < under] = value
        tone *= np.where(nd.gaussian_filter(ao, .012 * ppm) < .60, .84, 1)
    else:
        tone = np.clip(.42 + .58 * nz, .5, 1) * (.80 + .20 * np.clip(ao * 1.15, 0, 1))
    inside = nd.distance_transform_edt(solid) / ppm
    wide, bright = look["edge"]
    if wide:
        tone[inside < wide] = bright
    seam = is_mat("seam")
    painted = is_mat("paint") | seam
    # Carry the paint a little way under what's next to it, so no gap shows between them.
    _, near = nd.distance_transform_edt(~painted, return_indices=True)
    under = solid & (nd.distance_transform_edt(~painted) < OVER * 1.6)
    tone = np.where(painted, tone, tone[near[0], near[1]])

    detail = np.zeros(tone.shape + (3,))
    a = np.zeros(tone.shape)
    for k, c in COLORS.items():
        m = is_mat(k)
        detail[m], a[m] = c, 1
    glass = is_mat("glass")
    if look["tones"]:
        rim = glass & (nd.distance_transform_edt(glass) / ppm < .02)
        detail[rim] *= .55
        lens = is_mat("lens")
        detail[lens & (nd.distance_transform_edt(lens) / ppm < .022)] *= (.66, .75, .88)
    else:
        shade = (.70 + .30 * nz)[..., None]
        detail = np.where((a > 0)[..., None], detail * shade, detail)
    a[seam] = .45
    # Light plays on glass half as much as on paint, and lamps make their own.
    n[glass] *= .5
    n[is_mat("lens") | is_mat("red") | is_mat("amber")] = 0
    folder = f"{ROOT}/assets/cars/{name}"
    rgb, alpha = down(np.repeat(tone[..., None], 3, -1), under.astype(float))
    save(f"{folder}/paint.png", rgb, alpha)
    rgb, alpha = down(detail, a)
    save(f"{folder}/detail.png", rgb, alpha)
    rgb, alpha = down(np.dstack([n * .5 + .5, np.full(tone.shape, look["hard"])]), solid.astype(float))
    rgb[alpha == 0] = (.5, .5, look["hard"])
    save(f"{folder}/normal.png", rgb, alpha)


if __name__ == "__main__":
    main(*sys.argv[1:3])
