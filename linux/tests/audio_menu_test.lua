-- SYSTEM > AUDIO (lua/core/menu/audio_rate.lua): what it reads and writes in ~/audio.conf, and
-- that APPLY restarts. run by linux/tests/run.sh in a patched copy of norns:
--   cd build/norns-src && lua5.3 <this file>
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path

local fails = 0
local function expect(what, got, want)
  if got ~= want then
    fails = fails + 1
    print(string.format("FAIL %s: got %s, want %s", what, tostring(got), tostring(want)))
  end
end

local home = os.tmpname()
os.remove(home)
os.execute("mkdir -p '" .. home .. "'")
local real_getenv = os.getenv
function os.getenv(key) return key == "HOME" and home or real_getenv(key) end
local conf = home .. "/audio.conf"
local function read()
  local f = io.open(conf)
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

-- PipeWire, as norns' JACK client sees it
local restarted = 0
_norns = {
  audio_now = function() return 48000, 1024 end,
  restart = function() restarted = restarted + 1 end,
}
util = require 'util'
local drawn = {}
screen = {
  clear = function() drawn = {} end, level = function() end, move = function() end,
  text = function(s) table.insert(drawn, s) end, text_right = function(s) table.insert(drawn, s) end,
  update = function() end,
}
local page_now
_menu = {set_page = function(p) page_now = p end, redraw = function() end}

local page = require 'core/menu/audio_rate'

-- no audio.conf: 48000 and 256
page.init()
page.redraw()
expect("rate", drawn[2], "48000")
expect("buffer", drawn[4], "256  5.3 ms")
expect("now", drawn[#drawn], "now: 48000 Hz, buffer 1024")

-- E3 on RATE and BUFFER, past their ends
page.enc(3, 1)
page.enc(2, 1)
page.enc(3, -9)
page.redraw()
expect("rate up", drawn[2], "88200")
expect("buffer down to its least", drawn[4], "64  0.7 ms")
page.key(3, 1)
expect("K3 not on APPLY: nothing", restarted, 0)
expect("K3 not on APPLY: no file", read(), nil)

-- APPLY: written, restarted, nothing more while restarting
page.enc(2, 5)
page.key(3, 1)
expect("written", read(), "rate=88200\nperiod=64\n")
expect("restarted", restarted, 1)
page.key(3, 1)
page.enc(3, 1)
expect("once", restarted, 1)
page.redraw()
expect("restarting", drawn[#drawn], "restarting...")

-- read back; values it doesn't offer are left at their default
page.init()
page.redraw()
expect("read: rate", drawn[2], "88200")
expect("read: buffer", drawn[4], "64  0.7 ms")
local f = io.open(conf, "w")
f:write("rate=22050\nperiod=1024\nnoise\n")
f:close()
page.init()
page.redraw()
expect("odd rate: default", drawn[2], "48000")
expect("buffer read", drawn[4], "1024  21.3 ms")

page.key(2, 1)
expect("K2: SYSTEM", page_now, "SYSTEM")

os.execute("rm -rf '" .. home .. "'")
if fails == 0 then print("audio page: ok") end
os.exit(fails == 0 and 0 or 1)
