-- Things placed about a map: a line of cones, a tyre stack, a pair of shipping
-- containers, a tree. Data only: src/world builds their bodies, the same way as
-- the freestyle lot's (src/sim/lot.lua), and the renderer draws them.
--
-- A prop is { kind, x, y, rot }: x and y in metres, rot in quarter turns.
local props = {}

local pi, cos, sin, abs = math.pi, math.cos, math.sin, math.abs

props.KINDS = { "cones", "tyres", "containers", "tree" }
props.MAX = 200
props.CONTAINER_W, props.CONTAINER_H = 12.2, 2.5   -- metres
props.TRUNK = 0.8                                    -- metres, a tree's trunk

local KNOWN = {}
for _, k in ipairs(props.KINDS) do KNOWN[k] = true end
props.KNOWN = KNOWN

-- In world px (scale px a metre), shaped as world.addLot takes them: cones in a
-- line of five, a tyre stack as a pillar, containers two high as a block. Trees
-- are kept apart: what to hit is their trunk, and they're drawn with the rest.
function props.layout(list, scale)
  local out = { wall = {}, blocks = {}, pillars = {}, cones = {}, trees = {} }
  local cw, ch = props.CONTAINER_W * scale, props.CONTAINER_H * scale
  for _, p in ipairs(list or {}) do
    local x, y = p.x * scale, p.y * scale
    local a = (p.rot or 0) * pi / 2
    if p.kind == "cones" then
      for k = -2, 2 do
        out.cones[#out.cones + 1] = { x = x + cos(a) * k * 2 * scale, y = y + sin(a) * k * 2 * scale }
      end
    elseif p.kind == "tyres" then
      out.pillars[#out.pillars + 1] = { x = x, y = y, r = 2 * scale }
    elseif p.kind == "containers" then
      local block
      if (p.rot or 0) % 2 == 1 then
        -- Turned on end: a row of two across instead of a column of two.
        block = { x = x - ch, y = y - cw / 2, w = ch * 2, h = cw, cols = 2, rows = 1, cw = ch, ch = cw }
      else
        block = { x = x - cw / 2, y = y - ch, w = cw, h = ch * 2, cols = 1, rows = 2 }
      end
      out.blocks[#out.blocks + 1] = block
    elseif p.kind == "tree" then
      out.trees[#out.trees + 1] = { x = x, y = y }
    end
  end
  return out
end

-- One prop line's text after "prop ": kind x y rot. Returns the prop, or nil and why.
function props.decode(rest)
  local kind, x, y, rot = rest:match("^(%a+) (%-?[%d.]+) (%-?[%d.]+) (%d)$")
  x, y = tonumber(x), tonumber(y)
  if not kind or not KNOWN[kind] or not x or not y or tonumber(rot) > 3 then return nil, "bad prop" end
  if abs(x) > 1e5 or abs(y) > 1e5 then return nil, "bad prop" end
  return { kind = kind, x = x, y = y, rot = tonumber(rot) }
end

-- The prop nearest x, y within reach metres, by index.
function props.near(list, x, y, reach)
  local best, bestD = nil, reach * reach
  for i, p in ipairs(list) do
    local d = (p.x - x) ^ 2 + (p.y - y) ^ 2
    if d < bestD then best, bestD = i, d end
  end
  return best
end

return props
