# How to: menus, text and controls

[ARCHITECTURE.md, sections 13 and 14](../../ARCHITECTURE.md#13-input-touch-and-vibration) have
the details. A setting, a control and a HUD readout are in [recipes](recipes.md).

| File | What it's for |
| --- | --- |
| `src/menu.lua` | Every screen's rows, and which screen is showing |
| `src/menus/` | Drawing the screens. `screens.lua` has the simple ones |
| `src/ui.lua` | Taps, drags, focus for keys and pads |
| `src/ui/kit.lua` | Buttons, cards, rows, tabs, sheets |
| `src/ui/theme.lua` | Colours, text sizes, gaps |
| `src/hud.lua` | What's over the race |
| `src/text/en.lua`, `fr.lua` | Everything the game says |
| `src/input.lua`, `touch.lua`, `wheel.lua` | Keys and pads, touch controls, steering wheels |

## How a menu works

There are no button objects. Every frame, the screen draws every button again, and each says
whether it was pressed:

```lua
if kit.button("tips/ok", t("tips.ok"), x, y, w, h, s) then menu.back() end
```

So a screen is one function that runs 60 times a second. Keep what must last (the page you're
on) in a table outside it, and don't do slow work inside.

`s` is the scale: 1 at 640x360, 2 at 1280x720. Multiply every size by it, or use the theme:
`theme.gap("md", s)`, `theme.rowH(s)`. Never write a colour or a text size as a number.

## A new screen

TIPS, a page of driving tips with a NEXT row.

1. `src/menus/tips.lua`:

   ```lua
   -- TIPS: a few lines on driving, a page at a time.
   local common = require("src.menus.common")
   local kit = require("src.ui.kit")
   local theme = require("src.ui.theme")
   local t = require("src.text")

   local tips = { PAGES = { "drift", "boost", "launch" }, page = 1 }

   function tips.rows()
     return {
       { id = "nextTip", activate = function() tips.page = tips.page % #tips.PAGES + 1 end },
     }
   end

   function tips.draw(menu, w, h, s)
     local bx, by, bw, bh = common.frame("tips", w, h, s, { title = t("tips.title") })
     local cw = math.min(bw, 420 * s)
     local x = bx + (bw - cw) / 2
     local rowH = theme.rowH(s)
     local ch = math.min(bh - rowH - theme.gap("md", s), 150 * s)
     local ix, iy, iw = kit.card(x, by, cw, ch, s)
     kit.text("body", s, t("tips." .. tips.PAGES[tips.page]), ix, iy, "text", "left", iw)
     common.rows("tips", menu.rows("tips"), x, by + ch + theme.gap("md", s), cw, rowH, s)
   end

   return tips
   ```

   `common.frame` draws the header with BACK and gives you the space under it.
2. In `src/menu.lua`, three tables:
   - `SCREENS`: `tips = { rows = function() return require("src.menus.tips").rows() end },`
   - `DRAW`: `tips = function(...) require("src.menus.tips").draw(...) end,`
   - `UP`, where BACK goes: `tips = "settings"`
3. A way in. In the MORE rows: `{ id = "tips", activate = function() menu.go("tips") end },`
4. Text in both languages: `tips = "TIPS", nextTip = "NEXT TIP"` in `row`, and a `tips` group
   with `title`, `drift`, `boost` and `launch`.
5. A scene in `tests/visual.lua`:

   ```lua
   SCENES.tips = function() menu.enter() menu.go("tips") end
   SCENES.phonetips = function() phone() SCENES.tips() end
   ```

6. Add `tips` to the `desktop` list in `bin/text-check`, or it's never checked. Then
   `make text-check ARGS=tips`.
7. Look at both pictures. Then go through it with a finger (`make run-phone`), with the keys
   only, and with a pad.

## Rows

In `src/menu.lua`, a row is a table. The helpers make the usual ones:

| Row | Written as |
| --- | --- |
| On or off | `toggle("music", "music")`: its id, and the setting |
| Pick from a list | `stepper("song", get, set, list, names)` |
| A number | `numberStepper("laps", "laps", 1, 20)` |
| Goes somewhere | `{ id = "credits", activate = function() menu.go("credits") end }` |
| With help under it | `hinted(row, t("hint.music"))` |

Its label is `row.<id>` in the text files, so you never write the words in the code.

## Text and languages

    make text SCENE=pause       # the game, reading en.lua again each time you save

F2 changes language, F3 size. Point at text to see its key. What doesn't fit is boxed in red.

- Words live in `src/text/en.lua`. Reword there, and nothing else needs to change.
- `t("race.isOut", { name = car.name })` fills in `{name}`.
- `{ one = "{n} LAP", many = "{n} LAPS" }` picks by `n`.
- Ask for text as you draw, not when the file loads, or a change of language won't show.
- Every key has to be in both languages with the same blanks. `./bin/love12 . --test text`
  finds missing and unused ones.

**Another language:** copy `en.lua` to, say, `es.lua` and translate it, then add it to
`text.LANGUAGES` and `RULES` in `src/text/init.lua` (how it counts, and says 1ST). Then
`make text-check`. Ask someone who speaks it to play the game: a machine's words fit the boxes
and still sound wrong.

## Touch controls

`touch.layout(sw, sh, own)` in `src/touch.lua` places them, and pressing one presses the action
`touch:<action>`, as if it were a key.

    make run-phone                              # 853x384, the mouse is a finger
    make run-phone SIZE=852x393 SAFE=47,0,47,21 # another phone, with a notch

- A finger needs 44 units (`theme.TOUCH`).
- Thumbs cover the bottom corners. Put nothing there that must be read.
- `./bin/love12 . --test touch` checks no two controls overlap, and scenes like `touchbuttons`,
  `touchpedals` and `phonetouchlayout` show them.
- `layout.buttons[1..5]` keep their order, because `tests/flow.lua` presses them by number. Add
  new ones after.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| A row called `row.tips` | No text for it |
| It's there but the pad skips it | Its id is used twice on the screen, or it's between `ui.block()` and `ui.unblock()` |
| It fires as you scroll | Drawn outside `kit.scroll` |
| "attempt to call a nil value (field 'rows')" on opening | Missing from `SCREENS` |
| Letters missing on screen | The font hasn't got them. The text test says which |
| BACK goes to the main menu | Not in `UP` |
