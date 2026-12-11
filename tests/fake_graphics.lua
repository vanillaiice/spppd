-- A stand-in for love.graphics under `--test`, which has none: draws nothing, but
-- keeps translations so widgets that scroll or sit in a safe area hit-test as
-- they would on screen. Fonts measure every letter as wide as half the size.
local fake = {}

function fake.new(sw, sh)
  local nothing = function() end
  local stack, ox, oy = {}, 0, 0
  local font = function(size)
    return {
      getWidth = function(_, text) return #tostring(text) * size * 0.5 end,
      getHeight = function() return size end,
      getBaseline = function() return size * 0.8 end,
      getLineHeight = function() return 1 end,
      getWrap = function(_, text, w)
        local per = math.max(1, math.floor(w / (size * 0.5)))
        local lines = {}
        for i = 1, math.max(1, math.ceil(#text / per)) do lines[i] = text:sub((i - 1) * per + 1, i * per) end
        return w, lines
      end,
      setFilter = nothing, setLineHeight = nothing,
    }
  end
  return {
    push = function() stack[#stack + 1] = { ox, oy } end,
    pop = function()
      local top = table.remove(stack)
      ox, oy = top[1], top[2]
    end,
    origin = function() ox, oy = 0, 0 end,
    translate = function(x, y) ox, oy = ox + x, oy + y end,
    -- Only a pressed button's squeeze scales, after its press is worked out.
    scale = nothing,
    transformPoint = function(x, y) return x + ox, y + oy end,
    inverseTransformPoint = function(x, y) return x - ox, y - oy end,
    getDimensions = function() return sw or 800, sh or 400 end,
    getWidth = function() return sw or 800 end,
    getHeight = function() return sh or 400 end,
    setColor = nothing, rectangle = nothing, polygon = nothing, line = nothing, circle = nothing,
    arc = nothing, points = nothing, setLineWidth = nothing, setLineJoin = nothing,
    setFont = nothing, print = nothing, printf = nothing, draw = nothing,
    getScissor = nothing, setScissor = nothing, intersectScissor = nothing,
    newFont = function(_, size) return font(size) end,
  }
end

-- Swaps the stand-in in for the length of fn when there's no real one, with a
-- fresh font cache so no fake font outlives it.
function fake.around(fn, sw, sh)
  local ui = require("src.ui")
  if love.graphics then return fn() end
  local fonts = ui.fonts
  love.graphics, ui.fonts = fake.new(sw, sh), {}
  local ok, err = pcall(fn)
  love.graphics, ui.fonts = nil, fonts
  if not ok then error(err, 0) end
end

return fake
