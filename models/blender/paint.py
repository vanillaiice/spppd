"""Turns Blender's two pictures of a car into the game's: paint.png (white, to be tinted),
detail.png (everything with a colour of its own) and normal.png (which way each spot faces,
so the game's light can fall on it), and a sheet of the pieces it breaks into. Plain Python: python3 paint.py <work> <car>
"""
import json
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets")
MATS = ["paint", "glass", "black", "trim", "lens", "red", "amber", "seam", "chrome", "helmet", "tyre", "rim", "grey",
        "navy", "sky", "crimson", "tan", "alloy", "gold"]
COLORS = {"glass": (.085, .125, .18), "black": (.045, .045, .055), "trim": (.13, .13, .155), "lens": (.90, .95, 1),
          "red": (.93, .10, .08), "amber": (.95, .56, .10), "chrome": (.72, .75, .80), "helmet": (.96, .84, .16),
          "grey": (.93, .93, .95), "rim": (.8, .8, .84), "tyre": (.1, .1, .11),
          "navy": (.06, .13, .36), "sky": (.26, .60, .86), "crimson": (.82, .10, .10), "tan": (.62, .43, .27), "alloy": (.42, .45, .50),
          "gold": (.74, .54, .20)}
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


def fold(mat, solid, lamps, ppm):
    """Lamps on an upright nose or tail, folded over the edge so they show from above."""
    h, w = mat.shape
    rows = lamps.shape[1]
    first = (h - rows) // 2
    drawn = np.full(mat.shape, -1)
    deep, wide, need = int(.085 * ppm), int(.03 * ppm), int(.05 * ppm)
    for e, end in enumerate((1, -1)):
        kind = np.nan_to_num(lamps[e, :, 0], nan=-1).astype(int)
        cuts = [0, *(np.flatnonzero(np.diff(kind)) + 1), rows]
        for a, b in zip(cuts, cuts[1:]):
            if kind[a] < 0 or b - a < wide:
                continue
            strips = []
            for r in range(a, b):
                x = int(w / 2 + lamps[e, r, 1] * ppm)
                near = mat[first + r, max(x - int(.30 * ppm), 0):x + int(.30 * ppm)]
                strips.append((first + r, x, (near == kind[a]).sum()))
            if np.median([s[2] for s in strips]) >= need:
                continue  # it shows as it is
            for row, x, _ in strips:
                edge = np.flatnonzero(solid[row])
                x = min(x, edge[-1] - 3) if end > 0 else max(x, edge[0] + 3)
                drawn[row, slice(x - deep, x) if end > 0 else slice(x, x + deep)] = kind[a]
    on = drawn >= 0
    frame = nd.binary_dilation(on, iterations=int(.014 * ppm)) & solid & ~on
    frame &= ~np.isin(mat, [MATS.index(k) for k in ("lens", "red", "amber")])
    return np.where(on & solid, drawn, np.where(frame, MATS.index("trim"), mat))


def layers(form, ao, look, lamps=None, outline=True):
    """The three pictures, each as colours and how solid they are."""
    ao = ao[..., 0].repeat(2, 0).repeat(2, 1)
    ao = nd.gaussian_filter(ao, OVER * 1.2)
    solid = form[..., 3] > .5
    mat = np.where(solid, np.rint(form[..., 0] * 32).astype(int) - 1, -1)
    if lamps is not None:
        mat = fold(mat, solid, lamps, PPM * OVER)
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
    if wide and outline:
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
    normal, alpha = down(np.dstack([n * .5 + .5, np.full(tone.shape, look["hard"])]), solid.astype(float))
    normal[alpha == 0] = (.5, .5, look["hard"])
    return {"paint": down(np.repeat(tone[..., None], 3, -1), under.astype(float)), "detail": down(detail, a), "normal": (normal, alpha)}


def main(work, name):
    load = lambda what: np.load(f"{work}/{name}-{what}.npy")
    look = LOOKS[open(f"{work}/{name}-look").read()]
    for kind, (rgb, alpha) in layers(load("form"), load("ao"), look, load("lamps")).items():
        save(f"{ROOT}/cars/{name}/{kind}.png", rgb, alpha)
    if os.path.exists(f"{work}/{name}-pieces.json"):
        broken(work, name, look)


def broken(work, name, look):
    """What a crash needs (pieces.py): the car with its pieces off and, under it, every piece twice, on the car
    and lying flat. All on one sheet: broken_paint.png and so on, with pieces.json to say where each is."""
    found = json.load(open(f"{work}/{name}-pieces.json"))
    load = lambda what: np.load(f"{work}/{name}-{what}.npy")
    base = layers(load("base-form"), load("base-ao"), look, load("base-lamps"))
    h, w = base["paint"][1].shape
    cells = []
    for i, p in enumerate(found["pieces"]):
        for view in ("on", "off"):
            made = layers(load(f"{i}-{view}-form"), load(f"{i}-{view}-ao"), look, outline=view == "off")
            cells.append((p, view, made, made["paint"][1].shape))
    # In rows, the tallest first.
    x, y, row = 0, h, 0
    for p, view, _, (ph, pw) in sorted(cells, key=lambda c: -c[3][0]):
        if x + pw > w:
            x, y, row = 0, y + row, 0
        p[view] = [x, y, pw, ph]
        x, row = x + pw, max(row, ph)
    for kind in base:
        rgb = np.zeros((y + row, w, 3)) + ((.5, .5, look["hard"]) if kind == "normal" else 0)
        alpha = np.zeros((y + row, w))
        rgb[:h], alpha[:h] = base[kind]
        for p, view, made, _ in cells:
            px, py, pw, ph = p[view]
            if kind == "normal" and view == "off":  # in the air the light doesn't play on it
                continue
            rgb[py:py + ph, px:px + pw], alpha[py:py + ph, px:px + pw] = made[kind]
        save(f"{ROOT}/cars/{name}/broken_{kind}.png", rgb, alpha)
    with open(f"{ROOT}/cars/{name}/pieces.json", "w") as f:
        f.write('{"pieces": [\n' + ",\n".join(" " + json.dumps(p) for p in found["pieces"]) + "\n]}\n")


if __name__ == "__main__":
    main(*sys.argv[1:3])
