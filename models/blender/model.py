"""Writes what kit.py has built as a model the garage can show (src/render/car_model.lua)."""
import math
import struct

import kit


def mark_sharp(o, angle=38):
    me = o.data
    if o.get("lit"):  # skin.py has lit it already
        return
    if not any(p.use_smooth for p in me.polygons):
        return
    faces = {}
    for p in me.polygons:
        for k in p.edge_keys:
            faces.setdefault(k, []).append(p)
    for e in me.edges:
        f = faces.get(e.key, [])
        e.use_edge_sharp = len(f) == 2 and f[0].normal.angle(f[1].normal, 0) > math.radians(angle)


def export(path):
    """The model: 'SPM1', counts, then each corner as mm, a normal and its colour's number,
    then three corners a face."""
    seen, verts, index = {}, [], []
    for o in kit.parts:
        me = o.data
        names = [m.name for m in me.materials]
        me.calc_loop_triangles()
        normals = me.corner_normals
        for t in me.loop_triangles:
            mat = kit.MATS.index(names[min(t.material_index, len(names) - 1)])
            for li in t.loops:
                co, n = me.vertices[me.loops[li].vertex_index].co, normals[li].vector
                key = (*[round(c * 1000) for c in co], *[max(-127, min(127, round(c * 127))) for c in n], mat)
                if key not in seen:
                    seen[key] = len(verts)
                    verts.append(key)
                index.append(seen[key])
    assert len(verts) < 65536, "too many corners"
    with open(path, "wb") as f:
        f.write(b"SPM1" + struct.pack("<HI", len(verts), len(index)))
        for v in verts:
            f.write(struct.pack("<hhhbbbB", *v))
        f.write(struct.pack("<%dH" % len(index), *index))
    return len(verts), len(index) // 3
