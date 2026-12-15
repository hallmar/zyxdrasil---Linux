-- SYSTEM > AUDIO: the sample rate and buffer Zyxdrasil asks PipeWire for. APPLY keeps them
-- in ~/audio.conf and restarts norns, SuperCollider and the plugin host with them
-- (linux/zyxdrasil.sh reads the file at every start). The last line says what PipeWire
-- runs at now: other programs can ask for a smaller buffer, and PipeWire then gives the
-- smallest one asked for.
--   E2 a line, E3 its value, K3 on APPLY applies, K2 back

local util = require 'util'

local CONF = (os.getenv("HOME") or ".") .. "/audio.conf"
local RATES = {44100, 48000, 88200, 96000}
local BUFFERS = {64, 128, 256, 512, 1024}
local LINES = {"RATE", "BUFFER", "APPLY"}

local m = {line = 1, rate = 2, buffer = 3, now = "", restarting = false}

local function find(list, value, default)
  for i, v in ipairs(list) do
    if v == value then return i end
  end
  return default
end

-- audio.conf: rate=<Hz> and period=<frames>, one per line
local function read_conf()
  local rate, buffer = 48000, 256
  local f = io.open(CONF)
  if f then
    for line in f:lines() do
      local key, value = line:match("^(%a+)=(%d+)$")
      if key == "rate" then rate = tonumber(value) end
      if key == "period" then buffer = tonumber(value) end
    end
    f:close()
  end
  m.rate = find(RATES, rate, 2)
  m.buffer = find(BUFFERS, buffer, 3)
end

local function write_conf()
  local out = io.open(CONF, "w")
  if out == nil then return false end
  out:write("rate=", RATES[m.rate], "\n", "period=", BUFFERS[m.buffer], "\n")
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

m.init = function()
  read_conf()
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

m.enc = function(n, d)
  if m.restarting then return end
  if n == 2 then
    m.line = util.clamp(m.line + d, 1, #LINES)
  elseif n == 3 and m.line == 1 then
    m.rate = util.clamp(m.rate + d, 1, #RATES)
  elseif n == 3 and m.line == 2 then
    m.buffer = util.clamp(m.buffer + d, 1, #BUFFERS)
  end
  _menu.redraw()
end

local function value(n)
  if n == 1 then return tostring(RATES[m.rate]) end
  if n == 2 then
    local ms = BUFFERS[m.buffer] / RATES[m.rate] * 1000
    return string.format("%d  %.1f ms", BUFFERS[m.buffer], ms)
  end
  return ""
end

m.redraw = function()
  screen.clear()
  for i, name in ipairs(LINES) do
    screen.level(i == m.line and 15 or 4)
    screen.move(0, 10 + 10 * i)
    screen.text(name)
    screen.move(127, 10 + 10 * i)
    screen.text_right(value(i))
  end
  screen.level(2)
  screen.move(0, 62)
  screen.text(m.restarting and "restarting..." or m.now)
  screen.update()
end

return m
