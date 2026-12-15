-- SYSTEM > LOOK (next/lua/core/menu/look.lua) with a stand-in window: what the keys and
-- encoders change. run by next/tests/run.sh in a patched copy of norns:
--   cd build-new/norns && lua5.3 <this file>
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path
util = require 'util'

local fails = 0
local function expect(what, got, want)
  if got ~= want then
    fails = fails + 1
    print(string.format("FAIL %s: got %s, want %s", what, tostring(got), tostring(want)))
  end
end

-- the window: its look, as _norns.window_look gives and takes it
local window = {term = false, palette = "green", glow = true}
_norns = {
  window_look = function(term, palette, glow)
    if term ~= nil then window = {term = term, palette = palette, glow = glow} end
    return window.term, window.palette, window.glow
  end,
}
local page_now, drawn = nil, {}
_menu = {set_page = function(p) page_now = p end, redraw = function() end}
screen = {
  clear = function() drawn = {} end, level = function() end, move = function() end,
  text = function(s) table.insert(drawn, s) end, text_right = function(s) table.insert(drawn, s) end,
  update = function() end,
}

local look = require 'core/menu/look'
_menu.redraw = look.redraw

look.redraw()
expect("shows NORNS", drawn[2], "NORNS")

look.key(3, 1)                       -- K3 on LOOK: TERM
expect("K3: TERM", window.term, true)
look.key(3, 0)                       -- letting go does nothing
expect("K3 up", window.term, true)

look.enc(2, 1)                       -- E2: PALETTE
look.enc(3, 1)
expect("E3 up: amber", window.palette, "amber")
look.enc(3, 1)
look.enc(3, 1)
expect("round the palettes", window.palette, "green")
look.enc(3, -1)
expect("E3 down: modern", window.palette, "modern")

look.enc(2, 5)                       -- past the end: GLOW
look.key(3, 1)
expect("K3 on GLOW: off", window.glow, false)
look.redraw()
expect("shows off", drawn[6], "off")
expect("the others unchanged", window.term and window.palette == "modern", true)

look.enc(2, -9)                      -- back to LOOK
look.enc(3, -1)
expect("E3 on LOOK: NORNS", window.term, false)

look.key(2, 1)                       -- K2: back to SYSTEM
expect("K2: SYSTEM", page_now, "SYSTEM")

-- with no window (norns without Zyxdrasil's window) the page says so and changes nothing
_norns.window_look = nil
look.key(3, 1)
look.redraw()
expect("no window", drawn[#drawn], "only with the window")

if fails == 0 then print("look menu: ok") else print("look menu: " .. fails .. " failed"); os.exit(1) end
