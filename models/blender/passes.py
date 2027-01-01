"""Small flat pictures from straight above, for the Python that inks them: which material and
which way each spot faces ("form"), how boxed in it is ("ao"), and how the sun falls ("sun")."""
import math
import os

import bpy
import numpy as np
from mathutils import Vector


def scene(w, h, across, samples):
    """w by h pixels showing `across` metres."""
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    c = s.cycles
    c.device, c.samples, c.use_denoising, c.use_adaptive_sampling = "CPU", samples, False, False
    c.max_bounces = 0
    c.pixel_filter_type = "BOX"
    s.render.threads_mode, s.render.threads = "FIXED", 4
    s.render.film_transparent = True
    s.render.resolution_x, s.render.resolution_y = w, h
    s.render.image_settings.file_format = "OPEN_EXR"
    s.render.image_settings.color_depth = "32"
    s.render.image_settings.color_mode = "RGBA"
    cam = bpy.data.objects.get("cam")
    if not cam:
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        s.collection.objects.link(cam)
        cam.data.type, cam.location = "ORTHO", (0, 0, 40)
        s.camera = cam
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.ortho_scale = across


def sun(direction, shadows=True):
    """A sun shining from `direction`, with hard shadows or none."""
    light = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    light.data.energy, light.data.angle, light.data.use_shadow = math.pi, 0, shadows
    light.rotation_mode = "QUATERNION"
    light.rotation_quaternion = Vector(direction).to_track_quat("Z", "Y")
    bpy.context.scene.collection.objects.link(light)




def shade(names, kind, reach=.40):
    for i, name in enumerate(names):
        m = bpy.data.materials[name]
        m.use_nodes = True
        n, l = m.node_tree.nodes, m.node_tree.links
        n.clear()
        out = n.new("ShaderNodeOutputMaterial")
        if kind == "sun":
            l.new(n.new("ShaderNodeBsdfDiffuse").outputs[0], out.inputs[0])
            n["Diffuse BSDF"].inputs[0].default_value = (1, 1, 1, 1)
            continue
        em = n.new("ShaderNodeEmission")
        l.new(em.outputs[0], out.inputs[0])
        if kind == "ao":
            ao = n.new("ShaderNodeAmbientOcclusion")
            ao.samples, ao.inputs["Distance"].default_value = 4, reach
            l.new(ao.outputs["AO"], em.inputs[0])
        else:
            geo, sep, com = n.new("ShaderNodeNewGeometry"), n.new("ShaderNodeSeparateXYZ"), n.new("ShaderNodeCombineXYZ")
            l.new(geo.outputs["Normal"], sep.inputs[0])
            com.inputs[0].default_value = (i + 1) / 32
            for k in (0, 1):
                a = n.new("ShaderNodeMath")
                a.operation = "MULTIPLY_ADD"
                a.inputs[1].default_value = a.inputs[2].default_value = .5
                l.new(sep.outputs[k], a.inputs[0])
                l.new(a.outputs[0], com.inputs[k + 1])
            l.new(com.outputs[0], em.inputs[0])


def grab(path):
    """Renders to path.npy, top row first."""
    exr = path + ".exr"
    bpy.context.scene.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(exr, check_existing=False)
    im.colorspace_settings.name = "Non-Color"
    a = np.empty(len(im.pixels), np.float32)
    im.pixels.foreach_get(a)
    np.save(path + ".npy", a.reshape(im.size[1], im.size[0], 4)[::-1])
    bpy.data.images.remove(im)
    os.remove(exr)


def lamps(parts, mats, length, width, step):
    """The lamps an upright nose or tail hides from above. For each end and each strip of the car's width: which
    lamp shows there from the front or back, and how far along the car it is. paint.py folds them over the edge."""
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    verts, faces, mat = [], [], []
    for o in parts:
        if o.hide_render:
            continue
        first = len(verts)
        verts += [o.matrix_world @ v.co for v in o.data.vertices]
        for f in o.data.polygons:
            faces.append([first + i for i in f.vertices])
            mat.append(o.data.materials[f.material_index].name.split(".")[0])
    tree = BVHTree.FromPolygons(verts, faces)
    rows = int(width / step)
    out = np.full((2, rows, 2), np.nan)
    for e, end in enumerate((1, -1)):
        for r in range(rows):
            y = width / 2 - (r + .5) * step
            for z in np.arange(1.35, .25, -.012):
                at, _, f, _ = tree.ray_cast(Vector((end * 9, y, z)), Vector((-end, 0, 0)))
                if f is None or mat[f] not in ("lens", "red", "amber") or abs(at.x) < length / 2 - .5:
                    continue
                top = tree.ray_cast(Vector((at.x - end * .05, y, 9)), Vector((0, 0, -1)))[0]
                if top and top.z - z < .24:  # not under a spoiler
                    out[e, r] = mats.index(mat[f]), at.x
                break
    return out
