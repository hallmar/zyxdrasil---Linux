-- scenarios for SYSTEM > LOOK (lua/core/menu/look.lua) and its place in SYSTEM. run from
-- the repo root:
--   <lua 5.3> linux/tests/look_menu_test.lua
-- the window is a stub that keeps the look as _norns.window_look would
package.path = "lua/?.lua;" .. package.path
util = {clamp = function(x, lo, hi) return math.max(lo, math.min(hi, x)) end}
package.loaded['util'] = util
norns = {none = function() end}
local fails = 0
local function check(cond, ...)
  if not cond then fails = fails + 1; print("FAIL", ...) end
end

-- the window: the look, and what was asked of it
local win = {term = false, palette = "green", glow = true, sets = 0}
_norns = {
  window_look = function(...)
    if select("#", ...) > 0 then
      assert(select("#", ...) == 3, "window_look takes three values")
      local term, palette, glow = ...
      assert(palette == "green" or palette == "amber" or palette == "modern", "palette " .. tostring(palette))
      win.term, win.palette, win.glow = term, palette, glow
      win.sets = win.sets + 1
    end
    return win.term, win.palette, win.glow
  end,
}
local page, drawn = nil, {}
_menu = {set_page = function(p) page = p end, redraw = function() end}
screen = {
  clear = function() drawn = {} end, level = function() end, move = function() end,
  text = function(s) table.insert(drawn, s) end, text_right = function(s) table.insert(drawn, s) end,
  update = function() end,
}
local function shown(s)
  for _, t in ipairs(drawn) do if t == s then return true end end
  return false
end

local m = require 'core/menu/look'
m.redraw()
check(shown("LOOK") and shown("NORNS") and shown("green") and shown("on"), "first page", table.concat(drawn, "|"))

-- LOOK: E3 and K3 switch NORNS / TERM
m.enc(3, 1)
check(win.term == true, "E3 on LOOK: TERM")
m.key(3, 1)
check(win.term == false, "K3 on LOOK: NORNS again")
m.key(3, 0)
check(win.sets == 2, "a key release changes nothing", win.sets)
m.enc(3, -1)
check(win.term == true, "E3 back: TERM")

-- PALETTE: round in both directions
m.enc(2, 1)
check(m.pos == 2, "E2: PALETTE row", m.pos)
m.enc(3, 1)
check(win.palette == "amber", "green -> amber", win.palette)
m.enc(3, 1)
check(win.palette == "modern", "amber -> modern", win.palette)
m.enc(3, 1)
check(win.palette == "green", "modern -> green", win.palette)
m.enc(3, -1)
check(win.palette == "modern", "green <- modern", win.palette)
check(win.term == true, "the palette leaves TERM on")

-- GLOW: off and on, the rest left as it is
m.enc(2, 1)
m.enc(3, 1)
check(win.glow == false and win.term == true and win.palette == "modern", "GLOW off alone")
m.key(3, 1)
check(win.glow == true, "K3 on GLOW: on again")
m.enc(3, -1)
check(win.glow == false, "E3 back: off")
m.enc(2, 5)
check(m.pos == 3, "E2 stops at the last row", m.pos)
m.redraw()
check(shown("TERM") and shown("modern") and shown("off"), "page shows the look", table.concat(drawn, "|"))

-- what the window changed (its switch, F12) is what the page shows
win.term, win.palette = false, "amber"
m.redraw()
check(shown("NORNS") and shown("amber"), "page follows the window", table.concat(drawn, "|"))

-- K2: back to SYSTEM
m.key(2, 1)
check(page == "SYSTEM", "K2 goes to SYSTEM", page)

-- not in a window (no _norns.window_look): the page says so and changes nothing
_norns.window_look = nil
m.enc(3, 1)
m.redraw()
check(shown("only in the window"), "no window", table.concat(drawn, "|"))

-- SYSTEM lists LOOK on a computer, and its page name is the one menu.lua registers
local getenv = os.getenv
os.getenv = function(k) if k == "NORNS_PLATFORM" then return "linux" end return getenv(k) end
package.loaded['core/menu/system'] = nil
local system = require 'core/menu/system'
os.getenv = getenv
local found = false
for i, p in ipairs(system.pages) do
  if p == "LOOK" then found = system.list[i] == "LOOK >" end
end
check(found, "SYSTEM lists LOOK >")
local menu_src = io.open("lua/core/menu.lua"):read("a")
check(menu_src:find('m%["LOOK"%] = require \'core/menu/look\'') ~= nil, "menu.lua registers LOOK")

print(fails == 0 and "look menu: all scenarios pass" or (fails .. " failures"))
os.exit(fails == 0)
