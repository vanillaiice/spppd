-- Small top-down landmarks, drawn in metres in the local frame of a shore.
-- x runs along the road, y away from it. These are all baked at load time.
-- p.prop puts a picture of the thing there (src/render/props.lua), and says false
-- when there isn't one: then it's drawn here from plain shapes.
local art = {}
local pi = math.pi
local white, ink, shade = 0xfff6db, 0x263549, 0x38475b
local sunshades = { 0xff5949, 0xfda629, 0x248ecc, 0xee557a }
local cargo = { 0xeb5836, 0x35a9af, 0xfeb535, 0x4467a8, 0xd65440 }

local UPRIGHT = { upright = true }
local PARASOLS = { [0xff5949] = "parasol_red", [0xe44433] = "parasol_red", [0xf54941] = "parasol_red", [0xfda629] = "parasol_orange",
  [0x248ecc] = "parasol_blue", [0x238bd7] = "parasol_blue", [0xee557a] = "parasol_pink" }

local function rgb(hex)
  return { math.floor(hex / 65536) / 255, math.floor(hex / 256) % 256 / 255, hex % 256 / 255 }
end

local function parasol(p, x, y, r, color)
  if p.prop(PARASOLS[color], x, y, { upright = true, size = r / 1.75 }) then return end
  p.disc(x + 0.4, y + 0.45, r + 0.12, 0xb79470)
  for i = 0, 9 do
    local a, b = pi * i / 5, pi * (i + 1) / 5
    p.tri(x, y, x + r * math.cos(a), y + r * math.sin(a),
      x + r * math.cos(b), y + r * math.sin(b), i % 2 == 0 and color or white)
  end
  p.disc(x, y, 0.24, ink)
end

local function tree(p, x, y, r)
  if p.prop("tree" .. math.floor(x + y) % 3 + 1, x, y, { upright = true, size = r / 4 }) then return end
  p.disc(x + 0.5, y + 0.6, r, 0x376347)
  p.disc(x, y, r, 0x174e43)
  p.disc(x, y, r * 0.89, 0x247850)
  p.disc(x - r * 0.2, y - r * 0.2, r * 0.64, 0x52a950)
  p.disc(x - r * 0.3, y - r * 0.3, r * 0.35, 0x85c955)
end

local function roof(p, x, y, w, h, dark, light)
  p.rect(x + 0.6, y + 0.8, w, h, shade)
  p.rect(x - 0.2, y - 0.2, w + 0.4, h + 0.4, ink)
  p.rect(x, y, w, h, dark)
  p.rect(x, y, w, h / 2, light)
  p.tri(x, y, x + h / 2, y + h / 2, x, y + h, dark)
  p.tri(x + w, y, x + w - h / 2, y + h / 2, x + w, y + h, light)
  p.rect(x + h / 2, y + h / 2 - 0.1, w - h, 0.22, white)
end

-- Lakefront campsites, timing tents and wooden lodges.
function art.park(p, n, zone)
  p.rect(0, 0, 40, 2.5, 0xc3ae74)
  if zone == "regatta" or n % 4 == 0 then
    for k = 0, 3 do
      local x = 4 + k * 8
      if not p.prop(k % 2 == 0 and "tent_red" or "tent_blue", x + 3, 6.6) then
        roof(p, x, 4, 6, 6, k % 2 == 0 and 0xda462f or 0x277895, white)
        p.rect(x + 1, 3, 4, 0.65, ink)
      end
    end
  elseif n % 3 == 0 then
    if not p.prop("lodge", 19.5, 8.5) then
      roof(p, 11, 4, 17, 9, 0x813e32, 0xc86b42)
      p.rect(23, 5, 2, 2, ink)
      p.rect(23.25, 5.25, 1.5, 1.5, 0xe0ad78)
    end
    tree(p, 6, 7, 4)
    tree(p, 34, 9, 4.5)
  else
    for i = 1, 5 do
      tree(p, i * 6.4, 6 + (i * 7 + n) % 6, 3 + (n + i) % 3)
    end
    for i = 1, 3 do
      local x = 8 * i + 1
      if not p.prop("table", x + 1.5, 3.9) then
        p.rect(x, 3, 3, 1.7, 0x87502d)
        p.rect(x, 3.25, 3, 0.9, 0xe1a751)
      end
    end
  end
end

function art.lake(p, n, zone)
  if zone == "regatta" then
    for row = 1, 3 do
      local y = 2 + row * 5
      for x = 2, 39, 5 do
        local color = x % 2 == 0 and 0xff5938 or white
        if not p.prop("buoy", x, y, { upright = true, color = rgb(color) }) then
          p.disc(x + 0.14, y + 0.18, 0.47, 0x145673)
          p.disc(x, y, 0.42, color)
        end
      end
    end
  else
    for i = 1, 3 do
      local x = 4 + (i * 13 + n * 7) % 32
      local y = 6 + (i + n * 3) % 5
      for j = 1, p.prop("lilies", x, y, UPRIGHT) and 0 or 5 do
        local a, b = x + math.cos(j * 4) * 1.5, y + math.sin(j * 4)
        p.disc(a, b, 0.82, 0x127266)
        p.disc(a, b - 0.12, 0.65, 0x80bc43)
        if j == 2 then p.disc(a, b, 0.37, 0xffbada) end
      end
    end
    if zone == "islands" and n % 3 == 1 then
      p.disc(18, 19, 9, 0x4ccab3)
      p.disc(18, 19, 7.6, 0xe6cd88)
      p.disc(18, 19, 6.8, 0x73a946)
      tree(p, 15, 18, 3.7)
      tree(p, 21, 16, 3.3)
      tree(p, 19, 21, 4.1)
    end
  end
end

local function container(p, x, y, color)
  if p.prop("container", x + 6, y + 1.2, { color = rgb(color) }) then return end
  p.rect(x + 0.3, y + 0.35, 12.3, 2.7, shade)
  p.rect(x - 0.12, y - 0.12, 12.24, 2.64, ink)
  p.rect(x, y, 12, 2.4, color)
  for k = 1, 14 do p.rect(x + k * 0.78, y + 0.2, 0.12, 2, shade) end
  p.rect(x + 0.2, y, 11.6, 0.16, white)
  p.rect(x + 0.3, y + 0.45, 0.32, 1.5, white)
end

function art.yard(p, n, zone)
  -- A double rail and a yellow loading box link the sheds and stacks.
  for _, y in ipairs({ 0.4, 2.4 }) do
    p.rect(0, y, 40, 0.34, ink)
    p.rect(0, y, 40, 0.12, 0xe6e6cd)
  end
  p.rect(2, 3.7, 36, 0.25, 0xffcb30)
  if zone == "sheds" or n % 4 == 2 then
    if p.prop("shed", 20, 11) then return end
    roof(p, 5, 5, 30, 12, 0x455673, 0x7894ab)
    for x = 8, 32, 4 do
      p.rect(x, 6, 1.7, 3.6, 0xb7e5ed)
      p.rect(x, 12, 1.7, 3.6, 0x2d455c)
    end
  else
    for col = 0, 1 do
      for row = 0, 2 do
        container(p, 5 + col * 17, 5 + row * 3.5, cargo[(n + 2 * col + row) % #cargo + 1])
      end
    end
  end
end

function art.crane(p)
  -- Twin trusses, a rotating foot and a suspended spreader over the basin.
  local yellow = 0xffb324
  -- The modelled one stands astride a pier of its own.
  if p.has("crane") then
    p.rect(11.7, 0, 14.6, 9.3, 0x1b3b52)
    p.rect(12, 0, 14, 8.7, 0x8f9bab)
    p.rect(12, 8.1, 14, 0.6, 0xffc434)
    p.prop("crane", 19, 12)
    return
  end
  p.rect(15, 2, 10, 7, 0x14344e)
  p.rect(14, 0, 10, 7, ink)
  p.rect(14.5, 0.5, 9, 6, 0xdd5b25)
  p.disc(19, 3.6, 3.1, shade)
  p.rect(18, 4, 6, 20, 0x14344e)
  p.rect(16, 2, 6, 20, ink)
  p.rect(16.4, 2, 5.2, 20, yellow)
  for y = 5, 18, 3 do
    p.tri(17, y, 21, y, 19, y + 2.5, shade)
    p.tri(17, y + 0.8, 18.5, y + 2.8, 17, y + 2.8, shade)
    p.tri(21, y + 0.8, 19.5, y + 2.8, 21, y + 2.8, shade)
  end
  p.rect(21.5, 6, 3, 3, white)
  p.rect(22, 6.4, 2, 2.2, 0x23546e)
  p.rect(13, 19, 12, 2, ink)
  p.rect(13.25, 19.25, 11.5, 1.5, 0xf56629)
  for x = 14, 24, 2 do p.rect(x, 19.25, 0.55, 1.5, white) end
end

function art.terrace(p, n, zone)
  if zone == "pool" or n % 5 == 2 then
    p.rect(2, 0, 36, 16, white)
    p.rect(5, 2, 30, 11, 0x258ebd)
    p.rect(5.5, 2.5, 29, 10, 0x62e3e1)
    for i = 1, 3 do p.rect(6, 2.5 + 2.5 * i, 28, 0.2, 0x269ec6) end
    for x = 8, 32, 6 do parasol(p, x, 14, 1.8, 0x238bd7) end
  else
    if not p.prop("villa", 18.5, 9.6) then
      roof(p, 5, 4, 27, 11, 0xbd5034, 0xee8954)
      for i = 0, 16 do
        p.rect(5 + i * 1.55, 4, 1.55, 2.2, i % 2 == 0 and 0xef5941 or white)
      end
    end
    for i = 1, 3 do parasol(p, 3 + i * 8, 2, 1.7, 0xe44433) end
    tree(p, 35, 6, 3.2)
  end
end

function art.beach(p, n)
  for k = 0, 4 do
    local x, y = 4 + k * 7.5, 2 + (k + n) % 2
    local color = sunshades[(k + n) % #sunshades + 1]
    if p.prop("lounger", x - 1, y + 2.6, { color = rgb(white) }) then
      p.prop("lounger", x + 1, y + 2.6, { color = rgb(color) })
    else
      p.rect(x - 1.6, y + 1.2, 1.3, 2.8, white)
      p.rect(x + 0.3, y + 1.2, 1.3, 2.8, color)
    end
    parasol(p, x, y, 1.75, color)
  end
end

function art.rocks(p, n)
  for i = 1, 7 do
    local x, y = i * 5, 5 + (i * 17 + n) % 4
    local r = 1 + (i + n) % 3
    p.disc(x, y, r + 0.45, 0xc4fff4)
    if not p.prop("searock", x, y, { upright = true, size = r / 2.3 }) then
      p.disc(x, y, r, 0x715954)
      p.disc(x - 0.25, y - 0.45, r * 0.8, 0xb98262)
      p.disc(x - 0.55, y - 0.65, r * 0.5, 0xf5c088)
    end
  end
end

-- Put the same treatment across the end of a basin as along the road.
function art.endBank(p, kind)
  if kind == "quay" then
    p.rect(0, 0, 40, 2, ink)
    for x = 0, 38, 2 do p.rect(x, 0, 1, 1, 0xffc434) end
    for x = 4, 36, 8 do
      if not p.prop("bollard", x, 2, UPRIGHT) then p.disc(x, 2, 0.9, ink) end
    end
  else
    for x = 2, 38, 4 do
      local r = 2.5 + x % 3
      if kind == "lake" then
        p.disc(x, 1, r + 0.5, 0xddc478)
        p.disc(x, 0, r, 0x77ae48)
        if x % 8 == 2 then tree(p, x, 0, r * 0.8) end
      else
        p.disc(x, 1, r + 0.6, 0xaffff2)
        -- Its loose stones reach 3 m out, and these can stand right at a fence.
        if not p.prop("searock", x, 0, { upright = true, size = r / 3 }) then
          p.disc(x, 0, r, 0xb78366)
          p.disc(x, 0, r * 0.77, 0xffde96)
        end
      end
    end
  end
end

-- A single fixture per patch on tight bends. Each has its own frame so
-- neither tanks nor tree crowns get stretched around a hairpin.
function art.bend(p, kind, n)
  if kind == "quay" then
    if n % 3 == 0 then
      container(p, -6, -2, cargo[n % #cargo + 1])
      container(p, -6, 1, cargo[(n + 2) % #cargo + 1])
    elseif not p.prop("tank", 0, 0, UPRIGHT) then
      p.disc(0.4, 0.6, 4.1, shade)
      p.disc(0, 0, 4, ink)
      p.disc(0, 0, 3.7, 0xe6e9d6)
      p.disc(0, 0, 3.1, 0x94a6ac)
      p.disc(0, 0, 0.85, 0xef7224)
      p.rect(0, -0.25, 3.8, 0.5, white)
    end
  elseif kind == "coast" and n % 2 == 0 then
    p.rect(-5, -4, 10, 8, white)
    if not p.prop("fountain", 0, 0, { upright = true, size = 0.9 }) then
      p.disc(0, 0, 3.6, 0x1d80ae)
      p.disc(0, 0, 3.2, 0x69deeb)
      p.disc(0, 0, 1.2, white)
    end
    parasol(p, -4, 2.4, 1.6, 0xf54941)
    parasol(p, 4, -2.4, 1.6, 0xf54941)
  elseif kind == "lake" and n % 4 == 0 then
    if not p.prop("hut", 0, 0) then roof(p, -5, -3, 10, 6, 0x823f29, 0xe67f46) end
  else
    tree(p, -2, -1, 3.2)
    tree(p, 2, 1, 3.7)
  end
end

return art
