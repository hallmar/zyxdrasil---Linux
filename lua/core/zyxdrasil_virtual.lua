-- The virtual grid and arc (the window's GRID and ARC in a debug build,
-- src/window/debug_build.h) in norns' grid and arc slots.
--
-- norns keeps a slot's device by name, in system.state, and gives a new device the first
-- slot with no name. The virtual ones come and go with their windows, so their names would
-- stay in a slot (slot 1, most often) after the window closed, or after a quit with it
-- open; a grid or arc on USB would then land in a later slot, where Zyxdrasil (slot 1)
-- doesn't look. A release has no virtual devices, but a system.state from a debug build,
-- or from an earlier version of the app (which had them, by the same names), can still
-- name one.
--
-- So: a slot that names a virtual device that isn't there goes to a device that is: one
-- with no slot (the one norns found first), else one in a later slot (which it leaves);
-- with none, back to "none". This happens whenever norns brings its slots up to date: as
-- devices come and go, and when system.state is read at the start. A slot of a device on
-- USB that isn't plugged in is kept, as norns does.
--
-- And at the start: norns gives a device it finds the first slot with no name, but a device
-- found before system.state is read (a USB grid plugged in, the window's grid opened at
-- once) loses that slot when the saved names come back, and stays without one: Zyxdrasil,
-- which plays slot 1, sees nothing. So right after system.state is read, a device left
-- without a slot gets the first slot named "none", as norns would have given it.

local V = {}

-- norns' names for them: libmonome's name and the serial
V.GRID = "virtual grid "
V.ARC = "monome arc virtual "

function V.is_virtual(name, prefix)
  return type(name) == "string" and name:sub(1, #prefix) == prefix
end

-- gives the slots of absent virtual devices away (before norns matches slots to devices)
function V.free_slots(ports, devices, prefix)
  local here, slotted, waiting = {}, {}, {}
  for i = 1, #ports do slotted[ports[i].name] = true end
  for _, device in pairs(devices) do
    here[device.name] = device
    if not slotted[device.name] then table.insert(waiting, device) end
  end
  table.sort(waiting, function(a, b) return a.id < b.id end)
  for i = 1, #ports do
    local name = ports[i].name
    if V.is_virtual(name, prefix) and not here[name] then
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

-- gives each device with no slot the first slot named "none" (lowest id first)
function V.fill_slots(ports, devices)
  local slotted, waiting = {}, {}
  for i = 1, #ports do slotted[ports[i].name] = true end
  for _, device in pairs(devices) do
    if not slotted[device.name] then table.insert(waiting, device) end
  end
  table.sort(waiting, function(a, b) return a.id < b.id end)
  for i = 1, #ports do
    if #waiting == 0 then break end
    if ports[i].name == "none" then ports[i].name = table.remove(waiting, 1).name end
  end
end

-- the kinds whose next update follows system.state being read
local after_resume = {}

local function watch(kind, prefix)
  local update = kind.update_devices
  kind.update_devices = function()
    V.free_slots(kind.vports, kind.devices, prefix)
    if after_resume[kind] then
      after_resume[kind] = nil
      V.fill_slots(kind.vports, kind.devices)
    end
    update()
  end
end

watch(grid, V.GRID)
watch(arc, V.ARC)

-- norns.state.resume reads system.state, then brings the slots up to date
if norns ~= nil and norns.state ~= nil then
  local resume = norns.state.resume
  norns.state.resume = function(...)
    after_resume[grid], after_resume[arc] = true, true
    return resume(...)
  end
end

return V
