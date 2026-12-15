-- SYSTEM > LOOK: how Zyxdrasil's window looks (next/src/window/look.h). NORNS is dark and
-- flat; TERM is a terminal, its screen in a palette, with or without a glow. a change shows
-- at once, and the window keeps it for the next start. F12 and the window's NORNS / TERM
-- switch change it too.
--   E2 a line, E3 or K3 its value, K2 back

local m = {line = 1}

local LINES = {"LOOK", "PALETTE", "GLOW"}
local PALETTES = {"green", "amber", "modern"}

-- the window's look, or nil without the window
local function now()
  if not _norns.window_look then return nil end
  local term, palette, glow = _norns.window_look()
  return {term = term, palette = palette, glow = glow}
end

local function step_palette(name, by)
  local at = 1
  for i, p in ipairs(PALETTES) do
    if p == name then at = i end
  end
  return PALETTES[(at - 1 + by) % #PALETTES + 1]
end

-- the value on line n, one step (by: 1 or -1)
local function change(n, by)
  local look = now()
  if look == nil then return end
  if n == 1 then
    look.term = not look.term
  elseif n == 2 then
    look.palette = step_palette(look.palette, by)
  else
    look.glow = not look.glow
  end
  _norns.window_look(look.term, look.palette, look.glow)
end

local function value(look, n)
  if n == 1 then return look.term and "TERM" or "NORNS" end
  if n == 2 then return look.palette end
  return look.glow and "on" or "off"
end

m.init = function() end
m.deinit = function() end

m.key = function(n, z)
  if z == 0 then return end
  if n == 2 then
    _menu.set_page("SYSTEM")
  elseif n == 3 then
    change(m.line, 1)
    _menu.redraw()
  end
end

m.enc = function(n, d)
  if n == 2 then
    m.line = util.clamp(m.line + d, 1, #LINES)
  elseif n == 3 and d ~= 0 then
    change(m.line, d > 0 and 1 or -1)
  end
  _menu.redraw()
end

m.redraw = function()
  screen.clear()
  local look = now()
  for n, name in ipairs(LINES) do
    -- PALETTE and GLOW are TERM's: dim while NORNS is on
    local dim = look ~= nil and n > 1 and not look.term
    screen.level(n == m.line and 15 or (dim and 2 or 4))
    screen.move(0, 10 * n)
    screen.text(name)
    if look ~= nil then
      screen.move(127, 10 * n)
      screen.text_right(value(look, n))
    end
  end
  screen.level(2)
  screen.move(0, 62)
  screen.text(look and "also F12, or NORNS / TERM" or "only with the window")
  screen.update()
end

return m
