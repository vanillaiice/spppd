-- The buildings and things beside the road, as pictures (assets/props). A track packs
-- the ones it needs into one texture, and lays them out in meshes with their shadows
-- underneath, so a whole stretch of waterfront is one draw. A piece with no picture
-- isn't in the atlas, and its caller draws it from plain shapes instead.
local assets = require("src.assets")
local textures = require("src.render.textures")
local M = require("src.config").METER

local props = {}

-- How high each stands: how many times the sun's shadow length its shadow falls.
local TALL = {
  stand = 1.6, container = 1.6, cone = 0.8, tyres = 1.4, gantry = 1.8, lights = 0, crane = 3.4, shed = 2.2, tank = 2.2,
  bollard = 0.4, tent_red = 1.3, tent_blue = 1.3, lodge = 1.9, hut = 1.6, table = 0.5, jetty = 0.6, lilies = 0.1, buoy = 0.3,
  villa = 2, fountain = 0.5, searock = 0.7, lounger = 0.4, parasol_red = 1.2, parasol_orange = 1.2, parasol_blue = 1.2,
  parasol_pink = 1.2, roof_ac = 0.5, roof_fans = 0.4, roof_hut = 0.9, roof_tank = 1, roof_glass = 0.4, roof_solar = 0.3,
  roof_vents = 0.4, tree1 = 1.8, tree2 = 1.8, tree3 = 1.8,
}
local TREE = 8.5  -- metres across, as on the rest of the track
local WIDTH, PAD = 2048, 4

-- Packs pictures into rows on one sheet: its size, and each one's corner.
local function pack(list)
  table.sort(list, function(a, b)
    if a.h ~= b.h then return a.h > b.h end
    return a.name < b.name
  end)
  local x, y, row, widest = 0, 0, 0, 0
  for _, p in ipairs(list) do
    if x + p.w + PAD * 2 > WIDTH then x, y, row = 0, y + row, 0 end
    p.x, p.y = x + PAD, y + PAD
    x, row = x + p.w + PAD * 2, math.max(row, p.h + PAD * 2)
    widest = math.max(widest, x)
  end
  -- Sides in powers of two, so it can be drawn small without shimmering.
  local w, h = 64, 64
  while w < widest do w = w * 2 end
  while h < y + row do h = h * 2 end
  return w, h
end

local kept = {}

-- The pieces named that have a picture, in one texture. The last is kept, for the
-- next race on the same track.
function props.atlas(names)
  local key = table.concat(names, " ")
  if kept.key == key then return kept.atlas end
  local list = {}
  for _, name in ipairs(names) do
    local size = assets.PROPS[name] or { TREE, TREE }
    local data
    if assets.PROPS[name] then data = assets.prop(name) else data = assets.texture(name) end
    if data then
      local w, h = data:getDimensions()
      list[#list + 1] = { name = name, data = data, w = w, h = h, wide = size[1] * M, deep = size[2] * M, tall = TALL[name] or 1 }
    end
  end
  local atlas = { pieces = {} }
  if #list > 0 then
    local w, h = pack(list)
    local sheet = love.image.newImageData(w, h)
    for _, p in ipairs(list) do
      sheet:paste(p.data, p.x, p.y, 0, 0, p.w, p.h)
      p.data:release()
      p.data = nil
      p.u0, p.v0, p.u1, p.v1 = p.x / w, p.y / h, (p.x + p.w) / w, (p.y + p.h) / h
      p.quad = love.graphics.newQuad(p.x, p.y, p.w, p.h, w, h)
      atlas.pieces[p.name] = p
    end
    local mipmaps = textures.canMipmap(w, h)
    atlas.image = love.graphics.newImage(sheet, { mipmaps = mipmaps })
    atlas.image:setFilter("linear", "linear")
    if mipmaps then atlas.image:setMipmapFilter("linear") end
    sheet:release()
  end
  kept = { key = key, atlas = atlas }
  return atlas
end

-- Draws one that moves, on its shadow, its middle at x, y. False if it has no picture.
function props.draw(atlas, name, x, y, angle, size, env)
  local p = atlas.pieces[name]
  if not p then return false end
  local kx, ky = p.wide * size / p.w, p.deep * size / p.h
  local reach = env.shadowLength * p.tall
  love.graphics.setColor(0, 0, 0, env.shadowAlpha)
  love.graphics.draw(atlas.image, p.quad, x + env.sun[1] * reach, y + env.sun[2] * reach, angle, kx, ky, p.w / 2, p.h / 2)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(atlas.image, p.quad, x, y, angle, kx, ky, p.w / 2, p.h / 2)
  return true
end

-- Collects pieces that stand still, for one mesh.
function props.list(atlas, env)
  local list = { solid = {}, shade = {} }

  -- Its middle at x, y in world px, and which way its width (ax, ay) and its depth
  -- (bx, by) run, one long for its real size.
  local function add(p, x, y, ax, ay, bx, by, color, tall)
    local r, g, b = 1, 1, 1
    if color then r, g, b = color[1], color[2], color[3] end
    local reach = env.shadowLength * p.tall * (tall or 1)
    local sx, sy = env.sun[1] * reach, env.sun[2] * reach
    local wx, wy, dx, dy = ax * p.wide / 2, ay * p.wide / 2, bx * p.deep / 2, by * p.deep / 2
    for _, c in ipairs({ { -1, -1, p.u0, p.v0 }, { 1, -1, p.u1, p.v0 }, { 1, 1, p.u1, p.v1 }, { -1, 1, p.u0, p.v1 } }) do
      local px, py = x + wx * c[1] + dx * c[2], y + wy * c[1] + dy * c[2]
      list.solid[#list.solid + 1] = { px, py, c[3], c[4], r, g, b, 1 }
      if reach > 0 then list.shade[#list.shade + 1] = { px + sx, py + sy, c[3], c[4], 0, 0, 0, env.shadowAlpha } end
    end
  end

  -- At x, y in world px. False if it has no picture. o is any of angle, size, color,
  -- tall (times its usual height), and flip, to face it the other way.
  function list.add(name, x, y, o)
    local p = atlas.pieces[name]
    if not p then return false end
    o = o or {}
    local size, angle = o.size or 1, o.angle or 0
    local c, s = math.cos(angle) * size, math.sin(angle) * size
    local f = o.flip and -1 or 1
    add(p, x, y, c, s, -s * f, c * f, o.color, o.tall)
    return true
  end

  -- The same in the frame of a shore, where point turns its metres into world px. A
  -- piece stays rigid and square to the bank there, or with `upright` square to the
  -- map, so round things have the sun where everything else does.
  function list.along(point, name, x, y, o)
    local p = atlas.pieces[name]
    if not p then return false end
    o = o or {}
    local size = o.size or 1
    local cx, cy = point(x, y)
    if o.upright then
      add(p, cx, cy, size, 0, 0, size, o.color, o.tall)
      return true
    end
    local x0, y0 = point(x - 1, y)
    local x1, y1 = point(x + 1, y)
    local ax, ay = x1 - x0, y1 - y0
    local len = math.max(1e-6, math.sqrt(ax * ax + ay * ay))
    ax, ay = ax / len * size, ay / len * size
    local ox, oy = point(x, y + 1)
    local sign = (ox - cx) * -ay + (oy - cy) * ax >= 0 and 1 or -1
    add(p, cx, cy, ax, ay, -ay * sign, ax * sign, o.color, o.tall)
    return true
  end

  function list.has(name) return atlas.pieces[name] ~= nil end

  -- Everything collected, shadows first, or nil when there's nothing.
  function list.mesh()
    if #list.solid == 0 then return nil end
    local verts, indices = {}, {}
    for _, from in ipairs({ list.shade, list.solid }) do
      for i, v in ipairs(from) do
        verts[#verts + 1] = v
        if i % 4 == 0 then
          local b = #verts - 4
          for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do indices[#indices + 1] = b + k end
        end
      end
    end
    local mesh = love.graphics.newMesh(verts, "triangles", "static")
    mesh:setVertexMap(indices)
    mesh:setTexture(atlas.image)
    return mesh
  end
  return list
end

-- Blocks of containers side by side, as the playground and the city maps have them.
function props.containers(list, blocks, colors)
  local n = 0
  for _, b in ipairs(blocks) do
    local cw, ch = b.w / b.cols, b.h / b.rows
    for c = 0, b.cols - 1 do
      for r = 0, b.rows - 1 do
        n = n + 1
        if not list.add("container", b.x + (c + 0.5) * cw, b.y + (r + 0.5) * ch,
          { size = cw / (12.2 * M), color = colors[(n * 3) % #colors + 1], tall = 1.8 }) then return false end
      end
    end
  end
  return true
end

return props
