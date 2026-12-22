-- Which language the game is in: the one picked in SETTINGS, or with AUTO the
-- first of the device's that there's a file for, else English. The words are in
-- src/text.
local settings = require("src.settings")
local text = require("src.text")

local language = {}

-- The device's languages, best first, as "fr_FR" or "fr".
local device = {}

function language.apply()
  text.use(text.pick(settings.language, device))
end

-- The browser's language comes later, from the page (src/web.lua).
function language.setDevice(locales)
  device = locales
  language.apply()
end

function language.start()
  -- LÖVE 11, the browser build's, can't say.
  local ask = love.system and love.system.getPreferredLocales
  local ok, locales = pcall(ask or function() return {} end)
  language.setDevice(ok and type(locales) == "table" and locales or {})
end

return language
