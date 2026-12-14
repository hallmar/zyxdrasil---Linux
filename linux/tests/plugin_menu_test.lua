-- scenarios for SYSTEM > PLUGIN (lua/core/menu/plugin.lua) and its place in SYSTEM. run from
-- the repo root:
--   <lua 5.3> linux/tests/plugin_menu_test.lua
-- the plugin host is a stub that records what it is told; its files (plugins.tsv, current)
-- are temporary files
package.path = "lua/?.lua;" .. package.path
util = {clamp = function(x, lo, hi) return math.max(lo, math.min(hi, x)) end}
package.loaded['util'] = util
norns = {none = function() end}
local fails = 0
local function check(cond, ...)
  if not cond then fails = fails + 1; print("FAIL", ...) end
end

local list_file, current_file = os.tmpname(), os.tmpname()
os.remove(current_file)
local function write(path, text)
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
end

-- the page, with its files moved to the temporary ones
local src = io.open("lua/core/menu/plugin.lua"):read("a")
src = src:gsub('"/home/we/rack/plugins%.tsv"', string.format("%q", list_file))
src = src:gsub('"/home/we/rack/current"', string.format("%q", current_file))
local function new_page() return load(src, "plugin.lua")() end

-- the host: what it is told; "load" writes current, as plugin_rack.c does
local sent
local function host_up()
  sent = {}
  _norns = {plugin_cmd = function(msg)
    table.insert(sent, msg)
    local path, id = msg:match("^load\t([^\t]+)\t([^\t]+)$")
    if path then write(current_file, path .. "\t" .. id .. "\n") end
    if msg == "unload" then os.remove(current_file) end
    return true
  end}
end
local function last() return sent[#sent] end

local page, input, input_quiet, drawn = nil, "off", nil, {}
_menu = {
  set_page = function(p) page = p end,
  redraw = function() end,
  set_input = function(mode, _, _, quiet) input = mode; input_quiet = quiet; _menu.input = mode end,
  input = "off",
  plugin = {loaded = false, name = "", gui = false, has_gui = false, error = ""},
  mode = true, page = "PLUGIN",
}
screen = {
  clear = function() drawn = {} end, level = function() end, move = function() end,
  text = function(s) table.insert(drawn, s) end, update = function() end,
}
local function shown(pattern)
  for _, t in ipairs(drawn) do if t:find(pattern) then return true end end
  return false
end
midi = {vports = {}, updated = 0}
for i = 1, 16 do midi.vports[i] = {name = "none"} end
midi.vports[1].name = "OP-1"
midi.update_devices = function() midi.updated = midi.updated + 1 end

-- what the host says, as plugin_rack_ctl.cc passes it on
local function status(loaded, name, gui, has_gui, err)
  _menu.plugin = {loaded = loaded, name = name or "", gui = gui or false, has_gui = has_gui or false, error = err or ""}
end

-- no list yet: entering asks for a scan and says it is looking
host_up()
os.remove(list_file)
local m = new_page()
m.init()
check(sent[1] == "scan", "entering the page asks for a scan", sent[1])
m.redraw()
check(shown("^> none$") and shown("looking for plugins"), "only none, looking", table.concat(drawn, "|"))

-- the host found two (the list file unsorted, a tab in no name)
write(list_file, "Osirus\tThe Usual Suspects\t/home/u/.clap/Osirus.clap\tcom.theusualsuspects.TusV\n" ..
  "bad line\n" ..
  "Jade\tThe Usual Suspects\t/home/u/.clap/Jade.clap\tcom.theusualsuspects.Tjad\n")
m.refresh()
check(#m.list == 2 and m.list[1].name == "Jade" and m.list[2].name == "Osirus", "the list, by name; a bad line skipped")
m.redraw()
check(shown("none") and not shown("looking"), "found: no longer looking")

-- E2 to Osirus, K3: loaded, the input to PLUG quietly, "virtual" into a free MIDI slot
m.enc(2, 2)
m.key(3, 1)
check(last() == "load\t/home/u/.clap/Osirus.clap\tcom.theusualsuspects.TusV", "K3 loads the plugin", last())
check(input == "plug" and input_quiet == true, "the input goes to PLUG, without a second note")
check(midi.vports[1].name == "OP-1" and midi.vports[2].name == "virtual" and midi.updated == 1,
  "virtual into the first free MIDI slot")
status(true, "Osirus", false, true)
m.redraw()
check(shown("^> Osirus %[K3 window%]$"), "the loaded one is marked, its window offered", table.concat(drawn, "|"))

-- K3 on it again: its window, nothing loaded twice, the slot not doubled
local n = #sent
m.key(3, 1)
check(last() == "gui" and #sent == n + 1, "K3 on the loaded one: its window")
status(true, "Osirus", true, true)
m.redraw()
check(shown("Osirus %[window%]"), "its window is open")

-- Jade instead: loaded; the MIDI slot is kept, not added again
m.enc(2, -1)
m.key(3, 1)
check(last():match("^load\t/home/u/.clap/Jade.clap\t"), "another plugin")
check(midi.updated == 1 and midi.vports[3].name == "none", "virtual is in a slot already")

-- a plugin without a window: K3 on it does nothing
status(true, "Jade", false, false)
n = #sent
m.key(3, 1)
check(#sent == n, "no window, no gui message")

-- the page again (entering): the loaded one is the chosen row
m = new_page()
m.init()
check(m.pos == 2, "entering: the loaded plugin is chosen", m.pos)

-- none: unloaded, PLUG goes off
m.enc(2, -5)
m.key(3, 1)
check(last() == "unload" and input == "off", "none unloads, the input off")
status(false)
m.redraw()
check(shown("^> none$"), "none is marked")

-- none while the input is MIC: the input stays
_menu.input, input = "mic", "mic"
m.key(3, 1)
check(input == "mic", "unloading leaves MIC as it is")

-- an error from the host is shown
status(false, "", false, false, "Osirus: no ROM")
m.redraw()
check(shown("no ROM"), "the host's error")

-- no plugins found
write(list_file, "")
m.refresh()
status(false)
m.redraw()
check(shown("~/.clap"), "nothing found: where to put them")

-- K2: back to SYSTEM
m.key(2, 1)
check(page == "SYSTEM", "K2 goes to SYSTEM", page)

-- no plugin host: nothing sent, and said so
_norns = {}
m = new_page()
m.init()
m.key(3, 1)
m.redraw()
check(shown("no plugin host"), "no host")

-- SYSTEM lists PLUGIN on a computer, and its page name is the one menu.lua registers
local getenv = os.getenv
os.getenv = function(k) if k == "NORNS_PLATFORM" then return "linux" end return getenv(k) end
package.loaded['core/menu/system'] = nil
local system = require 'core/menu/system'
os.getenv = getenv
local found = false
for i, p in ipairs(system.pages) do
  if p == "PLUGIN" then found = system.list[i] == "PLUGIN >" end
end
check(found, "SYSTEM lists PLUGIN >")
local menu_src = io.open("lua/core/menu.lua"):read("a")
check(menu_src:find('m%["PLUGIN"%] = require \'core/menu/plugin\'') ~= nil, "menu.lua registers PLUGIN")

os.remove(list_file)
os.remove(current_file)
print(fails == 0 and "plugin menu: all scenarios pass" or (fails .. " failures"))
os.exit(fails == 0)
