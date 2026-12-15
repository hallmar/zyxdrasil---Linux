-- SYSTEM > PLUGIN (lua/core/menu/plugin.lua) with a stand-in plugin host: the list it
-- shows, loading, the plugin's window, none, and the MIDI slot it hears. run by
-- linux/tests/run.sh in a patched copy of norns:  cd build/norns-src && lua5.3 <this file>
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
os.execute("mkdir -p '" .. home .. "/rack'")
local real_getenv = os.getenv
function os.getenv(key) return key == "HOME" and home or real_getenv(key) end
local function write(name, text)
  local f = io.open(home .. "/" .. name, "w")
  f:write(text)
  f:close()
end

util = require 'util'
norns = {none = function() end}

-- the host: what it was sent
local sent = {}
_norns = {plugin_cmd = function(msg) table.insert(sent, msg) return true end}
local drawn = {}
screen = {
  clear = function() drawn = {} end, level = function() end, move = function() end,
  text = function(s) table.insert(drawn, s) end, update = function() end,
}
local page_now
_menu = {mode = true, page = "PLUGIN", set_page = function(p) page_now = p end, redraw = function() end}
-- norns' MIDI slots: 1 taken, the rest free
local updated = 0
midi = {vports = {}, update_devices = function() updated = updated + 1 end}
for slot = 1, 16 do midi.vports[slot] = {name = "none"} end
midi.vports[1].name = "OP-1"

-- the input switch: only what the page asks of it
local audio_controls = {input = "off", plugin = {loaded = false, name = "", gui = false, has_gui = false, error = ""}}
function audio_controls.set_input(mode) audio_controls.input = mode end
package.loaded["core/zyxdrasil_audio"] = audio_controls

-- what the host found (name, vendor, path, id); one line it can't read
write("rack/plugins.tsv", "Osirus\tThe Usual Suspects\t/u/.clap/Osirus.clap\tcom.tus.osirus\n" ..
  "broken line\n" .. "\tAcme\t/u/.clap/a.clap\tcom.acme.anon\n" ..
  "bass\tAcme\t/u/.clap/b.clap\tcom.acme.bass\n")

local page = require 'core/menu/plugin'
page.init()
expect("asked for a scan", sent[1], "scan")
expect("three plugins", #page.list, 3)
expect("sorted, no case", page.list[1].name, "bass")
expect("no name: its id", page.list[2].name, "com.acme.anon")
page.redraw()
expect("row: none", drawn[1], "> none")
expect("row: the first", drawn[2], "  bass")

-- E2 to Osirus, K3: loaded, the input to PLUG, "virtual" into the free MIDI slot
page.enc(2, 3)
page.key(3, 1)
expect("load", sent[#sent], "load\t/u/.clap/Osirus.clap\tcom.tus.osirus")
expect("input: plug", audio_controls.input, "plug")
expect("MIDI: the free slot", midi.vports[2].name, "virtual")
expect("MIDI: told", updated, 1)
expect("MIDI: the taken one kept", midi.vports[1].name, "OP-1")

-- the host says it is loaded, with a window: K3 opens it
audio_controls.plugin = {loaded = true, name = "Osirus", gui = false, has_gui = true, error = ""}
write("rack/current", "/u/.clap/Osirus.clap\tcom.tus.osirus\n")
page.key(3, 1)
expect("K3 again: its window", sent[#sent], "gui")
page.redraw()
expect("row: loaded, a window to open", drawn[3], "> Osirus [K3 window]")
local n = #sent
page.key(3, 0)
expect("letting go of K3 sends nothing", #sent, n)

-- loading another doesn't put "virtual" in a second slot
page.enc(2, -1)
page.key(3, 1)
expect("another one loads", sent[#sent], "load\t/u/.clap/a.clap\tcom.acme.anon")
expect("MIDI: one slot only", midi.vports[3].name, "none")

-- none: unloaded, and the input off
page.enc(2, -9)
page.key(3, 1)
expect("none: unload", sent[#sent], "unload")
expect("none: input off", audio_controls.input, "off")

-- what the last line says
audio_controls.plugin = {loaded = false, name = "", gui = false, has_gui = false, error = "Osirus: no ROM"}
page.redraw()
expect("an error", drawn[#drawn], "Osirus: no ROM")
audio_controls.plugin.error = ""
os.remove(home .. "/rack/plugins.tsv")
page.refresh()
page.redraw()
expect("no plugins", drawn[#drawn], "no plugins: put .clap in ~/.clap")
_norns.plugin_cmd = nil
page.redraw()
expect("no host", drawn[#drawn], "no plugin host")

page.key(2, 1)
expect("K2: SYSTEM", page_now, "SYSTEM")

os.execute("rm -rf '" .. home .. "'")
if fails == 0 then print("plugin page: ok") end
os.exit(fails == 0 and 0 or 1)
