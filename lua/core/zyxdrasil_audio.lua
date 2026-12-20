-- Zyxdrasil's audio controls: the INPUT switch, PLUGIN, OUT and MUTE in the window's
-- column (src/window), and what the plugin host says (src/rack/rack_link.cc).
--
-- INPUT: what norns' input hears (src/audio/input_router.h), in turn
--   mic   an input device: the desktop's default input (a microphone, an audio interface),
--         or the one picked in SYSTEM > AUDIO (A.set_device), and two of its inputs
--   sys   every other program's sound. Those programs still play as before, so norns'
--         input monitor is held at nothing meanwhile: they aren't heard twice
--   plug  the CLAP plugin of SYSTEM > PLUGIN (only while one is loaded)
--   off   nothing
-- The choice is kept for the next start: ~/.mic-on for mic (the launcher has norns plug the
-- input in at its start only then), ~/.norns-input for sys and plug. Without either norns
-- starts with the input off, so a laptop's speakers can't howl into its microphone.
-- MIC's device is kept in ~/.norns-input-device (its name, then its pair), not there for
-- the default input's first two.
--
-- OUT is the "output" level of the MIX page; MUTE takes it to nothing and gives it back.
-- While muted, the level kept for the next start is the one from before.

local util = require 'util'
local hook = require 'core/hook'

local A = {
  input = "off",
  -- the plugin, as the host says: loaded, name, gui (its window is open), has_gui, error
  plugin = {loaded = false, name = "", gui = false, has_gui = false, error = ""},
  muted = false,
  -- MIC's device: its name as PipeWire describes it ("" the default input), and its pair
  -- (0 inputs 1-2, 1 inputs 3-4, ...)
  device = {name = "", pair = 0},
}

local home = os.getenv("HOME") or "."
local MIC_ON = home .. "/.mic-on"
local KEPT = home .. "/.norns-input"
local DEVICE = home .. "/.norns-input-device"

local NEXT = {mic = "sys", sys = "plug", plug = "off", off = "mic"}
local SAID = {
  off = "input: off",
  mic = "input: microphone / interface",
  sys = "input: other programs' sound",
}

local OUT = "output_level"
local SILENT = -math.huge
local level_before_mute = nil -- dB
local monitor_level = nil     -- the monitor as asked for (amp), held back while sys
local level_monitor = nil     -- audio.level_monitor itself

-- the window's column as things are
function A.show()
  if not _norns.window_audio then return end
  local out = 1
  if params and params.lookup and params.lookup["output_level"] then
    out = params:get_raw("output_level")
  end
  _norns.window_audio(A.input, A.plugin.loaded, out, A.muted)
end

local function say(text)
  if _norns.window_message then _norns.window_message(text) end
end

-- a file with text in it, or (text nil) no file
local function put(path, text)
  if text == nil then
    os.remove(path)
    return
  end
  local out = io.open(path, "w")
  if out then
    out:write(text)
    out:close()
  end
end

local function keep(mode)
  put(MIC_ON, mode == "mic" and "" or nil)
  put(KEPT, (mode == "sys" or mode == "plug") and mode .. "\n" or nil)
end

-- norns' input monitor: as asked, but nothing while the input is sys
local function monitor_now()
  if level_monitor and monitor_level then
    level_monitor(A.input == "sys" and 0 or monitor_level)
  end
end

-- the input devices there are now (_norns.audio_devices: {{name, inputs, default}, ...}, the
-- default input first); nil when that can't be known
function A.devices()
  return _norns.audio_devices and _norns.audio_devices() or nil
end

-- device (A.device's kind) in devices: the entry, or nil when it isn't plugged in
function A.find_device(devices, device)
  for _, d in ipairs(devices or {}) do
    if (device.name == "" and d.default) or (device.name ~= "" and d.name == device.name) then return d end
  end
  return nil
end

-- the inputs of a pair, as shown: "1-2", "3-4"; "5" for the last of five, "1" for a mono one
function A.pair_name(pair, inputs)
  local first = 2 * pair + 1
  if inputs and first + 1 > inputs then return tostring(first) end
  return first .. "-" .. (first + 1)
end

-- what MIC hears, said: "input: Digitone", "input: Interface 8, 3-4"
local function mic_said()
  local dev = A.device
  local found = A.find_device(A.devices(), dev)
  local name = dev.name == "" and "microphone / interface" or dev.name
  if dev.pair > 0 then name = name .. ", " .. A.pair_name(dev.pair, found and found.inputs) end
  if dev.name ~= "" and A.devices() and not found then return "input: " .. name .. " (not plugged in)" end
  return "input: " .. name
end

-- MIC's device: name ("" the default input) and pair; kept for the next start
function A.set_device(name, pair)
  A.device = {name = name or "", pair = math.max(0, math.floor(pair or 0))}
  if _norns.audio_device then _norns.audio_device(A.device.name, A.device.pair) end
  local default = A.device.name == "" and A.device.pair == 0
  put(DEVICE, (not default) and (A.device.name .. "\n" .. A.device.pair .. "\n") or nil)
end

-- what the input hears: "off", "mic", "sys" or "plug"; quiet: no message
function A.set_input(mode, quiet)
  if NEXT[mode] == nil then mode = "off" end
  if _norns.audio_input then _norns.audio_input(mode) end
  A.input = mode
  keep(mode)
  monitor_now()
  if not quiet then
    if mode == "plug" then
      say(A.plugin.loaded and ("input: plugin " .. A.plugin.name) or "input: plugin (none loaded yet)")
    elseif mode == "mic" then
      say(mic_said())
    else
      say(SAID[mode])
    end
  end
  A.show()
end

-- the INPUT switch: the next one (plug only while a plugin is loaded)
function A.next_input()
  local mode = NEXT[A.input] or "mic"
  if mode == "plug" and not A.plugin.loaded then mode = NEXT[mode] end
  A.set_input(mode)
end

-- PLUGIN: the plugin's own window opens or closes; without a plugin, SYSTEM > PLUGIN
function A.plugin_button()
  if not _norns.plugin_cmd then
    say("no plugin host")
  elseif A.plugin.loaded and A.plugin.has_gui then
    _norns.plugin_cmd("gui")
  elseif A.plugin.loaded then
    say(A.plugin.name .. " has no window")
  else
    _menu.set_mode(true)
    _menu.set_page("PLUGIN")
  end
end

function A.mute()
  if A.muted then
    A.muted = false
    params:set(OUT, level_before_mute or 0)
  else
    level_before_mute = params:get(OUT)
    A.muted = true
    params:set(OUT, SILENT)
  end
  A.show()
end

-- the window's audio controls (src/window/window.h)
_norns.window_control = function(what, value)
  if not (params and params.lookup and params.lookup["output_level"]) then return end
  value = tonumber(value) or 0
  if what == "input" then
    A.next_input()
  elseif what == "plugin" then
    A.plugin_button()
  elseif what == "mute" then
    A.mute()
  elseif what == "out" then
    A.muted = false
    params:set_raw(OUT, value)
  elseif what == "out_step" then
    params:delta(OUT, value)
  elseif what == "out_reset" then
    A.muted = false
    params:set(OUT, 0)
  end
end

-- the plugin host's status (all strings). it comes again when the host starts again
_norns.plugin_status = function(loaded, name, gui, has_gui, error)
  A.plugin = {loaded = loaded == "1", name = name or "", gui = gui == "1", has_gui = has_gui == "1",
    error = error or ""}
  A.show()
  if _menu.mode and _menu.page == "PLUGIN" then _menu.redraw() end
end

-- the host found its plugins again (~/rack/plugins.tsv)
_norns.plugin_list = function()
  local page = _menu.m and _menu.m["PLUGIN"]
  if page and page.refresh then page.refresh() end
end

-- output_level changed (from here, the MIX page, a script): the window follows, and a
-- level turned up while muted is no longer muted
local function output_changed(db)
  if A.muted then
    if db == SILENT then
      norns.state.mix.output = level_before_mute or 0
    else
      A.muted = false
    end
  end
  A.show()
end

-- norns makes its levels again at every script load (core/script.lua): OUT watches the
-- new one's action each time
local function watch_out()
  if not (params and params.lookup and params.lookup[OUT]) then return end
  local out = params:lookup_param(OUT)
  local action = out.action
  out.action = function(x)
    action(x)
    output_changed(x)
  end
  A.show()
end
hook.script_post_init:register("zyxdrasil audio", watch_out)

-- when norns is up: the monitor goes through here, and the input is as it was kept
hook.system_post_startup:register("zyxdrasil audio", function()
  level_monitor = audio.level_monitor
  monitor_level = util.dbamp(norns.state.mix.monitor or 0)
  audio.level_monitor = function(level)
    monitor_level = level
    monitor_now()
  end
  watch_out()

  local d = io.open(DEVICE)
  if d then
    local name, pair = d:read("l"), d:read("l")
    d:close()
    A.set_device(name or "", tonumber(pair) or 0)
  end

  local mode = util.file_exists(MIC_ON) and "mic" or "off"
  local f = io.open(KEPT)
  if f then
    local kept = f:read("l")
    f:close()
    -- "system": the name before the rebuild
    if kept == "system" then kept = "sys" end
    if kept == "sys" or kept == "plug" then mode = kept end
  end
  A.set_input(mode, true)
end)

-- the level kept for the next start is the one before MUTE
hook.system_pre_shutdown:register("zyxdrasil audio", function()
  if A.muted and level_before_mute then norns.state.mix.output = level_before_mute end
end)

return A
