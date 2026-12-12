-- Liveries: designs painted over a car's colour, in a colour of their own. None
-- ship yet; this is the groundwork a looks screen will fill (ROADMAP, Looks).
--
-- A livery is { name =, draw = function(hl, hw) } drawing in white, in sprite px
-- about the car's centre, nose towards +x, hl and hw its half length and width.
-- It keeps inside the body itself. car_sprites draws it once into a layer that
-- car_view tints with car.livery.color between the paint and the details.
local liveries = { list = {} }

function liveries.register(id, def)
  assert(type(id) == "string" and type(def) == "table" and type(def.draw) == "function", "a livery needs an id and a draw")
  liveries.list[id] = def
end

function liveries.get(id)
  return id and liveries.list[id] or nil
end

return liveries
