-- Design tokens: the one place a colour, a text size or a gap is decided. Screens
-- and the kit ask for a role ("body", "surface", "md") and never pick numbers.
--
-- Sizes are in the layout unit s (see ui.scale): 1 at 640x360, 2 at 1280x720, 1.5
-- on most phones. On a phone some roles also have a floor in real units, which
-- LÖVE 12 gives in dp on Android and pt on iOS, so a finger and an eye get what
-- the platforms ask for whatever the scale works out to.
local colors = require("src.colors")

local theme = {}

-- Colour roles ---------------------------------------------------------------

local function rgb(r, g, b) return { r, g, b } end

theme.color = {
  bg = colors.asphaltDeep,                 -- behind everything the menus draw
  surface = rgb(0.122, 0.129, 0.145),      -- cards, sheets, bars
  raised = rgb(0.18, 0.188, 0.208),        -- buttons and controls on a surface
  raisedHi = rgb(0.24, 0.25, 0.275),       -- a raised thing under a mouse
  line = rgb(0.30, 0.31, 0.335),           -- outlines, dividers, empty gauge steps
  text = colors.paint,
  dim = colors.muted,                      -- secondary text
  faint = rgb(0.40, 0.41, 0.43),           -- disabled
  accent = colors.marshal,                 -- what's chosen or focused
  onAccent = colors.asphaltDeep,           -- text on accent
  danger = colors.kerb,                    -- errors, clashes, the kerb stripe
  good = colors.sectorGreen,
  record = colors.sectorPurple,            -- personal bests, as on a timing screen
}

-- How see-through a role is drawn over the live race behind the menus.
theme.alpha = { surface = 0.92, card = 0.86, scrim = 0.62, bar = 0.95 }

-- Sets the colour of a role, or of a colour table, with an optional alpha.
function theme.set(c, a)
  if type(c) == "string" then c = theme.color[c] end
  love.graphics.setColor(c[1], c[2], c[3], a or c[4] or 1)
end

-- Type -------------------------------------------------------------------------
-- Press Start 2P is the game's voice: the logo, titles and big numbers. Barlow
-- Semi Condensed reads at small sizes on a phone, so it carries everything else.

theme.FACES = {
  pixel = "assets/fonts/PressStart2P.ttf",
  medium = "assets/fonts/BarlowSemiCondensed-Medium.ttf",
  bold = "assets/fonts/BarlowSemiCondensed-SemiBold.ttf",
}

-- size: in s. min: the smallest it goes on a phone, in dp/pt.
theme.type = {
  display = { face = "pixel", size = 16, min = 24 },  -- the logo, two thirds of the header
  title = { face = "pixel", size = 8, min = 12 },     -- screen and card titles
  number = { face = "pixel", size = 10, min = 14 },   -- times, positions, counts
  small = { face = "pixel", size = 6, min = 9 },      -- pixel print in tight spots
  heading = { face = "bold", size = 12, min = 18 },   -- tile and section names
  label = { face = "bold", size = 10, min = 15 },     -- buttons, rows, tabs
  body = { face = "medium", size = 9, min = 14 },     -- sentences
  caption = { face = "medium", size = 8, min = 12 },  -- hints, small print
}

-- Phones get the floors. Read from ui.mobile each time, so a test can flip it.
local function mobile() return require("src.ui").mobile end
theme.isMobile = mobile

function theme.textSize(role, s)
  local t = theme.type[role] or theme.type.body
  local size = t.size * s
  if mobile() then size = math.max(size, t.min) end
  return math.floor(size + 0.5)
end

-- Space -------------------------------------------------------------------------

theme.space = { xs = 2, sm = 4, md = 8, lg = 12, xl = 16, xxl = 24 }

function theme.gap(name, s)
  return (theme.space[name] or name) * s
end

-- Anything a finger presses is at least this tall and wide on a phone: Apple's 44
-- pt. Android asks for 48 dp, which at the A04's density is a hair over 44 units.
theme.TOUCH = 44

-- A control's height: base in s, raised to a finger's size on a phone.
function theme.target(s, base)
  local h = (base or 18) * s
  if mobile() then h = math.max(h, theme.TOUCH) end
  return math.floor(h + 0.5)
end

-- The heights the kit is built from.
function theme.rowH(s) return theme.target(s, 20) end      -- a row of a list or a setting
function theme.buttonH(s) return theme.target(s, 20) end
-- The bar across a screen's top: a button's height and the kerb under it.
function theme.headerH(s) return theme.target(s, 24) + 2 * s end
function theme.tabH(s) return theme.target(s, 18) end

-- Edges -------------------------------------------------------------------------

theme.LINE = 1          -- outline width, in s
theme.FOCUS = 2         -- the focus outline, in s
theme.CUT = 4           -- the clipped corner on cards and buttons, in s

return theme
