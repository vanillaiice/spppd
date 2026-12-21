-- ONLINE. Before connecting: the ways in as buttons, the car you'll bring as a
-- card, and BEFORE YOU RACE as a sheet that opens by itself the first time. In a
-- room or a queue: what can be done there, and who's in it beside that.
local ui = require("src.ui")
local kit = require("src.ui.kit")
local theme = require("src.ui.theme")
local common = require("src.menus.common")
local setup = require("src.menus.setup")
local settings = require("src.settings")
local network = require("src.network_manager")
local garage = require("src.entities.garage")
local account = require("src.account")

local M = { notes = false }

local function find(rows, label)
  for _, row in ipairs(rows) do
    if row.label == label then return row end
  end
end

-- BEFORE YOU RACE, in a sheet. Returns true while it's open.
local function drawNotes(menu, w, h, s)
  local sw = math.min(w - 24 * s, 520 * s)
  local sh = h - 24 * s
  local ix, iy, iw, ih = kit.sheet((w - sw) / 2, (h - sh) / 2, sw, sh, s, "BEFORE YOU RACE")
  local bh = theme.buttonH(s)
  kit.scroll("online/notes", ix, iy, iw, ih - bh - theme.gap("md", s), s, function(x, y, cw)
    local ny = y
    for _, note in ipairs(menu.ONLINE_NOTES) do
      theme.set("accent")
      love.graphics.rectangle("fill", x, ny + theme.textSize("body", s) * 0.35, 4 * s, 4 * s)
      kit.text("body", s, note, x + 12 * s, ny, "text", "left", cw - 16 * s)
      ny = ny + kit.wrapHeight("body", s, note, cw - 16 * s) + theme.gap("md", s)
    end
    return ny - y
  end)
  if kit.button("online/notes/ok", "GOT IT", ix, iy + ih - bh, iw, bh, s, { style = "primary", default = true }) then
    M.closeNotes()
  end
end

function M.openNotes()
  M.notes = true
  kit.scrollTop("online/notes")
  ui.newScreen("online/notes/ok")
end

function M.closeNotes()
  M.notes = false
  if not settings.seenOnlineNotes then
    settings.seenOnlineNotes = true
    settings.save()
  end
  ui.newScreen()
end

-- The ways in and the car, before connecting.
local function drawIdle(menu, rows, w, h, s)
  local failed = network.status == "error"
  local bx, by, bw, bh, out = common.frame("online", w, h, s, { title = "ONLINE", help = setup.helpText(menu, true),
    actions = { { id = "notes", icon = "info", hint = "What to know before racing online." } } })
  if out.action == "notes" then M.openNotes() end
  local gap = theme.gap("md", s)
  local leftW = math.floor(bw * 0.48)
  local rx, rw = bx + leftW + theme.gap("lg", s), bw - leftW - theme.gap("lg", s)
  local bh1 = theme.buttonH(s)
  local big = math.max(bh1, theme.target(s, 30))
  local y = by
  if failed then
    local text = network.statusText()
    kit.text("caption", s, text, bx, y, "danger", "left", leftW)
    y = y + kit.wrapHeight("caption", s, text, leftW) + gap
  end

  local xs, half = kit.columns(bx, leftW, 2, gap)
  local quick, ranked = find(rows, "QUICK MATCH"), find(rows, "RANKED")
  if kit.button("online/QUICK MATCH", "QUICK MATCH", xs[1], y, half, big, s, { style = "primary", default = true,
    hint = "Race whoever else is looking, on a track the room picks." }) then quick.activate() return end
  if kit.button("online/RANKED", "RANKED", xs[2], y, half, big, s, { style = "primary",
    hint = "A quick match that counts towards your rating. Needs a driver name." }) then ranked.activate() return end
  y = y + big + gap

  local host = find(rows, "HOST A ROOM")
  if kit.button("online/HOST A ROOM", "HOST A ROOM", bx, y, leftW, bh1, s,
    { hint = "Make a room and send its code to your friends." }) then host.activate() return end
  y = y + bh1 + gap

  local room, join = find(rows, "ROOM CODE"), find(rows, "JOIN A ROOM")
  local typing = ui.editing and ui.editing.field == "room"
  local value = typing and ui.editing.value or network.roomCode
  local joinW = math.max(80 * s, kit.width("label", s, "JOIN") + 40 * s)
  kit.textField("online/ROOM CODE", value, typing, bx, y, leftW - joinW - gap, bh1, s, room.activate,
    { placeholder = "ROOM CODE", hint = "Type the code a friend sent you." })
  if kit.button("online/JOIN A ROOM", "JOIN", bx + leftW - joinW, y, joinW, bh1, s, { disabled = join.disabled }) then
    join.activate()
    return
  end
  y = y + bh1 + gap

  local rankings, profile = find(rows, "RANKINGS"), find(rows, "PROFILE")
  local driver = account.driver()
  if kit.button("online/RANKINGS", "RANKINGS", xs[1], y, half, bh1, s) then rankings.activate() return end
  if kit.button("online/PROFILE", driver and driver.name or "PROFILE", xs[2], y, half, bh1, s,
    { icon = "edit", hint = "Your name online, and your recovery code." }) then profile.activate() return end

  -- The car you'll bring.
  local car = find(rows, "CAR")
  local spec, color = menu.driverCar(1)
  local cardH = math.min(bh * 0.5, 110 * s)
  kit.panel(rx, by, rw, cardH, s)
  local got = kit.carousel("online/car", #car.values, car.index(), rx, by, rw, cardH, s, function(i, x, cy, cw, ch)
    local shown = garage.byId(car.values[i])
    common.carCard(shown, shown == spec and color or shown.color, x, cy, cw, ch, s, { stats = false })
  end, { dots = false })
  if got then car.pick(got) end
  local rest = {}
  for _, label in ipairs({ "PAINT", "HANDLING", "GEARBOX" }) do rest[#rest + 1] = find(rows, label) end
  common.rows("online", rest, rx, by + cardH + gap, rw, bh - cardH - gap, s)

  -- L1/R1 (Shift, Tab) between the ways in, the car and its rows: the car's
  -- carousel keeps left and right, so the arrows alone can't cross it.
  local ways = { "online/QUICK MATCH", "online/RANKED", "online/HOST A ROOM", "online/ROOM CODE" }
  if not join.disabled then ways[#ways + 1] = "online/JOIN A ROOM" end
  ways[#ways + 1], ways[#ways + 2] = "online/RANKINGS", "online/PROFILE"
  local rowIds = {}
  for _, row in ipairs(rest) do
    if not row.disabled then rowIds[#rowIds + 1] = common.rowId("online", row) end
  end
  setup.jumpIslands("online", { { rows = ways }, "online/car", #rowIds > 0 and { rows = rowIds } or nil })
end

-- Who's in the room and what they're racing for.
local function drawLobby(menu, x, y, w, h, s)
  local setupNow, match = network.setup, network.match
  local rowH = math.max(theme.target(s, 16), theme.textSize("label", s) + theme.textSize("caption", s) + 8 * s)
  local title = setupNow and setupNow.title or network.matchTitle()
  local ch = math.min(h, theme.textSize("title", s) + theme.textSize("caption", s) + 30 * s
    + rowH * network.MAX_PLAYERS)
  local ix, iy, iw = kit.card(x, y, w, ch, s, title or "GETTING THE RACE...")
  local laps, time = setupNow and setupNow.laps or match and match.laps, setupNow and setupNow.time or match and match.time
  local elimination = setupNow and setupNow.mode == "elimination"
  if laps then
    -- ELIMINATION's laps are the cars less one, whatever the setup says.
    laps = elimination and "LAST CAR OUT EVERY LAP" or laps == 1 and "1 LAP" or laps .. " LAPS"
    kit.text("caption", s, laps .. "  .  " .. (menu.TIME_NAMES[time] or "DAY"), ix, iy - 6 * s, "text")
  end
  if match then
    kit.text("caption", s, network.isRanked() and "RANKED" or "QUICK MATCH", ix, iy - 6 * s, "danger", "right", iw)
  elseif elimination then
    kit.text("caption", s, "ELIMINATION", ix, iy - 6 * s, "danger", "right", iw)
  end
  local drivers = network.peerList()
  local me = network.me
  -- Until the server gives a seat, the room's drivers are all there is to show.
  if network.slot then
    table.insert(drivers, { slot = network.slot, car = me.car, paint = me.paint, have = network.def ~= nil, you = true,
      handling = me.handling, gearbox = me.gearbox })
  end
  table.sort(drivers, function(a, b) return a.slot < b.slot end)
  local ry = iy + theme.textSize("caption", s) + 4 * s
  for _, driver in ipairs(drivers) do
    local spec = driver.car and garage.byId(driver.car)
    if spec then
      local paint = menu.PAINTS[driver.paint or 1]
      love.graphics.setColor(paint and paint.color or spec.color)
      love.graphics.rectangle("fill", ix, ry + 3 * s, 4 * s, rowH - 6 * s)
    end
    kit.text("label", s, network.nameOf(driver.slot) .. "  " .. (spec and spec.name or "..."), ix + 10 * s, ry + 2 * s,
      driver.you and "accent" or "text")
    if driver.car then
      kit.text("caption", s, menu.setupText(driver.handling, driver.gearbox) or "ARCADE", ix + 10 * s,
        ry + 4 * s + theme.textSize("label", s), "dim")
    end
    local hostSlot = not match and driver.slot == network.leader
    local tag = driver.you and "YOU" or (hostSlot and "HOST") or (not driver.have and "GETTING TRACK") or ""
    kit.text("caption", s, tag, ix, ry + 2 * s, "dim", "right", iw)
    ry = ry + rowH
  end
end

-- In a room or a queue.
local function drawBusy(menu, rows, w, h, s)
  local bx, by, bw, bh = common.frame("online", w, h, s, { title = network.roomCode ~= "" and not network.isMatch()
    and ("ROOM " .. network.roomCode) or "ONLINE", help = true })
  local lx, lw, px, pw = common.split(bx, bw, s, 0.48)
  local status = network.statusText()
  local statusH = status ~= "" and (kit.wrapHeight("body", s, status, lw) + theme.gap("md", s)) or 0
  local focused = common.rows("online", rows, lx, by, lw, bh - statusH, s)
  if status ~= "" then
    kit.text("body", s, status, lx, by + bh - statusH + theme.gap("sm", s), network.status == "error" and "danger"
      or "accent", "left", lw)
  end
  if not px then return end
  if focused and focused.label == "TRACK" and network.myPick then
    for _, entry in ipairs(require("src.tracks.catalog").builtin()) do
      if entry.name == network.myPick then
        local data = menu.cachedTrack(entry)
        kit.panel(px, by, pw, bh, s)
        common.trackCard(px, by, pw, bh, s, entry.title, function(cx, cy, size)
          common.trackOutline(data.track, data.line, cx, cy, size)
        end, { { "YOUR PICK", nil } })
        return
      end
    end
  end
  drawLobby(menu, px, by, pw, bh, s)
end

function M.draw(menu, w, h, s)
  local busy = network.status ~= "idle" and network.status ~= "error"
  if not busy and not settings.seenOnlineNotes and not M.notes then M.openNotes() end
  local rows = menu.rows("online")
  if busy and menu.lobbyPanel == "car" then
    setup.drawPicker(menu, w, h, s, { id = "lobbycar", title = "CHANGE CAR", rows = rows, track = false, go = "DONE" })
    return
  elseif busy and menu.lobbyPanel == "track" then
    setup.drawPicker(menu, w, h, s, { id = "lobbytrack", title = "CHANGE TRACK", rows = rows, car = false, go = "DONE" })
    return
  end
  if M.notes then ui.block() end
  if busy then drawBusy(menu, rows, w, h, s) else drawIdle(menu, rows, w, h, s) end
  if M.notes then
    ui.unblock()
    drawNotes(menu, w, h, s)
  end
end

-- Back: closes the notes or a lobby panel first.
function M.back(menu)
  if M.notes then
    M.closeNotes()
    return true
  end
  if menu.lobbyPanel then
    menu.lobbyPanel = nil
    ui.newScreen()
    return true
  end
  return false
end

return M
