-- The virtual grid (the window's GRID, src/window/grid_window.h) in norns' grid slots.
--
-- norns keeps a slot's device by name, in system.state, and gives a new grid the first slot
-- with no name. The virtual grid comes and goes with its window, so its name would stay in
-- a slot (slot 1, most often) after the window closed, or after a quit with it open; a grid
-- on USB would then land in a later slot, where Zyxdrasil (slot 1) doesn't look.
--
-- So: a slot that names a virtual grid that isn't there goes to a grid that is: one with no
-- slot (the one norns found first), else one in a later slot (which it leaves); with none,
-- back to "none". This happens whenever norns brings its slots up to date: as grids come
-- and go, and when system.state is read at the start. A slot of a grid on USB that isn't
-- plugged in is kept, as norns does.

local G = {}

G.PREFIX = "virtual grid "  -- norns' name for it: libmonome's name and the serial

function G.is_virtual(name)
  return type(name) == "string" and name:sub(1, #G.PREFIX) == G.PREFIX
end

-- gives the slots of absent virtual grids away (before norns matches slots to devices)
function G.free_slots(ports, devices)
  local here, slotted, waiting = {}, {}, {}
  for i = 1, #ports do slotted[ports[i].name] = true end
  for _, device in pairs(devices) do
    here[device.name] = device
    if not slotted[device.name] then table.insert(waiting, device) end
  end
  table.sort(waiting, function(a, b) return a.id < b.id end)
  for i = 1, #ports do
    local name = ports[i].name
    if G.is_virtual(name) and not here[name] then
      local device = table.remove(waiting, 1)
      for j = i + 1, #ports do
        if device ~= nil then break end
        device = here[ports[j].name]
        if device ~= nil then ports[j].name = "none" end
      end
      ports[i].name = device and device.name or "none"
    end
  end
end

local update = grid.update_devices
grid.update_devices = function()
  G.free_slots(grid.vports, grid.devices)
  update()
end

return G
