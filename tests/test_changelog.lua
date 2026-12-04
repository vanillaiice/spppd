local h = require("tests.harness")
local changelog = require("src.changelog")

h.describe("changelog", function()
  h.it("reads headings, bullets and paragraphs, joining the lines Markdown wraps", function()
    local blocks = changelog.parse(table.concat({
      "# Changelog", "", "## 1.2.0 (2026-01-01)", "", "Intro that runs",
      "on to a second line.", "", "### Cars", "", "- A bullet that runs", "  on, with **bold**, `code`",
      "  and a [link](https://example.com).", "- Another.",
    }, "\n"))
    h.assertEq(#blocks, 5, "five blocks")
    h.assertEq(blocks[1].kind, "version")
    h.assertEq(blocks[1].text, "1.2.0 (2026-01-01)")
    h.assertEq(blocks[2].text, "Intro that runs on to a second line.")
    h.assertEq(blocks[3].kind, "section")
    h.assertEq(blocks[4].kind, "bullet")
    h.assertEq(blocks[4].text, "A bullet that runs on, with bold, code and a link.")
    h.assertEq(blocks[5].text, "Another.")
  end)

  h.it("spells what the font can't draw in ASCII", function()
    h.assertEq(changelog.plain("LÖVE 12 — 90° → done"), "LOVE 12  -  90 deg -> done")
    h.assertEq(changelog.plain("odd ✓ mark"), "odd  mark", "anything else is left out")
  end)

  h.it("the real file reads, in ASCII only, a version first", function()
    local raw = assert(love.filesystem.read("CHANGELOG.md"))
    local blocks = changelog.parse(raw)
    h.assertTrue(#blocks > 50, "plenty of it")
    h.assertEq(blocks[1].kind, "version", "starts with a version")
    for _, b in ipairs(blocks) do
      h.assertTrue(not b.text:find("[\128-\255]"), "ASCII: " .. b.text)
    end
  end)
end)
