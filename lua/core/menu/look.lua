-- SYSTEM > LOOK (computers only, see core/menu/system.lua): the window's look. NORNS (dark
-- and flat) or TERM (a terminal: the screen as phosphor, the controls in a monospace font),
-- and for TERM its palette and glow. it changes at once; the window keeps it for
-- the next start (~/.look). the switch under MUTE and F12 change it too.
-- E2 picks a row, E3 or K3 changes it, K2 goes back.

local util = require 'util'

local PALETTES = {"green", "amber", "modern"}
local ROWS = {"LOOK", "PALETTE", "GLOW"}

local m = {
  pos = 1,
}

local function index_of(list, v)
  for i, x in ipairs(list) do if x == v then return i end end
  return 1
end

-- the look now, from the window
local function get()
  if _norns.window_look == nil then return nil end
  local term, palette, glow = _norns.window_look()
  return {term = term, palette = palette, glow = glow}
end

-- row pos one step on (d: +1 / -1)
local function change(pos, d)
  local l = get()
  if l == nil then return end
  if pos == 1 then
    l.term = not l.term
  elseif pos == 2 then
    local i = index_of(PALETTES, l.palette) + d
    l.palette = PALETTES[(i - 1) % #PALETTES + 1]
  elseif pos == 3 then
    l.glow = not l.glow
  end
  _norns.window_look(l.term, l.palette, l.glow)
end

local function value_text(l, pos)
  if pos == 1 then return l.term and "TERM" or "NORNS"
  elseif pos == 2 then return l.palette
  elseif pos == 3 then return l.glow and "on" or "off" end
end

m.init = norns.none
m.deinit = norns.none

m.key = function(n, z)
  if z ~= 1 then return end
  if n == 2 then
    _menu.set_page("SYSTEM")
  elseif n == 3 then
    change(m.pos, 1)
    _menu.redraw()
  end
end

m.enc = function(n, delta)
  if n == 2 then
    m.pos = util.clamp(m.pos + delta, 1, #ROWS)
  elseif n == 3 and delta ~= 0 then
    change(m.pos, delta > 0 and 1 or -1)
  end
  _menu.redraw()
end

m.redraw = function()
  screen.clear()
  local l = get()
  for i, row in ipairs(ROWS) do
    -- palette and glow are TERM's: dimmer while NORNS is on
    local term_only = i > 1 and l ~= nil and not l.term
    screen.level(i == m.pos and 15 or (term_only and 2 or 4))
    screen.move(0, 10 * i)
    screen.text(row)
    if l ~= nil then
      screen.move(127, 10 * i)
      screen.text_right(value_text(l, i))
    end
  end
  screen.level(2)
  screen.move(0, 62)
  screen.text(l == nil and "only in the window" or "F12, or click NORNS / TERM")
  screen.update()
end

return m
