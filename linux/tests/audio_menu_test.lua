-- SYSTEM > AUDIO (lua/core/menu/audio_rate.lua): MIC's device and inputs, what it reads and
-- writes in ~/audio.conf, and that APPLY restarts. run by linux/tests/run.sh in a patched copy of norns:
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
local devices = {
  {name = "Headset", inputs = 1, default = true},
  {name = "Digitone", inputs = 2, default = false},
  {name = "Interface 8 with a long name", inputs = 5, default = false},
}
local routed = {}
_norns = {
  audio_now = function() return 48000, 1024 end,
  restart = function() restarted = restarted + 1 end,
  audio_devices = function() return devices end,
  audio_device = function(name, pair) routed = {name, pair} end,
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

local audio = require 'core/zyxdrasil_audio'
local page = require 'core/menu/audio_rate'
-- the lines: MIC, INPUTS, RATE, BUFFER, APPLY, each its name then its value; then the last
local MIC, INPUTS, RATE, BUFFER, LAST = 2, 4, 6, 8, 11

-- no audio.conf, no device kept: the default input, 48000 and 256, on MIC
page.init()
page.redraw()
expect("mic", drawn[MIC], "default")
expect("inputs: the default's one", drawn[INPUTS], "1")
expect("rate", drawn[RATE], "48000")
expect("buffer", drawn[BUFFER], "256  5.3 ms")
expect("on MIC: the default's name", drawn[LAST], "default: Headset")

-- MIC: E3 through the devices, at once and kept. the default input is there by its own
-- name too: MIC then stays on that device when the desktop's default changes
page.enc(3, 1)
page.redraw()
expect("mic: the default by its name", drawn[MIC], "Headset")
expect("mic: the default by its name, said", drawn[LAST], "Headset")
page.enc(3, 1)
page.redraw()
expect("mic: Digitone", drawn[MIC], "Digitone")
expect("mic: Digitone routed", routed[1], "Digitone")
expect("mic: Digitone's inputs", drawn[INPUTS], "1-2")
expect("mic: Digitone kept", io.open(home .. "/.norns-input-device"):read("a"), "Digitone\n0\n")
page.enc(3, 1)
page.redraw()
expect("mic: a long name, clipped", drawn[MIC], "Interface 8 with a..")
expect("mic: its whole name below", drawn[LAST], "Interface 8 with a long name")
page.enc(3, 5)
page.redraw()
expect("mic: the last stays", drawn[MIC], "Interface 8 with a..")

-- INPUTS: its pairs, the last of five on its own; past the end stays
page.enc(2, 1)
page.enc(3, 1)
page.redraw()
expect("inputs 3-4", drawn[INPUTS], "3-4")
expect("inputs 3-4 routed", routed[2], 1)
page.enc(3, 5)
page.redraw()
expect("input 5", drawn[INPUTS], "5")
expect("input 5 kept", io.open(home .. "/.norns-input-device"):read("a"), "Interface 8 with a long name\n2\n")

-- another device: its first pair again
page.enc(2, -1)
page.enc(3, -1)
page.redraw()
expect("back to Digitone", drawn[MIC], "Digitone")
expect("its first pair", drawn[INPUTS], "1-2")
expect("its first pair routed", routed[2], 0)

-- unplugged: still chosen, said so, no inputs to pick
devices = {{name = "Headset", inputs = 1, default = true}}
page.init()
page.redraw()
expect("unplugged: still chosen", drawn[MIC], "Digitone")
expect("unplugged: no inputs", drawn[INPUTS], "-")
expect("unplugged: said", drawn[LAST], "not plugged in")
page.enc(2, 1)
page.enc(3, 1)
expect("unplugged: no pair", audio.device.pair, 0)
page.enc(2, -1)

-- back to the default: nothing kept
page.enc(3, -9)
page.redraw()
expect("default again", drawn[MIC], "default")
expect("default: nothing kept", io.open(home .. "/.norns-input-device"), nil)
expect("default routed", routed[1], "")
devices = {
  {name = "Headset", inputs = 1, default = true},
  {name = "Digitone", inputs = 2, default = false},
}

-- E2 can't reach RATE; E3 on BUFFER, past its end
page.enc(2, 2)
page.redraw()
expect("E2 past RATE: BUFFER's last line", drawn[LAST], "now: 48000 Hz, buffer 1024")
page.enc(3, -9)
page.redraw()
expect("rate stays", drawn[RATE], "48000")
expect("buffer down to its least", drawn[BUFFER], "64  1.3 ms")
page.key(3, 1)
expect("K3 not on APPLY: nothing", restarted, 0)
expect("K3 not on APPLY: no file", read(), nil)

-- APPLY: written (the buffer only), restarted, nothing more while restarting
page.enc(2, 5)
page.key(3, 1)
expect("written", read(), "period=64\n")
expect("restarted", restarted, 1)
page.key(3, 1)
page.enc(3, 1)
expect("once", restarted, 1)
page.redraw()
expect("restarting", drawn[#drawn], "restarting...")

-- read back; a rate from before is left out, a buffer it doesn't offer is the default
page.init()
page.redraw()
expect("read: buffer", drawn[BUFFER], "64  1.3 ms")
local f = io.open(conf, "w")
f:write("rate=44100\nperiod=1024\nnoise\n")
f:close()
page.init()
page.redraw()
expect("old rate: still 48000", drawn[RATE], "48000")
expect("buffer read", drawn[BUFFER], "1024  21.3 ms")
f = io.open(conf, "w")
f:write("period=100\n")
f:close()
page.init()
page.redraw()
expect("odd buffer: default", drawn[BUFFER], "256  5.3 ms")

page.key(2, 1)
expect("K2: SYSTEM", page_now, "SYSTEM")

os.execute("rm -rf '" .. home .. "'")
if fails == 0 then print("audio page: ok") end
os.exit(fails == 0 and 0 or 1)
