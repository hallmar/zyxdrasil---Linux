-- SYSTEM > AUDIO: what INPUT's MIC hears, and the buffer Zyxdrasil asks PipeWire for.
--
-- MIC: the input device, "default" (the desktop's default input) or one by its name (a USB
-- audio interface, a synth with USB audio); INPUTS: which two of its inputs, for a device
-- with more than two. Both apply at once and are kept (core/zyxdrasil_audio.lua). A device
-- that isn't plugged in stays chosen: MIC hears nothing until it is back.
--
-- The rate is always 48 kHz, as on
-- a norns: norns writes the tape and softcut's files as 48 kHz and counts softcut's seconds
-- at that rate (at 44.1 kHz a tape recording played back fast). PipeWire converts for a
-- sound card at another rate. APPLY keeps the buffer in ~/audio.conf and restarts norns,
-- SuperCollider and the plugin host with it (linux/zyxdrasil.sh reads the file at every
-- start). The last line says what PipeWire runs at now: other programs can ask for a
-- smaller buffer, and PipeWire then gives the smallest one asked for.
--   E2 a line, E3 its value, K3 on APPLY applies (the buffer), K2 back

local util = require 'util'
local audio = require 'core/zyxdrasil_audio'

local CONF = (os.getenv("HOME") or ".") .. "/audio.conf"
local RATE = 48000
local BUFFERS = {64, 128, 256, 512, 1024}
local LINES = {"MIC", "INPUTS", "RATE", "BUFFER", "APPLY"}
local CHOOSE = {1, 2, 4, 5} -- the lines E2 goes to (RATE is shown, not chosen)
local FITS = 20             -- characters in a line's value; the last line takes 31

local m = {line = 1, buffer = 3, now = "", restarting = false, devices = nil, choices = {""}}

local function find(list, value, default)
  for i, v in ipairs(list) do
    if v == value then return i end
  end
  return default
end

-- audio.conf: period=<frames> (a rate= line, from before, is left out)
local function read_conf()
  local buffer = 256
  local f = io.open(CONF)
  if f then
    for line in f:lines() do
      local key, value = line:match("^(%a+)=(%d+)$")
      if key == "period" then buffer = tonumber(value) end
    end
    f:close()
  end
  m.buffer = find(BUFFERS, buffer, 3)
end

local function write_conf()
  local out = io.open(CONF, "w")
  if out == nil then return false end
  out:write("period=", BUFFERS[m.buffer], "\n")
  out:close()
  return true
end

-- what PipeWire runs norns at now (src/audio/audio_lua.h)
local function pipewire_now()
  if not _norns.audio_now then return "" end
  local rate, buffer = _norns.audio_now()
  if rate == nil then return "" end
  return "now: " .. rate .. " Hz, buffer " .. buffer
end

-- MIC's choices: the default input, the devices there are, and the chosen one when it
-- isn't plugged in
local function list_devices()
  m.devices = audio.devices()
  m.choices = {""}
  local function add(name)
    for _, c in ipairs(m.choices) do
      if c == name then return end
    end
    table.insert(m.choices, name)
  end
  for _, d in ipairs(m.devices or {}) do
    if d.name ~= "" then add(d.name) end
  end
  if audio.device.name ~= "" then add(audio.device.name) end
end

local function clip(text, n)
  if #text <= n then return text end
  return text:sub(1, n - 2) .. ".."
end

m.init = function()
  read_conf()
  list_devices()
  m.now = pipewire_now()
  m.restarting = false
end

m.deinit = function() end

m.key = function(n, z)
  if m.restarting or z == 0 then return end
  if n == 2 then
    _menu.set_page("SYSTEM")
  elseif n == 3 and LINES[m.line] == "APPLY" and write_conf() then
    m.restarting = true
    _menu.redraw()
    _norns.restart()
  end
end

-- the device chosen, as it is in the graph now (nil: not plugged in)
local function chosen()
  return audio.find_device(m.devices, audio.device)
end

local function next_device(d)
  local at = 1
  for i, c in ipairs(m.choices) do
    if c == audio.device.name then at = i end
  end
  at = util.clamp(at + d, 1, #m.choices)
  if m.choices[at] ~= audio.device.name then audio.set_device(m.choices[at], 0) end
end

local function next_pair(d)
  local dev = chosen()
  if dev == nil then return end
  local pairs_of = math.max(1, math.ceil(dev.inputs / 2))
  local pair = util.clamp(audio.device.pair + d, 0, pairs_of - 1)
  if pair ~= audio.device.pair then audio.set_device(audio.device.name, pair) end
end

m.enc = function(n, d)
  if m.restarting then return end
  if n == 2 then
    local at = 1
    for i, line in ipairs(CHOOSE) do
      if line == m.line then at = i end
    end
    m.line = CHOOSE[util.clamp(at + d, 1, #CHOOSE)]
  elseif n == 3 and LINES[m.line] == "MIC" then
    list_devices() -- one plugged in meanwhile
    next_device(d)
  elseif n == 3 and LINES[m.line] == "INPUTS" then
    list_devices()
    next_pair(d)
  elseif n == 3 and LINES[m.line] == "BUFFER" then
    m.buffer = util.clamp(m.buffer + d, 1, #BUFFERS)
  end
  _menu.redraw()
end

local function value(n)
  local line = LINES[n]
  if line == "MIC" then
    return audio.device.name == "" and "default" or clip(audio.device.name, FITS)
  end
  if line == "INPUTS" then
    local dev = chosen()
    if dev == nil then return "-" end
    return audio.pair_name(audio.device.pair, dev.inputs)
  end
  if line == "RATE" then return tostring(RATE) end
  if line == "BUFFER" then
    local ms = BUFFERS[m.buffer] / RATE * 1000
    return string.format("%d  %.1f ms", BUFFERS[m.buffer], ms)
  end
  return ""
end

-- the last line: on MIC and INPUTS what the device is, else what PipeWire runs at
local function last_line()
  if m.restarting then return "restarting..." end
  if LINES[m.line] ~= "MIC" and LINES[m.line] ~= "INPUTS" then return m.now end
  local dev = chosen()
  if m.devices == nil then return "" end
  if dev == nil then
    return audio.device.name == "" and "no default input" or "not plugged in"
  end
  local name = dev.name ~= "" and dev.name or "?"
  local text = (audio.device.name == "" and "default: " .. name) or name
  return clip(text, 31)
end

m.redraw = function()
  screen.clear()
  for i, name in ipairs(LINES) do
    screen.level(i == m.line and 15 or (name == "RATE" and 2 or 4))
    screen.move(0, 9 + 9 * i)
    screen.text(name)
    screen.move(127, 9 + 9 * i)
    screen.text_right(value(i))
  end
  screen.level(2)
  screen.move(0, 62)
  screen.text(last_line())
  screen.update()
end

return m
