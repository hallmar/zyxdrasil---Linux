-- SYSTEM > LOOK: the colour of Zyxdrasil's window (src/window/look.h): white, orange,
-- green or blue. a change shows at once, and the window keeps it for the next start. F12
-- and the window's COLOR button change it too.
--   E3 or K3 the colour, K2 back

local m = {}

local COLORS = {"white", "orange", "green", "blue"}

-- the window's colour, or nil without the window
local function now()
  if not _norns.window_look then return nil end
  return _norns.window_look()
end

-- one colour on (by: 1 or -1)
local function change(by)
  local color = now()
  if color == nil then return end
  local at = 1
  for i, c in ipairs(COLORS) do
    if c == color then at = i end
  end
  _norns.window_look(COLORS[(at - 1 + by) % #COLORS + 1])
end

m.init = function() end
m.deinit = function() end

m.key = function(n, z)
  if z == 0 then return end
  if n == 2 then
    _menu.set_page("SYSTEM")
  elseif n == 3 then
    change(1)
    _menu.redraw()
  end
end

m.enc = function(n, d)
  if n == 3 and d ~= 0 then
    change(d > 0 and 1 or -1)
  end
  _menu.redraw()
end

m.redraw = function()
  screen.clear()
  local color = now()
  screen.level(15)
  screen.move(0, 10)
  screen.text("COLOR")
  if color ~= nil then
    screen.move(127, 10)
    screen.text_right(color)
  end
  screen.level(2)
  screen.move(0, 62)
  screen.text(color and "also F12, or COLOR" or "only with the window")
  screen.update()
end

return m
