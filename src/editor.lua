-- The track editor screen. Click to add nodes, drag to shape the circuit, and
-- press T to drive it. All edits go through src/editor_model.
local ui = require("src.ui")
local t = require("src.text")
local state = require("src.state")
local colors = require("src.colors")
local config = require("src.config")
local catalog = require("src.tracks.catalog")
local model = require("src.editor_model")
local share = require("src.tracks.share")
local web = require("src.web")
local input = require("src.input")
local settings = require("src.settings")
local account = require("src.account")
local online = require("src.tracks.online")
local net = require("src.net_http")
local mapEd = require("src.editor_map")
local cityMap = require("src.maps.map")
local mapCatalog = require("src.maps.catalog")

local editor = {}

local PANEL = 150          -- at scale 1
local NODE_R = 7
local GRID = 25
local REBUILD_DELAY = 0.12

local doc, track, issues, stats
local cam = { x = 0, y = 0, zoom = 0.4 }
local selected, hovered
local drag
local snapGrid = false
local status, statusTime = "", 0
local overlay
local rebuildTimer = 0
local ribbon, centerLine, lineStrip
local barTop = math.huge  -- where map mode's bar of brushes starts, down the screen

local function say(message)
  status, statusTime = message, 3
end

-- World here means track-file units, the same units nodes are stored in.
local function toWorld(sx, sy)
  local sw, sh = love.graphics.getDimensions()
  return (sx - sw / 2) / cam.zoom + cam.x, (sy - sh / 2) / cam.zoom + cam.y
end

local function toScreen(x, y)
  local sw, sh = love.graphics.getDimensions()
  return (x - cam.x) * cam.zoom + sw / 2, (y - cam.y) * cam.zoom + sh / 2
end

local function snap(x, y)
  if snapGrid then
    return math.floor(x / GRID + 0.5) * GRID, math.floor(y / GRID + 0.5) * GRID
  end
  return x, y
end

local function panelWidth()
  return PANEL * ui.scale()
end

local function rebuildMeshes()
  ribbon, centerLine, lineStrip = nil, nil, nil
  if not track then return end
  local s = doc.scale
  local verts = {}
  local a, b = colors.asphalt, colors.asphalt
  local function column(p)
    verts[#verts + 1] = { p.lx / s, p.ly / s, 0, 0, a[1] * 2.2, a[2] * 2.2, a[3] * 2.2, 1 }
    verts[#verts + 1] = { p.rx / s, p.ry / s, 0, 0, b[1] * 2.2, b[2] * 2.2, b[3] * 2.2, 1 }
  end
  for i = 1, track.count do column(track.samples[i]) end
  column(track.samples[1])
  ribbon = love.graphics.newMesh(verts, "strip", "static")

  lineStrip = {}
  for i = 1, track.count do
    lineStrip[#lineStrip + 1] = track.samples[i].lineX / s
    lineStrip[#lineStrip + 1] = track.samples[i].lineY / s
  end
  lineStrip[#lineStrip + 1] = lineStrip[1]
  lineStrip[#lineStrip + 1] = lineStrip[2]
end

local function rebuild()
  if doc.map then
    track, stats = nil, nil
    local problem = cityMap.check(doc.def)
    issues = problem and { problem } or {}
    rebuildMeshes()
    return
  end
  track, issues, stats = model.build(doc)
  rebuildMeshes()
end

local function changed()
  rebuildTimer = REBUILD_DELAY
end

local function fitView()
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  local pad = 140
  if doc.map then
    minX, minY = 0, 0
    maxX, maxY = doc.def.w * cityMap.CELL, doc.def.h * cityMap.CELL
    pad = cityMap.CELL
  else
    for _, n in ipairs(doc.nodes) do
      minX, minY = math.min(minX, n.x), math.min(minY, n.y)
      maxX, maxY = math.max(maxX, n.x), math.max(maxY, n.y)
    end
  end
  local sw, sh = love.graphics.getDimensions()
  local panel = panelWidth()
  -- A map keeps clear of the bar of brushes and the text over it.
  local bottom = doc.map and 60 * ui.scale() or 0
  local zx = (sw - panel) / (maxX - minX + pad * 2)
  local zy = (sh - bottom) / (maxY - minY + pad * 2)
  cam.zoom = math.min(zx, zy)
  cam.x = (minX + maxX) / 2 - panel / 2 / cam.zoom
  cam.y = (minY + maxY) / 2 + bottom / 2 / cam.zoom
end

-- New tracks never take a name that's already in use.
local function freshName()
  local name, n = "my_track", 1
  while catalog.find(name) do
    n = n + 1
    name = "my_track_" .. n
  end
  return name
end

local function freshMapName()
  local name, n = "my_map", 1
  while mapCatalog.find(name) do
    n = n + 1
    name = "my_map_" .. n
  end
  return name
end

function editor.open(existing)
  doc = existing or doc or model.new(freshName())
  selected, drag, overlay = nil, nil, nil
  rebuild()
  fitView()
end

-- Actions ----------------------------------------------------------------------

local function setDocument(newDoc)
  doc = newDoc
  mapEd.reset()
  selected, drag, overlay = nil, nil, nil
  rebuild()
  fitView()
end

local function saveMap()
  -- Built-in maps are never replaced either.
  local existing = mapCatalog.find(doc.name)
  if doc.builtin or (existing and existing.builtin) then
    doc.name = doc.name .. "_edit"
    doc.title = t("editor.copyTitle", { track = doc.title })
    doc.builtin = false
  end
  doc.def.title = cityMap.cleanTitle(doc.title)
  if mapCatalog.save(doc.name, doc.def) then
    doc.dirty = false
    say(t("editor.saved", { track = doc.title }))
  else
    say(t("editor.couldntSaveMap"))
  end
end

local function saveTrack()
  if doc.map then return saveMap() end
  -- Built-in tracks are never replaced: saving makes your own copy.
  local existing = catalog.find(doc.name)
  if doc.builtin or (existing and existing.builtin) then
    doc.name = doc.name .. "_edit"
    doc.title = t("editor.copyTitle", { track = doc.title })
    doc.builtin = false
  end
  if catalog.save(doc.name, model.definition(doc)) then
    doc.dirty = false
    say(t("editor.saved", { track = doc.title }))
  else
    say(t("editor.couldntSaveTrack"))
  end
end

local function testDrive()
  if doc.map then
    local problem = cityMap.check(doc.def)
    if problem then
      say(problem)
      return
    end
    require("src.menu").testDriveMap(doc)
    return
  end
  if not track then
    say(t("editor.fixToDrive"))
    return
  end
  require("src.menu").testDrive(doc, track)
end

local function undo()
  if model.undo(doc) then selected = nil changed() say(t("editor.undone")) end
end

local function redo()
  if model.redo(doc) then selected = nil changed() say(t("editor.redone")) end
end

local function reverseTrack()
  model.reverse(doc)
  selected = nil
  changed()
  say(t("editor.reversed"))
end

local function rename()
  ui.startEditing(doc.name, function(value)
    if value ~= "" then
      doc.name = value:lower():gsub(" ", "_")
      doc.title = value:upper():gsub("_", " ")
      doc.dirty = true
    end
  end, "^[%w_ ]$", 18)
end

-- Sharing tracks: a file in the save folder's shared/ folder, which EXPORT opens so
-- the file can be sent anywhere, or one line of text on the clipboard. A file is the
-- track's plain wire text; IMPORT reads files, drops and the clipboard alike, all
-- through share.import. See src/tracks/share.lua.
local SHARED = "shared"
local FILE_EXT = ".spppd"

local function openShared()
  love.filesystem.createDirectory(SHARED)
  love.system.openURL("file://" .. love.filesystem.getSaveDirectory() .. "/" .. SHARED)
end

local function exportFile()
  love.filesystem.createDirectory(SHARED)
  local file = SHARED .. "/" .. doc.name .. FILE_EXT
  if love.filesystem.write(file, share.text(model.definition(doc))) then
    say(t("editor.exported", { file = doc.name .. FILE_EXT }))
    openShared()
  else
    say(t("editor.couldntExport"))
  end
end

local function copyCode()
  love.system.setClipboardText(share.export(model.definition(doc)))
  say(t("editor.codeCopied"))
end

-- Sending a track to the server in the settings, where it waits for whoever runs it
-- to approve it, then shows in TRACKS ONLINE. Without HTTPS in this LÖVE, the page
-- at spppd.xyz/tracks takes it instead, from a pasted code.
local sending = { state = nil, message = nil }

function editor.openSend()
  if not track then
    say(t("editor.fixToSend"))
    return
  end
  if not net.available() then
    copyCode()
    love.system.openURL(config.TRACKS_URL)
    return
  end
  local driver = account.driver()
  if settings.trackAuthor == "" and driver then settings.trackAuthor = driver.name end
  sending.state, sending.message = nil, nil
  overlay = "send"
end

local function sendTrack()
  ui.commitEditing()
  if sending.state == "sending" then return end
  local author = settings.trackAuthor
  if author ~= "" and account.nameProblem(author) then
    sending.state, sending.message = "failed", account.nameProblem(author)
    return
  end
  settings.save()
  sending.state, sending.message = "sending", nil
  online.send(model.definition(doc), author, settings.trackContact, function(ok, message)
    sending.state, sending.message = ok and "sent" or "failed", message
  end)
end

local function closeSend()
  if ui.editing then ui.commitEditing() end
  overlay = nil
end

-- A track's text, from a file or the clipboard, opened as a new, unsaved track.
local function importText(text, from)
  local def, why = share.import(text)
  if not def then
    say(t("editor.noTrackIn", { file = from, why = why and t.said(why) or "?" }))
    return false
  end
  local name = catalog.uniqueName(def.title)
  local ok, imported = pcall(model.fromEntry, { name = name, title = def.title, def = def })
  if not ok then
    say(t("editor.cantOpen"))
    return false
  end
  setDocument(imported)
  doc.dirty = true
  say(t("editor.imported", { track = doc.title }))
  return true
end

-- Track files in the shared folder, newest first.
local function sharedFiles()
  local out = {}
  for _, name in ipairs(love.filesystem.getDirectoryItems(SHARED)) do
    local info = love.filesystem.getInfo(SHARED .. "/" .. name, "file")
    if info and (name:sub(-#FILE_EXT) == FILE_EXT or name:sub(-4) == ".txt") then
      out[#out + 1] = { name = name, time = info.modtime or 0 }
    end
  end
  table.sort(out, function(a, b) return a.time > b.time end)
  return out
end

-- A saved or built-in track, opened for editing.
function editor.openEntry(entry)
  setDocument(model.fromEntry(entry))
  say(t("editor.opened", { track = entry.title }))
end

-- Puts a dialog up by name: open, new, import, send, leave. For tests.
function editor.show(name)
  overlay = name
end
editor.say = say

function editor.openImport()
  overlay = "import"
end

-- A file dropped on the editor's window, from anywhere on the computer.
function editor.filedropped(file)
  if file:getSize() > share.MAX_CODE * 2 then
    say(t("editor.fileTooBig"))
    return
  end
  if not file:open("r") then
    say(t("editor.cantReadFile"))
    return
  end
  local text = file:read()
  file:close()
  local name = file:getFilename():match("[^/\\]+$") or t("editor.theFile")
  if importText(text, name) then overlay = nil end
end

local function goBack()
  overlay = nil
  state.screen = "menu"
  require("src.menu").demoRunning = false
  require("src.menu").enter()
end

local function requestBack()
  if doc.dirty then overlay = "leave" else goBack() end
end

local function cycleTheme()
  for i, theme in ipairs(model.THEMES) do
    if theme == doc.theme then
      doc.theme = model.THEMES[i % #model.THEMES + 1]
      doc.dirty = true
      return
    end
  end
  doc.theme = model.THEMES[1]
end

-- A map has cells and props, not nodes: its own rows.
local function mapRows()
  return {
    { id = "testDrive", value = "T", activate = testDrive },
    { id = "save", value = "CTRL S", activate = saveTrack },
    { id = "open", activate = function() overlay = "open" end },
    { id = "new", activate = function() overlay = "new" end },
    { id = "name", activate = rename },
    { id = "size", value = function() return doc.def.w .. "X" .. doc.def.h end, activate = function()
        model.resizeMap(doc)
        changed()
        fitView()
      end },
    { id = "undo", value = "CTRL Z", activate = undo },
    { id = "redo", value = "CTRL Y", activate = redo },
    { id = "fitView", value = "F", activate = fitView },
    { id = "back", value = t("key.escape"), activate = requestBack },
  }
end

local function toolRows()
  if doc.map then return mapRows() end
  local rows = {
    { id = "testDrive", value = "T", activate = testDrive },
    { id = "save", value = "CTRL S", activate = saveTrack },
    { id = "open", activate = function() overlay = "open" end },
    { id = "new", activate = function() overlay = "new" end },
    { id = "import", activate = editor.openImport, sharing = true },
    { id = "export", activate = exportFile, sharing = true },
    { id = "copyCode", activate = copyCode, sharing = true },
    { id = "sendOnline", activate = editor.openSend, sharing = true },
    { id = "name", activate = rename },
    { id = "scenery", value = function() return t("scenery." .. doc.theme) end, activate = cycleTheme },
    { id = "road", value = function() return t("road." .. model.roadSkin(doc)) end,
      activate = function() model.cycleRoad(doc) changed() end },
    { id = "gutters", value = function() return doc.gutters and t("on") or t("off") end, activate = function()
        doc.gutters = not doc.gutters or nil
        doc.dirty = true
        changed()
      end },
    { id = "setStart", value = t("key.return"), disabled = selected == nil, activate = function()
        model.setStart(doc, selected)
        changed()
        say(t("editor.startMoved"))
      end },
    { id = "stand", value = function()
        return doc.stand and (doc.stand.side == "l" and t("editor.left") or t("editor.right")) or t("editor.none")
      end, disabled = selected == nil, activate = function()
        local side = model.setStand(doc, selected)
        changed()
        say(side == "r" and t("editor.standRight") or side == "l" and t("editor.standLeft")
          or t("editor.standGone"))
      end },
    { id = "deleteNode", value = t("editor.deleteKey"), disabled = selected == nil, activate = function()
        if model.removeNode(doc, selected) then selected = nil changed() else say(t("editor.fourNodes")) end
      end },
    { id = "reverse", activate = reverseTrack },
    { id = "undo", value = "CTRL Z", activate = undo },
    { id = "redo", value = "CTRL Y", activate = redo },
    { id = "snap", value = function() return snapGrid and t("on") or t("off") end,
      activate = function() snapGrid = not snapGrid end },
    { id = "fitView", value = "F", activate = fitView },
    { id = "back", value = t("key.escape"), activate = requestBack },
  }
  -- In a browser the save folder is the page's storage, and love.js keeps its own
  -- clipboard, so neither files nor codes could leave or arrive: no sharing there.
  if web.on then
    for i = #rows, 1, -1 do
      if rows[i].sharing then table.remove(rows, i) end
    end
  end
  return rows
end

-- Mouse -------------------------------------------------------------------------

local function overPanel(x)
  return x < panelWidth()
end

local function widthHandles(index)
  local n = doc.nodes[index]
  local count = #doc.nodes
  local p, q = doc.nodes[(index - 2) % count + 1], doc.nodes[index % count + 1]
  local tx, ty = q.x - p.x, q.y - p.y
  local len = math.sqrt(tx * tx + ty * ty)
  if len < 1e-6 then len = 1 end
  tx, ty = tx / len, ty / len
  local lx, ly = n.x + ty * n.wl, n.y - tx * n.wl
  local rx, ry = n.x - ty * n.wr, n.y + tx * n.wr
  return lx, ly, rx, ry, ty, -tx
end

local function hitHandle(wx, wy)
  if not selected then return nil end
  local lx, ly, rx, ry = widthHandles(selected)
  local r = (NODE_R + 4) / cam.zoom
  if math.sqrt((wx - lx) ^ 2 + (wy - ly) ^ 2) < r then return "l" end
  if math.sqrt((wx - rx) ^ 2 + (wy - ry) ^ 2) < r then return "r" end
  return nil
end

function editor.mousepressed(x, y, button)
  if overlay or ui.editing then return end
  if overPanel(x) then return end
  local wx, wy = toWorld(x, y)
  if doc.map then
    -- The bar of brushes takes its own clicks.
    if y >= barTop then return end
    if not mapEd.mousepressed(doc, wx, wy, button, changed, say) and button ~= 1 then
      drag = { kind = "pan", x = x, y = y, camX = cam.x, camY = cam.y }
    end
    return
  end
  local radius = (NODE_R + 5) / cam.zoom

  if button == 1 then
    local handle = hitHandle(wx, wy)
    if handle then
      model.checkpoint(doc)
      drag = { kind = "width", side = handle }
      return
    end
    local index = model.nodeAt(doc, wx, wy, radius)
    if index then
      selected = index
      model.checkpoint(doc)
      drag = { kind = "node" }
    else
      wx, wy = snap(wx, wy)
      selected = model.insertNode(doc, wx, wy)
      drag = { kind = "node" }
      changed()
    end
  elseif button == 2 then
    local index = model.nodeAt(doc, wx, wy, radius)
    if index then
      if model.removeNode(doc, index) then
        selected = nil
        changed()
      else
        say(t("editor.fourNodes"))
      end
    else
      drag = { kind = "pan", x = x, y = y, camX = cam.x, camY = cam.y }
    end
  elseif button == 3 then
    drag = { kind = "pan", x = x, y = y, camX = cam.x, camY = cam.y }
  end
end

function editor.mousereleased()
  if drag and drag.kind ~= "pan" then rebuildTimer = 0.01 end
  drag = nil
  mapEd.mousereleased()
end

function editor.mousemoved(x, y)
  local wx, wy = toWorld(x, y)
  if doc.map then
    if drag and drag.kind == "pan" then
      cam.x = drag.camX - (x - drag.x) / cam.zoom
      cam.y = drag.camY - (y - drag.y) / cam.zoom
    else
      mapEd.mousemoved(doc, wx, wy, changed)
    end
    return
  end
  hovered = not overlay and not overPanel(x) and model.nodeAt(doc, wx, wy, (NODE_R + 5) / cam.zoom) or nil
  if not drag then return end
  if drag.kind == "pan" then
    cam.x = drag.camX - (x - drag.x) / cam.zoom
    cam.y = drag.camY - (y - drag.y) / cam.zoom
  elseif drag.kind == "node" then
    wx, wy = snap(wx, wy)
    model.moveNode(doc, selected, wx, wy)
    changed()
  elseif drag.kind == "width" then
    local n = doc.nodes[selected]
    local width = math.sqrt((wx - n.x) ^ 2 + (wy - n.y) ^ 2)
    model.setWidth(doc, selected, drag.side, width, love.keyboard.isDown("lshift", "rshift"))
    changed()
  end
end

function editor.wheelmoved(_, y)
  if overlay then return end
  local mx, my = love.mouse.getPosition()
  local beforeX, beforeY = toWorld(mx, my)
  cam.zoom = math.max(0.06, math.min(4, cam.zoom * (y > 0 and 1.15 or 1 / 1.15)))
  local afterX, afterY = toWorld(mx, my)
  cam.x = cam.x + beforeX - afterX
  cam.y = cam.y + beforeY - afterY
end

-- Keyboard ------------------------------------------------------------------------

function editor.keypressed(key)
  if ui.editing or overlay then
    if not ui.editing and (overlay == "open" or overlay == "import" or overlay == "send" or overlay == "new") and key == "escape" then
      overlay = nil
      return
    end
    ui.keypressed(key)
    return
  end
  local ctrl = love.keyboard.isDown("lctrl", "rctrl")
  local shift = love.keyboard.isDown("lshift", "rshift")
  if key == "s" and ctrl then saveTrack()
  elseif key == "z" and ctrl and shift then redo()
  elseif key == "z" and ctrl then undo()
  elseif key == "y" and ctrl then redo()
  elseif key == "t" then testDrive()
  elseif key == "f" then fitView()
  elseif key == "g" and not doc.map then snapGrid = not snapGrid
  elseif key == "escape" then requestBack()
  elseif doc.map then
    mapEd.keypressed(key)
  elseif key == "delete" and selected then
    if model.removeNode(doc, selected) then selected = nil changed() end
  elseif key == "return" and selected then
    model.setStart(doc, selected)
    changed()
    say(t("editor.startMoved"))
  elseif key == "tab" then
    selected = ((selected or 0) % #doc.nodes) + 1
  end
end

function editor.textinput(t)
  ui.textinput(t)
end

function editor.update(dt)
  if rebuildTimer > 0 then
    rebuildTimer = rebuildTimer - dt
    if rebuildTimer <= 0 then rebuild() end
  end
  statusTime = math.max(0, statusTime - dt)
end

-- Drawing -------------------------------------------------------------------------

local function drawGrid(sw, sh)
  local step = GRID * (cam.zoom < 0.3 and 8 or (cam.zoom < 0.7 and 4 or 1))
  local x0, y0 = toWorld(0, 0)
  local x1, y1 = toWorld(sw, sh)
  love.graphics.setColor(1, 1, 1, 0.045)
  love.graphics.setLineWidth(1 / cam.zoom)
  for x = math.floor(x0 / step) * step, x1, step do love.graphics.line(x, y0, x, y1) end
  for y = math.floor(y0 / step) * step, y1, step do love.graphics.line(x0, y, x1, y) end
end

local function drawTrackShape()
  if not track then return end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(ribbon)
  local s = doc.scale
  local samples = track.samples
  local n = track.count

  -- Edges, with kerbs and gutters picked out
  love.graphics.setLineWidth(2 / cam.zoom)
  for i = 1, n do
    local a, b = samples[i], samples[i % n + 1]
    love.graphics.setColor((a.gutterL or 0) > 0 and colors.gutter or a.kerbL and colors.kerb or colors.paint)
    love.graphics.line(a.lx / s, a.ly / s, b.lx / s, b.ly / s)
    love.graphics.setColor((a.gutterR or 0) > 0 and colors.gutter or a.kerbR and colors.kerb or colors.paint)
    love.graphics.line(a.rx / s, a.ry / s, b.rx / s, b.ry / s)
  end

  -- Barriers and racing line, quieter
  love.graphics.setLineWidth(1.5 / cam.zoom)
  love.graphics.setColor(colors.muted[1], colors.muted[2], colors.muted[3], 0.45)
  for _, wall in ipairs({ track.barrierL, track.barrierR }) do
    local pts = {}
    for _, p in ipairs(wall) do
      pts[#pts + 1] = p.x / s
      pts[#pts + 1] = p.y / s
    end
    pts[#pts + 1] = pts[1]
    pts[#pts + 1] = pts[2]
    love.graphics.line(pts)
  end
  love.graphics.setColor(colors.sectorGreen[1], colors.sectorGreen[2], colors.sectorGreen[3], 0.55)
  love.graphics.line(lineStrip)

  -- The grandstand, where the race will put it
  local st = track.stand
  if st then
    love.graphics.push()
    love.graphics.translate(st.x / s, st.y / s)
    love.graphics.rotate(st.angle)
    love.graphics.setColor(colors.marshal[1], colors.marshal[2], colors.marshal[3], 0.35)
    love.graphics.rectangle("fill", -st.len / 2 / s, -st.depth / 2 / s, st.len / s, st.depth / s)
    love.graphics.setColor(colors.marshal)
    love.graphics.setLineWidth(1.5 / cam.zoom)
    love.graphics.rectangle("line", -st.len / 2 / s, -st.depth / 2 / s, st.len / s, st.depth / s)
    love.graphics.pop()
  end
end

local function drawStart()
  local st = doc.startPoint
  if not st then return end
  local sx, sy = toScreen(st.x, st.y)
  local ca, sa = math.cos(st.angle or 0), math.sin(st.angle or 0)
  love.graphics.setColor(colors.marshal)
  love.graphics.setLineWidth(3)
  love.graphics.line(sx - sa * 14, sy + ca * 14, sx + sa * 14, sy - ca * 14)
  love.graphics.line(sx, sy, sx + ca * 26, sy + sa * 26)
  love.graphics.polygon("fill", sx + ca * 34, sy + sa * 34, sx + ca * 24 - sa * 6, sy + sa * 24 + ca * 6,
    sx + ca * 24 + sa * 6, sy + sa * 24 - ca * 6)
end

local function drawNodes()
  for i, n in ipairs(doc.nodes) do
    local sx, sy = toScreen(n.x, n.y)
    if i == selected then
      love.graphics.setColor(colors.marshal)
      love.graphics.circle("fill", sx, sy, NODE_R + 2)
    elseif i == hovered then
      love.graphics.setColor(colors.paint)
      love.graphics.circle("fill", sx, sy, NODE_R + 1)
    else
      love.graphics.setColor(colors.asphaltDeep)
      love.graphics.circle("fill", sx, sy, NODE_R)
      love.graphics.setColor(colors.paint)
      love.graphics.setLineWidth(2)
      love.graphics.circle("line", sx, sy, NODE_R)
    end
  end
  if selected then
    local lx, ly, rx, ry = widthHandles(selected)
    for _, p in ipairs({ { lx, ly }, { rx, ry } }) do
      local sx, sy = toScreen(p[1], p[2])
      local nx, ny = toScreen(doc.nodes[selected].x, doc.nodes[selected].y)
      love.graphics.setColor(colors.sectorGreen)
      love.graphics.setLineWidth(1.5)
      love.graphics.line(nx, ny, sx, sy)
      love.graphics.rectangle("fill", sx - 5, sy - 5, 10, 10)
    end
  end
end

local function drawStats(sw, sh, s)
  local x = panelWidth() + 8 * s
  local y = math.min(sh, barTop) - 12 * s
  if doc.map then
    local def = doc.def
    ui.text(t("editor.mapStats", { w = def.w, h = def.h,
      km = string.format("%.2f", def.w * cityMap.CELL / 1000), n = #def.props }), x, y, 6 * s, colors.paint)
  elseif track then
    ui.text(t("editor.trackStats", { km = string.format("%.2f", track.length / config.METER / 1000),
      m = string.format("%.1f", stats.narrowest) }),
      x, y, 6 * s, colors.paint)
  end
  for i, issue in ipairs(issues or {}) do
    -- Row 1 up from the stats is the hint line.
    ui.text(issue, x, y - (i + 1) * 11 * s, 6 * s, colors.kerb)
  end
  if statusTime > 0 then
    ui.text(status, 0, 8 * s, 7 * s, colors.marshal, "center", sw + panelWidth())
  end
end

-- A dialog over the editor: a sheet with a title, a note under it if any, and its
-- rows. Sized to them, up to the screen's height.
local function dialog(id, sw, sh, s, width, title, note, rows, noteColor)
  local kit, theme = require("src.ui.kit"), require("src.ui.theme")
  local common = require("src.menus.common")
  local pad = theme.gap("lg", s)
  local w = math.min(sw - 2 * pad, width * s)
  local noteH = note and kit.wrapHeight("caption", s, note, w - 2 * pad) + theme.gap("md", s) or 0
  local titleH = 3 * s + pad + theme.textSize("title", s) + theme.gap("lg", s)
  local h = math.min(sh - 2 * pad, titleH + noteH + #rows * theme.rowH(s) + pad)
  local ix, iy, iw, ih = kit.sheet((sw - w) / 2, (sh - h) / 2, w, h, s, title)
  if note then kit.text("caption", s, note, ix, iy, noteColor or "dim", "left", iw) end
  common.rows(id, rows, ix, iy + noteH, iw, ih - noteH, s, { bare = true })
end

local function drawOpen(sw, sh, s)
  local rows = {}
  for _, entry in ipairs(mapCatalog.all()) do
    rows[#rows + 1] = {
      id = "map:" .. entry.name,
      label = entry.title,
      value = entry.builtin and t("editor.cityMap") or t("editor.yourMap"),
      activate = function()
        setDocument(model.mapFromEntry(entry))
        say(t("editor.opened", { track = entry.title }))
      end,
    }
  end
  for _, entry in ipairs(catalog.all()) do
    rows[#rows + 1] = {
      id = entry.name,
      label = entry.title,
      value = entry.author or t("editor.yours"),
      activate = function()
        setDocument(model.fromEntry(entry))
        say(t("editor.opened", { track = entry.title }))
      end,
    }
  end
  rows[#rows + 1] = { id = "cancel", activate = function() overlay = nil end }
  dialog("editor-open", sw, sh, s, 300, t("editor.openTitle"), nil, rows)
end

-- NEW: a circuit to race, or a city map to roam.
local function drawNew(sw, sh, s)
  local rows = {
    { id = "circuit", value = t("editor.circuitNote"), activate = function()
        setDocument(model.new(freshName()))
        say(t("editor.newTrack"))
      end },
    { id = "cityMap", value = t("editor.cityMapNote"), activate = function()
        setDocument(model.newMap(freshMapName()))
        say(t("editor.newMap"))
      end },
    { id = "cancel", activate = function() overlay = nil end },
  }
  dialog("editor-new", sw, sh, s, 280, t("editor.newTitle"), nil, rows)
end

local function drawImport(sw, sh, s)
  local rows = {}
  -- The newest files; the sheet scrolls when there are more than fit.
  for i, file in ipairs(sharedFiles()) do
    if i > 20 then break end
    rows[#rows + 1] = {
      id = "file:" .. file.name,
      label = file.name:upper(),
      activate = function()
        if importText(love.filesystem.read(SHARED .. "/" .. file.name), file.name) then overlay = nil end
      end,
    }
  end
  rows[#rows + 1] = { id = "pasteFromClipboard", activate = function()
      if importText(love.system.getClipboardText(), t("editor.theClipboard")) then overlay = nil end
    end }
  -- spppd.xyz/tracks: in the game where it can fetch them (LÖVE 12), else the page.
  rows[#rows + 1] = { id = "browseTracksOnline", activate = function()
      overlay = nil
      require("src.menu").openTracks(true)
    end }
  rows[#rows + 1] = { id = "openSharedFolder", activate = openShared }
  rows[#rows + 1] = { id = "cancel", activate = function() overlay = nil end }
  dialog("editor-import", sw, sh, s, 320, t("editor.importTitle"), t("editor.importNote"), rows)
end

-- A field in the SEND dialog: what's typed while it's being edited, else its value.
local function sendField(key, empty)
  return function()
    if ui.editing and ui.editing.field == key then return ui.editing.value .. "_" end
    local value = settings[key]
    return value ~= "" and value or empty
  end
end

local function editSendField(key, pattern, maxLength)
  return function()
    ui.commitEditing()
    local e = ui.startEditing(settings[key], function(value)
      settings[key] = value:match("^%s*(.-)%s*$")
      if key == "trackAuthor" then settings[key] = settings[key]:upper() end
      settings.save()
    end, pattern, maxLength)
    e.field = key
  end
end

local function drawSend(sw, sh, s)
  local host = settings.serverAddress()
  local busy = sending.state == "sending"
  local rows = {
    { id = "yourName", value = sendField("trackAuthor", t("editor.none")),
      activate = editSendField("trackAuthor", "^[%w_%-]$", 12) },
    { id = "email", value = sendField("trackContact", t("editor.optional")),
      activate = editSendField("trackContact", "^[%w%.%-_@+]$", 60) },
    { id = "send", label = sending.state == "sent" and t("editor.sent") or nil, value = busy and "..." or nil,
      disabled = busy or sending.state == "sent", activate = sendTrack },
    { id = sending.state == "sent" and "done" or "cancel", activate = closeSend },
  }
  local note = t("editor.sendNote", { host = host })
  local color = "dim"
  if sending.message then
    note, color = sending.message, sending.state == "failed" and "danger" or "text"
  end
  dialog("editor-send", sw, sh, s, 340, t("editor.sendTitle", { track = doc.title }), note, rows, color)
end

local function drawLeave(sw, sh, s)
  local rows = {
    { id = "saveAndLeave", activate = function() saveTrack() goBack() end },
    { id = "leaveWithoutSaving", activate = goBack },
    { id = "keepEditing", activate = function() overlay = nil end },
  }
  dialog("editor-leave", sw, sh, s, 280, t("editor.leaveTitle"), t("editor.leaveNote"), rows)
end

-- How to work the editor, over the foot of the picture: on as many lines as the
-- window needs, up from y.
local function drawHelp(line, x, y, w, s)
  local font = ui.font(5 * s)
  local _, lines = font:getWrap(line, w)
  local step = font:getHeight() * font:getLineHeight()
  for i, part in ipairs(lines) do
    ui.text((part:gsub("%s+$", "")), x, y - (#lines - i) * step, 5 * s, colors.muted)
  end
end

function editor.draw(sw, sh)
  local s = ui.scale(sw, sh)
  love.graphics.clear(0.085, 0.09, 0.1)

  love.graphics.push()
  love.graphics.translate(sw / 2, sh / 2)
  love.graphics.scale(cam.zoom)
  love.graphics.translate(-cam.x, -cam.y)
  if doc.map then
    local mx, my
    if not overlay then mx, my = toWorld(love.mouse.getPosition()) end
    mapEd.drawWorld(doc, cam, mx, my)
  else
    drawGrid(sw, sh)
    drawTrackShape()
  end
  love.graphics.pop()

  if not doc.map then
    drawStart()
    drawNodes()
  end

  local w = panelWidth()
  ui.panel(0, 0, w, sh, 0.95)
  love.graphics.setColor(colors.kerb)
  love.graphics.rectangle("fill", w, 0, s, sh)
  ui.text(doc.title .. (doc.dirty and " *" or ""), 8 * s, 8 * s, 6 * s, colors.marshal, "left", w - 12 * s)
  -- While a dialog is open it owns the input, not the toolbar behind it.
  local nav, clicked, press = ui.nav, ui.clicked, ui.press
  local modal = overlay ~= nil or ui.editing ~= nil
  if modal then ui.nav, ui.clicked, ui.press = {}, false, nil end
  local rows = toolRows()
  local rowH = math.min(14 * s, (sh - 40 * s) / #rows)
  ui.list("editor-tools", rows, 2 * s, 28 * s, w - 8 * s, rowH, 5 * s, s)
  if modal then ui.nav, ui.clicked, ui.press = nav, clicked, press end

  barTop = math.huge
  if doc.map then
    if modal then ui.nav, ui.clicked, ui.press = {}, false, nil end
    barTop = sh - mapEd.drawBar(w + s, sh, sw - w - s, s)
    if modal then ui.nav, ui.clicked, ui.press = nav, clicked, press end
  end
  if ui.editing and overlay ~= "send" then
    ui.text(t("editor.naming", { name = ui.editing.value .. "_" }), 0, 24 * s, 8 * s, colors.paint, "center", sw + w)
  elseif doc.map then
    drawHelp(t("editor.mapHelp"), w + 8 * s, math.min(sh, barTop) - 23 * s, sw - w - 16 * s, s)
  else
    drawHelp(t("editor.trackHelp"), w + 8 * s, sh - 23 * s, sw - w - 16 * s, s)
  end
  drawStats(sw, sh, s)

  if overlay == "open" then drawOpen(sw, sh, s)
  elseif overlay == "import" then drawImport(sw, sh, s)
  elseif overlay == "send" then drawSend(sw, sh, s)
  elseif overlay == "leave" then drawLeave(sw, sh, s)
  elseif overlay == "new" then drawNew(sw, sh, s) end
end

function editor.currentDoc()
  return doc
end

-- Where a point of the document is on the screen, for the tests.
function editor.screenOf(x, y)
  return toScreen(x, y)
end

return editor
