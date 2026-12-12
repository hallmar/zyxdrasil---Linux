-- only Zyxdrasil runs: lua/core/script.lua refuses every other script, whatever asks for
-- it. the paths are compared as text: dust/code/zyxdrasil is a link to the shipped script
-- (linux/zyxdrasil.sh), and it is never followed. run from the repo root:
--   <lua 5.3> linux/tests/only_zyxdrasil_test.lua
package.path = "lua/?.lua;lua/lib/?.lua;lua/core/?.lua;" .. package.path
_path = {dust = "/home/we/dust/", code = "/home/we/dust/code/"}
local Script = require 'core/script'

local fails = 0
local function check(name, got, want)
  if got ~= want then
    fails = fails + 1
    print("FAIL " .. name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
  end
end

local allowed = {
  "/home/we/dust/code/zyxdrasil/zyxdrasil.lua",
  "code/zyxdrasil/zyxdrasil.lua",               -- the menu: relative to dust
  "/home/we/dust/code//zyxdrasil/zyxdrasil.lua",
  "/home/we/dust/code/./zyxdrasil/zyxdrasil.lua",
}
local refused = {
  "/home/we/dust/code/awake/awake.lua",
  "code/awake/awake.lua",
  "/home/we/dust/code/zyxdrasil/lib/test.lua",    -- a file inside zyxdrasil, not the script
  "/home/we/dust/code/zyxdrasil/../awake/awake.lua",
  "code/zyxdrasil/../../code/awake/awake.lua",
  "/home/we/dust/code/zyxdrasil2/zyxdrasil.lua",
  "/home/we/dust/code/zyxdrasil/zyxdrasil.lua.bak",
  "/tmp/zyxdrasil/zyxdrasil.lua",
  "",
}
for _, p in ipairs(allowed) do check("allowed " .. p, Script.allowed(p), true) end
for _, p in ipairs(refused) do check("refused " .. p, Script.allowed(p), false) end
check("nil", Script.allowed(nil), false)
check("only file", Script.only_file(), "/home/we/dust/code/zyxdrasil/zyxdrasil.lua")

-- a refused load leaves the running script alone: nothing is cleared, nothing opened
local cleared = false
Script.clear = function() cleared = true end
Script.load("code/awake/awake.lua")
check("refused load clears nothing", cleared, false)

if fails == 0 then
  print("only zyxdrasil: all scenarios pass")
else
  print("only zyxdrasil: " .. fails .. " failures")
  os.exit(1)
end
