-- only Zyxdrasil runs (patches/norns/09-only-zyxdrasil.patch): core/script.lua refuses
-- every other file, whoever asks. run by linux/tests/run.sh in a patched copy of norns
-- (as build/norns-src):  cd build/norns-src && lua5.3 <this file>
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path
_path = {dust = "/home/we/dust/", code = "/home/we/dust/code/"}
local Script = require 'core/script'

local fails = 0
local function expect(what, got, want)
  if got ~= want then
    fails = fails + 1
    print(string.format("FAIL %s: got %s, want %s", what, tostring(got), tostring(want)))
  end
end

-- Zyxdrasil's own file, however it is written
for _, p in ipairs {
  "/home/we/dust/code/zyxdrasil/zyxdrasil.lua",
  "code/zyxdrasil/zyxdrasil.lua",                 -- relative to dust, as the menus give it
  "/home/we/dust//code/zyxdrasil//zyxdrasil.lua",
  "/home/we/dust/code/./zyxdrasil/zyxdrasil.lua",
} do expect("allowed " .. p, Script.allowed(p), true) end

-- anything else
for _, p in ipairs {
  "/home/we/dust/code/awake/awake.lua",
  "code/awake/awake.lua",
  "/home/we/dust/code/zyxdrasil/lib/engine.lua",  -- a file inside Zyxdrasil is not Zyxdrasil
  "/home/we/dust/code/zyxdrasil/../awake/awake.lua",
  "code/zyxdrasil/../../code/other/zyxdrasil/zyxdrasil.lua",
  "/home/we/dust/code/zyxdrasil-old/zyxdrasil.lua",
  "/home/we/dust/code/zyxdrasil/zyxdrasil.lua~",
  "/home/we/dust/code/zyxdrasil/zyxdrasil",
  "/elsewhere/code/zyxdrasil/zyxdrasil.lua",
  "zyxdrasil/zyxdrasil.lua",                      -- relative to dust: dust/zyxdrasil, not code
  "",
} do expect("refused " .. p, Script.allowed(p), false) end
expect("refused nil", Script.allowed(nil), false)
expect("refused a table", Script.allowed({}), false)
expect("the file", Script.only_file(), "/home/we/dust/code/zyxdrasil/zyxdrasil.lua")

-- a refused load does nothing at all: what runs keeps running
local touched = false
Script.clear = function() touched = true end
Script.load("/home/we/dust/code/awake/awake.lua")
expect("a refused load leaves the running script", touched, false)

-- the offline cuts and the menus, as the patched files read
-- (code only: comments are taken out)
local function read(f)
  local h = assert(io.open(f)); local s = h:read("a"); h:close()
  return (s:gsub("%-%-[^\n]*", ""))
end
local startup, system = read("lua/core/startup.lua"), read("lua/core/menu/system.lua")
expect("no wifi at the start", startup:find("wifi.init", 1, true), nil)
expect("no mods at the start", startup:find("mods.load_enabled", 1, true), nil)
expect("SYSTEM: no WIFI, MODS, SETTINGS or UPDATE",
  system:match('list = (%b{})'), '{"DEVICES > ", "AUDIO >", "PLUGIN >", "LOOK >", "RESET", "RESTART"}')

if fails == 0 then print("only zyxdrasil: ok") else print("only zyxdrasil: " .. fails .. " failed"); os.exit(1) end
