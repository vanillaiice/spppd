local garage = require("src.entities.garage")
local dynamics = require("src.sim.dynamics")
local M = require("src.config").METER
local g = love.graphics
local bench = {}

-- Load each view against private sprite and plan modules, including its own cache.
local function renderer(dir)
  local modules = {}
  local env = setmetatable({}, { __index = _G })
  env.require = function(name) return modules[name] or require(name) end
  -- Older revisions have no car_look.
  local numbers = loadfile(dir .. "/car_look.lua")
  if numbers then modules["src.render.car_look"] = numbers() end
  for _, file in ipairs({ "car_plans", "car_damage", "car_sprites", "car_view" }) do
    local chunk = assert(loadfile(dir .. "/" .. file .. ".lua"))
    modules["src.render." .. file] = setfenv(chunk, env)()
  end
  local sprites = modules["src.render.car_sprites"]
  local get = sprites.get
  sprites.get = function(spec) return get(spec, 6) end
  return modules["src.render.car_view"], modules["src.render.car_plans"]
end

local lights = {
  { "Day", 1, 1, 1, shadowLength = 3, shadowAlpha = .7, sun = { .4, 1 } },
  { "Sunset", 1, .73, .52, shadowLength = 10, shadowAlpha = .6, sun = { -.8, .5 } },
  { "Night", .42, .55, .8, shadowLength = 1, shadowAlpha = .9, sun = { 0, 1 } },
}
local paints = { false, { .94,.08,.04 }, { .06,.36,1 }, { 1,.68,.03 }, { .96,.96,.96 }, { .09,.1,.12 } }

function bench.start()
  if os.getenv("SPPPD_GARAGE_OUTPUT") or os.getenv("SPPPD_GARAGE_TEST") then
    -- Nobody is there to close LÖVE's error screen.
    function love.errorhandler(msg) print(debug.traceback(tostring(msg), 2)) end
  end
  local oldView, oldPlans = renderer(assert(os.getenv("SPPPD_GARAGE_DIR"), "use make garage"))
  local views = { oldView, (renderer("src/render")) }
  -- The cars added since have nothing to compare with.
  local cars = {}
  for _, spec in ipairs(garage) do
    if oldPlans[spec.bodyStyle] then cars[#cars + 1] = spec
    else print("not in " .. os.getenv("SPPPD_GARAGE_REF") .. ": " .. spec.name) end
  end
  local labels = { "BASE   /   " .. os.getenv("SPPPD_GARAGE_REF"), "WORKING TREE" }
  local index, mode, paint, light, angle, zoom = 1, 0, 1, 1, 0, 1
  local font, title = g.newFont(15), g.newFont(24)
  local car, canvas, dents, damaged
  local function selectCar(i)
    index = (i - 1) % #cars + 1
    local s = cars[index]
    dents = {}
    car = { spec = s, model = dynamics.new(s), ghostTimer = 0, length = s.length*M, width = s.width*M }
  end
  selectCar(1)
  local function magnify(d)
    zoom = math.min(4, math.max(.25, zoom * 1.12^d))
  end
  function love.keypressed(k)
    if k == "escape" then love.event.quit()
    elseif k == "right" then selectCar(index + 1)
    elseif k == "left" then selectCar(index - 1)
    elseif k == "space" then mode = mode % 2 + 1
    elseif k == "tab" then mode = 0
    elseif k == "p" then paint = paint % #paints + 1
    elseif k == "l" then light = light % #lights + 1
    elseif k == "x" then damaged = not damaged
    elseif k == "r" then angle, zoom, paint, light, damaged = 0, 1, 1, 1, false end
  end
  function love.wheelmoved(_, dy) magnify(dy) end
  function love.mousemoved(_, _, dx)
    if love.mouse.isDown(1) then angle = angle + dx * .012 end
  end
  function love.update(dt)
    local function down(k) return love.keyboard.isDown(k) and 1 or 0 end
    angle = angle + (down("d") - down("a")) * dt * 2
    magnify((down("up") - down("down")) * dt * 8)
    car.model.brake = down("b")
  end
  love.mousepressed, love.mousereleased, love.keyreleased, love.focus = nil, nil, nil, nil
  love.touchpressed, love.touchmoved, love.touchreleased, love.textinput = nil, nil, nil, nil
  function love.draw()
    local w,h = g.getDimensions()
    local pw,ph = math.floor(w / (mode == 0 and 2 or 1)), h-140
    if not canvas or canvas:getWidth() ~= pw or canvas:getHeight() ~= ph then
      canvas = g.newCanvas(pw,ph)
    end
    local env = lights[light]
    car.color, car.lowBeam = paints[paint] or car.spec.color, light > 1
    local scale = zoom * math.min(pw,ph) * .78 / car.length
    g.clear(.05,.065,.09)
    g.setFont(title)
    g.setColor(1,1,1)
    g.print(("%02d / %02d    %s"):format(index,#cars,car.spec.name),20,14)
    g.setFont(font)
    g.printf(("%s    /    %s    /    %.0f%%"):format(env[1],paint == 1 and "Factory" or "Paint "..paint,zoom*100),0,20,w-20,"right")
    for i,view in ipairs(views) do
      if mode == 0 or mode == i then
        local x = mode == 0 and (i-1)*pw or 0
        g.push("all")
        g.setCanvas(canvas)
        g.clear(.19,.22,.26)
        g.translate(pw/2,ph/2)
        g.scale(scale)
        -- The two meshes belong to different sprites, even with identical hits.
        if damaged and not dents[i] then
          dents[i] = { dents = {}, owner = {}, missing = {}, wheelGone = {}, lamps = {}, lost = 0 }
          require("src.render.car_damage").dent(dents[i].dents, car.spec.length*.46, car.spec.width*.19, .55)
        end
        car.fx = damaged and dents[i] or nil
        view.drawShadow(car,0,0,angle,env)
        view.draw(car,0,0,angle)
        g.pop()
        g.setColor(env[2],env[3],env[4])
        g.draw(canvas,x,56)
        g.push("all")
        g.setScissor(x,56,pw,ph)
        g.translate(x+pw/2,56+ph/2)
        g.scale(scale)
        g.setBlendMode("add")
        view.drawLamps(car,0,0,angle)
        g.pop()
        g.setColor(.45,.91,1)
        g.print(labels[i],x+18,70)
      end
    end
    if mode == 0 then g.rectangle("fill",pw,56,1,ph) end
    g.setColor(.89,.92,.98)
    g.printf("Left / Right   Car      Space   A/B      Tab   Split      P   Paint      L   Light      B   Brake      X   Dent",0,h-66,w,"center")
    g.printf("A / D or drag   Rotate      Up / Down or wheel   Zoom      R   Reset      Esc   Exit",0,h-40,w,"center")
  end
  local output = os.getenv("SPPPD_GARAGE_OUTPUT")
  if output then
    local sheet = g.newCanvas(1600, 220 * math.ceil(#cars / 4))
    g.push("all")
    g.setCanvas(sheet)
    g.setFont(g.newFont(18))
    for side, view in ipairs(views) do
      g.clear(.16, .18, .21)
      for i, spec in ipairs(cars) do
        selectCar(i)
        car.color = spec.color
        local x = (i-1) % 4 * 400 + 200
        local y = math.floor((i-1) / 4) * 220 + 96
        g.push()
        g.translate(x,y)
        g.scale(5.4)
        view.drawShadow(car,0,0,0,lights[1])
        view.draw(car,0,0,0)
        g.pop()
        g.setColor(1,1,1)
        g.printf(spec.name,x-200,y+81,400,"center")
      end
      g.setCanvas()
      local png = require("src.compat").readback(sheet):encode("png")
      local name = side == 1 and os.getenv("SPPPD_GARAGE_REF") or "current"
      local file = assert(io.open(output .. "/" .. name .. ".png", "wb"))
      assert(file:write(png:getString()))
      assert(file:close())
      g.setCanvas(sheet)
    end
    g.pop()
    love.event.quit()
  elseif os.getenv("SPPPD_GARAGE_TEST") then
    for i = 1,#cars do
      selectCar(i)
      light, paint = (i-1) % #lights + 1, (i-1) % #paints + 1
      love.keypressed("l")
      love.keypressed("p")
      love.draw()
      love.keypressed("x")
      car.model.brake = 1
      love.wheelmoved(0, 1)
      angle = i * .2
      love.draw()
      assert(dents[1].mesh and dents[2].mesh, "missing damage mesh for " .. car.spec.id)
      love.keypressed("r")
    end
    for _, key in ipairs({ "space", "space", "tab" }) do
      love.keypressed(key)
      love.draw()
    end
    print(("Garage passed for %d cars"):format(#cars))
    love.event.quit()
  end
end
return bench
