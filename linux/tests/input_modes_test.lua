-- scenarios for the MIC button's input modes in lua/core/menu.lua (mic, system, app, off).
-- run from the repo root:
--   <lua 5.3> linux/tests/input_modes_test.lua
-- pulls the block out of lua/core/menu.lua and runs it with jack, the window and the files
-- that keep the choice faked
local src = io.open("lua/core/menu.lua"):read("a")
local block = src:match("(%-%- MIC: what norns' input hears.-)\nhook%.system_post_startup")
assert(block, "input block not found")
local mic_on, kept = os.tmpname(), os.tmpname()
os.remove(mic_on)
os.remove(kept)
block = block:gsub('"/home/we/%.mic%-on"', string.format("%q", mic_on))
block = block:gsub('"/home/we/%.norns%-input"', string.format("%q", kept))

local fails = 0
local function check(cond, what)
  if not cond then
    fails = fails + 1
    print("FAIL " .. what)
  end
end

local function exists(p)
  local f = io.open(p)
  if f then f:close() end
  return f ~= nil
end

-- jack: the computer's input (system:capture_N), and what is plugged into crone:input_1..3,
-- as jack_lsp -c lists it (each port, its connections indented below); execute() changes it
local links  -- {[crone port] = capture port}
local captures -- how many system:capture ports (2, or 1 for a mono microphone)
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function jack_lsp()
  local out = {}
  for i = 1, captures do table.insert(out, "system:capture_" .. i) end
  for _, port in ipairs({"crone:input_1", "crone:input_2", "crone:input_3"}) do
    table.insert(out, port)
    if links[port] then table.insert(out, "   " .. links[port]) end
  end
  return table.concat(out, "\n") .. "\n"
end

local calls
-- a start: crone plugs the input in only when MIC was kept (linux/zyxdrasil.sh)
local function setup(with_apps, mono)
  captures = mono and 1 or 2
  links = {}
  if exists(mic_on) then
    links["crone:input_1"] = "system:capture_1"
    links["crone:input_2"] = "system:capture_" .. captures
  end
  calls = {exec = {}, app = {}, shown = {}}
  util = {
    os_capture = function(cmd) return cmd == "jack_lsp -c" and jack_lsp() or "" end,
    file_exists = exists,
  }
  _norns = {
    execute = function(cmd)
      table.insert(calls.exec, cmd)
      local op, from, dst = cmd:match("^(%S+) (%S+) (%S+)$")
      if op == "jack_disconnect" then
        links[dst] = nil
      elseif op == "jack_connect" then
        assert(links[dst] == nil, "connected twice: " .. cmd)
        links[dst] = from
      end
    end,
    show_control = function(kind, n) if kind == 4 then table.insert(calls.shown, n) end end,
  }
  if with_apps then
    _norns.app_input = function(target, label) table.insert(calls.app, {target = target, label = label}) end
    _norns.monitor_out = function(on) calls.monitor = on end
  end
  _menu = {}
  load(block)()
end

local function last_app() return calls.app[#calls.app] end
local function last_shown() return calls.shown[#calls.shown] end
local function stereo()
  return links["crone:input_1"] == "system:capture_1" and links["crone:input_2"] == "system:capture_2"
end

-- a new home: the input starts off (no feedback from a laptop's speakers)
setup(true)
check(count(links) == 0, "a new home: crone plugs nothing in")
check(_menu.input == "off" and not _menu.mic_live, "a new home: off")
_menu.check_mic()
check(_menu.input == "off" and count(links) == 0 and last_shown() == 0 and last_app().label == nil,
  "a new home starts off, unlit, no note")

-- the button: OFF > MIC > SYS > OFF
_menu.next_input()
check(_menu.input == "mic" and stereo(), "OFF > MIC: the input plugged in as crone does")
check(last_shown() == 1 and exists(mic_on) and _menu.mic_live, "mic: lit, kept for the next start")
check(calls.monitor == true, "mic: the monitor is heard")
_menu.next_input()
check(_menu.input == "system", "MIC > SYS")
check(last_app().target == "system" and last_app().label:match("system audio"), "every app tapped, and said so")
check(count(links) == 0, "the computer's input unplugged while the apps play in")
check(last_shown() == 2 and not _menu.mic_live, "the button says SYS")
check(not exists(mic_on), "SYS: the next start begins without the input")
check(calls.monitor == false, "SYS: the apps play on, norns' monitor of them goes to TAPE only")
_menu.next_input()
check(_menu.input == "off" and last_app().target == nil and last_app().label == "off", "SYS > OFF: no tap")
check(count(links) == 0 and last_shown() == 0, "off: nothing plugged in, unlit")
check(calls.monitor == true, "off: the monitor is heard again")
_menu.next_input()
check(_menu.input == "mic" and stereo(), "OFF > MIC: the input plugged back in as it was")
check(last_app().target == nil and last_shown() == 1 and exists(mic_on), "mic: no tap, lit, kept on")

-- the menu: one app
_norns.input_chosen("app", "com.google.Chrome", "Google Chrome")
check(_menu.input == "app" and last_app().target == "com.google.Chrome" and last_app().label == "Google Chrome",
  "an app from the menu is tapped, by its name on the device")
check(count(links) == 0 and last_shown() == 3, "app: the computer's input out, the button says APP")
check(calls.monitor == false, "app: its monitor to TAPE only")
_menu.next_input()
check(_menu.input == "off" and last_app().target == nil, "APP > OFF")
_norns.input_chosen("system", "", "")
check(_menu.input == "system" and last_app().target == "system", "menu: all apps")
-- the tap ends on its own (no permission, jack gone): off, quietly
_norns.input_ended()
check(_menu.input == "off" and last_app().target == nil and last_app().label == nil, "tap ended: off, no second note")
_norns.input_ended()
check(_menu.input == "off", "ended again: still off")
_norns.input_chosen("mic", "", "")
check(_menu.input == "mic" and stereo(), "menu: back to the computer's input")
_norns.input_chosen("mic", "", "")
check(_menu.input == "mic" and stereo(), "MIC again: nothing plugged in twice")
_norns.input_chosen("app", "", "")
check(_menu.input == "off", "an app without a bundle id: off")

-- the old switch still works
_menu.set_mic(true)
check(_menu.input == "mic" and stereo(), "set_mic(true)")
_menu.set_mic(false)
check(_menu.input == "off" and count(links) == 0, "set_mic(false)")

-- the next start after MIC: crone plugged it in, and it stays
_menu.set_mic(true)
setup(true)
check(stereo(), "after MIC: crone plugs the input in at start")
_menu.check_mic()
check(_menu.input == "mic" and stereo() and last_shown() == 1 and #calls.exec == 0,
  "starts with MIC, lit, nothing plugged in twice")
-- the next start after SYS: SYS again, and said so
_menu.next_input()
check(_menu.input == "system" and exists(kept), "SYS is kept")
setup(true)
_menu.check_mic()
check(_menu.input == "system" and count(links) == 0 and last_app().target == "system" and last_app().label ~= nil,
  "starts with SYS, with a note")
check(calls.monitor == false, "and the monitor to TAPE only, also after a restart")
_menu.check_mic()
check(#calls.app == 1, "checked once")
-- after an app: that app
_norns.input_chosen("app", "com.google.Chrome", "Google Chrome")
setup(true)
_menu.check_mic()
check(_menu.input == "app" and last_app().target == "com.google.Chrome" and last_app().label == "Google Chrome",
  "starts with the app")
-- after OFF: off, quietly, nothing kept for an app
_menu.next_input()
check(_menu.input == "off" and not exists(kept) and not exists(mic_on), "OFF forgets the app and the input")
setup(true)
_menu.check_mic()
check(_menu.input == "off" and count(links) == 0 and last_app().label == nil and last_shown() == 0, "starts off, no note")

-- a mono microphone (a laptop's): one capture port into both inputs, as crone does
os.remove(mic_on)
setup(false, true)
_menu.check_mic()
_menu.next_input()
check(_menu.input == "mic" and links["crone:input_1"] == "system:capture_1" and links["crone:input_2"] == "system:capture_1",
  "mono: capture_1 into both inputs")

-- no app tapping here: OFF > MIC > OFF
os.remove(mic_on)
setup(false)
_menu.check_mic()
_menu.next_input()
check(_menu.input == "mic", "without app input OFF > MIC")
_menu.next_input()
check(_menu.input == "off", "MIC > OFF")
_norns.input_chosen("system", "", "")
check(_menu.input == "off", "all apps without app input: off")

os.remove(mic_on)
os.remove(kept)
print(fails == 0 and "input modes: all scenarios pass" or (fails .. " failures"))
os.exit(fails == 0)
