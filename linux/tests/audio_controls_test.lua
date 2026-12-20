-- the window's audio controls (lua/core/zyxdrasil_audio.lua) with a stand-in window,
-- norns, params and plugin host: the INPUT switch and what it keeps, the monitor while
-- the input is sys, PLUGIN, OUT and MUTE. run by linux/tests/run.sh in a patched copy of
-- norns:  cd build/norns-src && lua5.3 <this file>
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path

local fails = 0
local function expect(what, got, want)
  if got ~= want then
    fails = fails + 1
    print(string.format("FAIL %s: got %s, want %s", what, tostring(got), tostring(want)))
  end
end

-- a home of its own for the kept files
local home = os.tmpname()
os.remove(home)
os.execute("mkdir -p '" .. home .. "'")
local real_getenv = os.getenv
function os.getenv(key) return key == "HOME" and home or real_getenv(key) end
local function exists(name)
  local f = io.open(home .. "/" .. name)
  local found = f ~= nil
  if found then f:close() end
  return found
end
local function read(name)
  local f = io.open(home .. "/" .. name)
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

util = require 'util'
local hook = require 'core/hook'

-- the window and the C side
local shown, said, routed, sent = {}, {}, {}, {}
local function last(t) return t[#t] end
_norns = {
  audio_input = function(mode) table.insert(routed, mode) return mode end,
  window_audio = function(input, plugin, out, muted)
    table.insert(shown, {input = input, plugin = plugin, out = out, muted = muted})
  end,
  window_message = function(text) table.insert(said, text) end,
  plugin_cmd = function(msg) table.insert(sent, msg) return true end,
}
local page = nil
_menu = {mode = false, set_mode = function(m) _menu.mode = m end,
  set_page = function(p) page = p end, redraw = function() end, m = {}}

-- norns: its mix state, the monitor, and two levels in dB (raw: -60..6 dB over 0..1)
norns = {state = {mix = {output = 0}}}
local monitor_sent = {}
audio = {level_monitor = function(amp) table.insert(monitor_sent, amp) end}
local function raw_of(db) return db == -math.huge and 0 or math.max(0, math.min(1, (db + 60) / 66)) end
local function db_of(raw) return raw <= 0 and -math.huge or raw * 66 - 60 end
local levels = {}
local function level(id, db, action)
  levels[id] = {value = db, action = action}
end
params = {
  lookup = {output_level = 1, monitor_level = 2},
  lookup_param = function(self, id) return levels[id] end,
  get = function(self, id) return levels[id].value end,
  set = function(self, id, db) levels[id].value = db; levels[id].action(db) end,
  get_raw = function(self, id) return raw_of(levels[id].value) end,
  set_raw = function(self, id, raw) self:set(id, db_of(raw)) end,
  delta = function(self, id, d) self:set_raw(id, raw_of(levels[id].value) + d / 100) end,
}
-- as norns' own actions (core/audio.lua)
level("output_level", 0, function(db) norns.state.mix.output = db end)
level("monitor_level", 0, function(db) audio.level_monitor(util.dbamp(db)) end)

local function start()
  package.loaded["core/zyxdrasil_audio"] = nil
  local A = require 'core/zyxdrasil_audio'
  hook.system_post_startup()
  return A
end

-- a first start: the input is off, quietly
local A = start()
expect("first start: off", A.input, "off")
expect("first start: routed off", last(routed), "off")
expect("first start: no message", #said, 0)
expect("first start: shown", last(shown).input, "off")
expect("first start: OUT shown", last(shown).out, raw_of(0))

-- a script load makes norns' levels again: OUT follows the new one
level("output_level", 0, function(db) norns.state.mix.output = db end)
hook.script_post_init()
params:set("output_level", -20)
expect("a new level: shown", last(shown).out, raw_of(-20))
params:set_raw("output_level", raw_of(0))

-- INPUT: mic, kept in .mic-on
_norns.window_control("input", "0")
expect("INPUT: mic", A.input, "mic")
expect("mic: routed", last(routed), "mic")
expect("mic: .mic-on", exists(".mic-on"), true)
expect("mic: no .norns-input", exists(".norns-input"), false)
expect("mic: said", last(said), "input: microphone / interface")

-- sys: kept in .norns-input, .mic-on gone; the monitor held at nothing
_norns.window_control("input", "0")
expect("INPUT: sys", A.input, "sys")
expect("sys: .norns-input", read(".norns-input"), "sys\n")
expect("sys: no .mic-on", exists(".mic-on"), false)
expect("sys: monitor off", last(monitor_sent), 0)
params:set("monitor_level", -6)                 -- turned up on the MIX page meanwhile
expect("sys: monitor still off", last(monitor_sent), 0)
expect("sys: shown", last(shown).input, "sys")

-- no plugin loaded: PLUG is skipped; off gives the monitor back, as asked meanwhile
_norns.window_control("input", "0")
expect("INPUT: off (no plugin)", A.input, "off")
expect("off: monitor back", math.abs(last(monitor_sent) - util.dbamp(-6)) < 1e-9, true)
expect("off: no files", exists(".mic-on") or exists(".norns-input"), false)

-- a plugin is loaded: PLUG after SYS
_norns.plugin_status("1", "Osirus", "0", "1", "")
expect("plugin: shown", last(shown).plugin, true)
_norns.window_control("input", "0")             -- mic
_norns.window_control("input", "0")             -- sys
_norns.window_control("input", "0")             -- plug
expect("INPUT: plug", A.input, "plug")
expect("plug: said", last(said), "input: plugin Osirus")
expect("plug: kept", read(".norns-input"), "plug\n")
expect("plug: monitor back", last(monitor_sent) > 0, true)

-- PLUGIN: its window, or SYSTEM > PLUGIN without a plugin
_norns.window_control("plugin", "0")
expect("PLUGIN: its window", last(sent), "gui")
_norns.plugin_status("1", "Bare", "0", "0", "")
_norns.window_control("plugin", "0")
expect("PLUGIN: no window", last(said), "Bare has no window")
_norns.plugin_status("0", "", "0", "0", "")
_norns.window_control("plugin", "0")
expect("PLUGIN: the menu", _menu.mode, true)
expect("PLUGIN: the page", page, "PLUGIN")
local cmd = _norns.plugin_cmd
_norns.plugin_cmd = nil
_norns.window_control("plugin", "0")
expect("PLUGIN: no host", last(said), "no plugin host")
_norns.plugin_cmd = cmd

-- OUT: set, the wheel, a double click
_norns.window_control("out", "0.5")
expect("OUT: set", math.abs(params:get_raw("output_level") - 0.5) < 1e-9, true)
expect("OUT: shown", math.abs(last(shown).out - 0.5) < 1e-9, true)
_norns.window_control("out_step", "2")
expect("OUT: the wheel", math.abs(params:get_raw("output_level") - 0.52) < 1e-9, true)
_norns.window_control("out_reset", "0")
expect("OUT: 0 dB", params:get("output_level"), 0)

-- MUTE: nothing, and back; the level kept for the next start is the one before
params:set("output_level", -12)
_norns.window_control("mute", "0")
expect("MUTE: silent", params:get("output_level"), -math.huge)
expect("MUTE: shown", last(shown).muted, true)
expect("MUTE: kept level", norns.state.mix.output, -12)
_norns.window_control("mute", "0")
expect("MUTE off: back", params:get("output_level"), -12)
expect("MUTE off: shown", last(shown).muted, false)
_norns.window_control("mute", "0")
_norns.window_control("out_step", "1")          -- turned up while muted: no longer muted
expect("MUTE: turned up", A.muted, false)
expect("MUTE: from silence", params:get("output_level") > -math.huge, true)
params:set("output_level", -3)
_norns.window_control("mute", "0")
norns.state.mix.output = -math.huge             -- as if something saved the silence
hook.system_pre_shutdown()
expect("shutdown while muted: the level before", norns.state.mix.output, -3)
_norns.window_control("mute", "0")

-- the next start: as kept
local f = io.open(home .. "/.mic-on", "w")
f:close()
os.remove(home .. "/.norns-input")
routed, said = {}, {}
A = start()
expect("kept mic", A.input, "mic")
expect("kept mic: routed", last(routed), "mic")
expect("kept: quiet", #said, 0)
os.remove(home .. "/.mic-on")
f = io.open(home .. "/.norns-input", "w")
f:write("system\n\n\n")                         -- as the app before the rebuild kept it
f:close()
A = start()
expect("kept system: sys", A.input, "sys")

-- MIC's device (SYSTEM > AUDIO): kept, given to the router before the input at a start
local devices = {{name = "Headset", inputs = 1, default = true}, {name = "Interface 8", inputs = 5, default = false}}
local device_routed = {}
_norns.audio_devices = function() return devices end
_norns.audio_device = function(name, pair)
  table.insert(device_routed, name .. "/" .. pair)
  table.insert(routed, "device")
end
A.set_device("Interface 8", 1)
expect("device: routed", last(device_routed), "Interface 8/1")
expect("device: kept", read(".norns-input-device"), "Interface 8\n1\n")
_norns.window_control("input", "0")             -- sys: plug skipped, off
_norns.window_control("input", "0")             -- mic
expect("device: mic", A.input, "mic")
expect("device: said with its pair", last(said), "input: Interface 8, 3-4")
A.set_device("Interface 8", 2)
_norns.window_control("input", "0")
_norns.window_control("input", "0")
_norns.window_control("input", "0")
expect("device: the last of five", last(said), "input: Interface 8, 5")
devices = {{name = "Headset", inputs = 1, default = true}}
_norns.window_control("input", "0")
_norns.window_control("input", "0")
_norns.window_control("input", "0")
expect("device: unplugged, said (its inputs not known)", last(said), "input: Interface 8, 5-6 (not plugged in)")
routed, device_routed = {}, {}
A = start()
expect("device: kept at a start", A.device.name .. "/" .. A.device.pair, "Interface 8/2")
expect("device: routed at a start", device_routed[1], "Interface 8/2")
expect("device: before the input", routed[1], "device")
A.set_device("", 0)
expect("device: the default, nothing kept", exists(".norns-input-device"), false)
expect("device: the default, routed", last(device_routed), "/0")
_norns.window_control("input", "0")
_norns.window_control("input", "0")
_norns.window_control("input", "0")
expect("device: the default, said", last(said), "input: microphone / interface")

os.execute("rm -rf '" .. home .. "'")
if fails == 0 then print("audio controls: ok") end
os.exit(fails == 0 and 0 or 1)
