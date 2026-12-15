-- SYSTEM > AUDIO: the buffer Zyxdrasil asks PipeWire for. The rate is always 48 kHz, as on
-- a norns: norns writes the tape and softcut's files as 48 kHz and counts softcut's seconds
-- at that rate (at 44.1 kHz a tape recording played back fast). PipeWire converts for a
-- sound card at another rate. APPLY keeps the buffer in ~/audio.conf and restarts norns,
-- SuperCollider and the plugin host with it (linux/zyxdrasil.sh reads the file at every
-- start). The last line says what PipeWire runs at now: other programs can ask for a
-- smaller buffer, and PipeWire then gives the smallest one asked for.
--   E2 a line, E3 its value, K3 on APPLY applies, K2 back

local util = require 'util'

local CONF = (os.getenv("HOME") or ".") .. "/audio.conf"
local RATE = 48000
local BUFFERS = {64, 128, 256, 512, 1024}
local LINES = {"RATE", "BUFFER", "APPLY"}

local m = {line = 2, buffer = 3, now = "", restarting = false}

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

-- RATE is shown, not chosen: E2 moves between BUFFER and APPLY
m.enc = function(n, d)
  if m.restarting then return end
  if n == 2 then
    m.line = util.clamp(m.line + d, 2, #LINES)
  elseif n == 3 and m.line == 2 then
    m.buffer = util.clamp(m.buffer + d, 1, #BUFFERS)
  end
  _menu.redraw()
end

local function value(n)
  if n == 1 then return tostring(RATE) end
  if n == 2 then
    local ms = BUFFERS[m.buffer] / RATE * 1000
    return string.format("%d  %.1f ms", BUFFERS[m.buffer], ms)
  end
  return ""
end

m.redraw = function()
  screen.clear()
  for i, name in ipairs(LINES) do
    screen.level(i == m.line and 15 or (i == 1 and 2 or 4))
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
