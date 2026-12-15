-- The virtual grid's and arc's slots (lua/core/zyxdrasil_virtual.lua) with norns' own grid
-- and arc modules: devices come and go as norns reports them (_norns.grid.add / remove,
-- _norns.arc.add / remove), and system.state names the slots at the start. run by linux/tests/run.sh in a patched copy of norns:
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
arc = require 'core/arc'
-- norns.state.resume as state.lua has it: system.state's names, then the slots brought up
-- to date (saved() stands for system.state)
local saved = function() end
norns = {state = {resume = function()
  saved()
  grid.update_devices()
  arc.update_devices()
end}}
require 'core/zyxdrasil_virtual'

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

-- the arc: the same rule, by its own name
local function arcs()
  local names = {}
  for i = 1, 4 do names[i] = arc.vports[i].name end
  return table.concat(names, ", ")
end
local VARC, USBARC = "monome arc virtual m1000004", "monome arc m0000123"
_norns.arc.add(1, "m1000004", "monome arc virtual", {})
expect("the virtual arc in slot 1", arcs(), VARC .. ", none, none, none")
_norns.arc.add(2, "m0000123", "monome arc", {})
expect("a USB arc next to it", arcs(), VARC .. ", " .. USBARC .. ", none, none")
_norns.arc.remove(1)
expect("the arc's window closed: the USB arc to slot 1", arcs(), USBARC .. ", none, none, none")
expect("slot 1 plays the USB arc", arc.vports[1].device and arc.vports[1].device.id, 2)
-- a grid's rule leaves the arcs alone, and the other way round
expect("the grids untouched by the arc", slots(), USB .. ", " .. VIRTUAL .. ", none, none")

-- a system.state from the earlier app (a release with virtual devices): its grid
-- "virtual grid m0000001" and arc "monome arc virtual m0000002" in slot 1, nothing plugged in
grid.devices = {}
no_names()
grid.vports[1].name = "virtual grid m0000001"
grid.update_devices()
expect("an old virtual grid's slot freed", slots(), "none, none, none, none")
arc.devices = {}
for n = 1, 4 do arc.vports[n].name = "none" end
arc.vports[1].name = "monome arc virtual m0000002"
arc.update_devices()
expect("an old virtual arc's slot freed", arcs(), "none, none, none, none")

-- the window's grid opened before system.state is read (named "none" in slot 1): norns
-- gives it slot 1, the saved names take it away, and it gets slot 1 back
grid.devices = {}
no_names()
_norns.grid.add(7, "m1000001", "virtual grid", {})
saved = function() for n = 1, 4 do grid.vports[n].name = "none" end end
norns.state.resume()
expect("opened early: slot 1 after system.state", slots(), VIRTUAL .. ", none, none, none")
expect("and slot 1 plays it", grid.vports[1].device and grid.vports[1].device.id, 7)
-- the same for a USB grid plugged in at the start, and an arc
grid.devices = {}
no_names()
_norns.grid.add(8, "m1234567", "monome 128", {})
norns.state.resume()
expect("a USB grid found early: slot 1", slots(), USB .. ", none, none, none")
arc.devices = {}
for n = 1, 4 do arc.vports[n].name = "none" end
_norns.arc.add(3, "m0000123", "monome arc", {})
saved = function() for n = 1, 4 do arc.vports[n].name = "none" end end
norns.state.resume()
expect("an arc found early: slot 1", arcs(), USBARC .. ", none, none, none")
-- later, a slot set to none (SYSTEM > DEVICES) stays none
grid.vports[1].name = "none"
grid.update_devices()
expect("a slot set to none later stays none", slots(), "none, none, none, none")
expect("the grid then has no slot", grid.devices[8].port, nil)

-- a grid with no slot is unplugged (patch 20): no error, and it is gone, so the next one of
-- its name plays alone
grid.devices = {}
no_names()
_norns.grid.add(9, "m1000001", "virtual grid", {})
grid.vports[1].name = USB
grid.update_devices()
expect("the virtual grid without a slot", grid.devices[9].port, nil)
local ok, err = pcall(_norns.grid.remove, 9)
expect("unplugged without a slot: no error", ok and "ok" or err, "ok")
expect("and it is gone", grid.devices[9], nil)
_norns.grid.add(10, "m1000001", "virtual grid", {})
expect("opened again: slot 2", slots(), USB .. ", " .. VIRTUAL .. ", none, none")
expect("slot 2 plays the new one", grid.vports[2].device and grid.vports[2].device.id, 10)
arc.devices = {}
for n = 1, 4 do arc.vports[n].name = "monome arc m0000999" end
_norns.arc.add(4, "m1000004", "monome arc virtual", {})
ok, err = pcall(_norns.arc.remove, 4)
expect("an arc unplugged without a slot: no error", ok and "ok" or err, "ok")
expect("and it is gone", arc.devices[4], nil)

if fails == 0 then print("virtual grid and arc slots: all right") end
os.exit(fails == 0 and 0 or 1)
