-- SYSTEM > LOOK (lua/core/menu/look.lua) with a stand-in window: what the keys and
-- encoders change. run by linux/tests/run.sh in a patched copy of norns:
--   cd build/norns-src && lua5.3 <this file>
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path
util = require 'util'

local fails = 0
local function expect(what, got, want)
  if got ~= want then
    fails = fails + 1
    print(string.format("FAIL %s: got %s, want %s", what, tostring(got), tostring(want)))
  end
end

-- the window: its colour, as _norns.window_look gives and takes it
local window = "white"
_norns = {
  window_look = function(color)
    if color ~= nil then window = color end
    return window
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
expect("shows COLOR", drawn[1], "COLOR")
expect("shows white", drawn[2], "white")

look.key(3, 1)                       -- K3: the next colour
expect("K3: orange", window, "orange")
look.key(3, 0)                       -- letting go does nothing
expect("K3 up", window, "orange")

look.enc(3, 1)
expect("E3 up: green", window, "green")
look.enc(3, 1)
look.enc(3, 1)
expect("round the colours", window, "white")
look.enc(3, -1)
expect("E3 down: blue", window, "blue")
look.redraw()
expect("shows blue", drawn[2], "blue")

look.enc(2, 1)                       -- E2: one line only, nothing changes
expect("E2: nothing", window, "blue")

look.key(2, 1)                       -- K2: back to SYSTEM
expect("K2: SYSTEM", page_now, "SYSTEM")

-- with no window (norns without Zyxdrasil's window) the page says so and changes nothing
_norns.window_look = nil
look.key(3, 1)
look.redraw()
expect("no window", drawn[#drawn], "only with the window")

if fails == 0 then print("look menu: ok") else print("look menu: " .. fails .. " failed"); os.exit(1) end
