-- The virtual grid's slot (lua/core/zyxdrasil_grid.lua) with norns' own grid module: grids
-- come and go as norns reports them (_norns.grid.add / remove), and system.state names the
-- slots at the start. run by linux/tests/run.sh in a patched copy of norns:
--   cd build/norns-src && lua5.3 <this file>
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path
tab = require 'tabutil'
util = require 'util'

local fails = 0
local function expect(what, got, want)
  if got ~= want then
    fails = fails + 1
    print(string.format("FAIL %s: got %s, want %s", what, tostring(got), tostring(want)))
  end
end

-- norns' C side: a grid's size
_norns = {grid_rows = function() return 8 end, grid_cols = function() return 16 end}

grid = require 'core/grid'
require 'core/zyxdrasil_grid'

-- every slot back to none, as on a new norns
local function no_names()
  for n = 1, 4 do grid.vports[n].name = "none" end
end

local function slots()
  local names = {}
  for i = 1, 4 do names[i] = grid.vports[i].name end
  return table.concat(names, ", ")
end

-- as startup.lua has it, device names are libmonome's and the serial
local VIRTUAL, USB = "virtual grid m1000001", "monome 128 m1234567"

-- the window's grid alone: slot 1, and back to none when it closes
_norns.grid.add(1, "m1000001", "virtual grid", {})
expect("the virtual grid in slot 1", slots(), VIRTUAL .. ", none, none, none")
expect("slot 1 plays it", grid.vports[1].device and grid.vports[1].device.id, 1)
_norns.grid.remove(1)
expect("its window closed: slot 1 free", slots(), "none, none, none, none")
_norns.grid.add(2, "m1000001", "virtual grid", {})
expect("open again: slot 1 again", slots(), VIRTUAL .. ", none, none, none")

-- a grid on USB plugged in while the window is open: slot 2; the window closes, and it
-- moves to slot 1, where Zyxdrasil looks
_norns.grid.add(3, "m1234567", "monome 128", {})
expect("a USB grid next to it", slots(), VIRTUAL .. ", " .. USB .. ", none, none")
_norns.grid.remove(2)
expect("the window closed: the USB grid to slot 1", slots(), USB .. ", none, none, none")
expect("slot 1 plays the USB grid", grid.vports[1].device and grid.vports[1].device.id, 3)
expect("slot 2 plays nothing", grid.vports[2].device, nil)
_norns.grid.add(6, "m1000001", "virtual grid", {})
expect("the window again: slot 2", slots(), USB .. ", " .. VIRTUAL .. ", none, none")
_norns.grid.remove(6)
expect("and closed: the USB grid stays in 1", slots(), USB .. ", none, none, none")
_norns.grid.remove(3)
expect("a USB grid unplugged keeps its slot", slots(), USB .. ", none, none, none")

-- at the start: system.state named the virtual grid in slot 1, and a USB grid is plugged in
-- (norns gave it a slot first, then the saved names came back)
grid.devices = {}
no_names()
_norns.grid.add(4, "m1234567", "monome 128", {})
grid.vports[1].name = VIRTUAL  -- system.state
grid.vports[2].name = "none"
grid.update_devices()          -- norns.state.resume
expect("saved virtual slot goes to the USB grid", slots(), USB .. ", none, none, none")
expect("and slot 1 plays it", grid.vports[1].device and grid.vports[1].device.id, 4)

-- a slot of a USB grid that isn't plugged in is kept, as norns does
grid.devices = {}
no_names()
grid.vports[1].name = USB
grid.update_devices()
expect("an unplugged USB grid keeps its slot", slots(), USB .. ", none, none, none")
_norns.grid.add(5, "m1000001", "virtual grid", {})
expect("the window's grid then takes slot 2", slots(), USB .. ", " .. VIRTUAL .. ", none, none")

if fails == 0 then print("grid slots: all right") end
os.exit(fails == 0 and 0 or 1)
