-- SYSTEM > PLUGIN (computers only, see core/menu/system.lua): one CLAP plugin, played by
-- Zyxdrasil's MIDI and heard in norns' input (PLUG). the plugin host
-- (src/rack/plugin_rack.c) lists the plugins it finds in ~/.clap, /usr/lib/clap and
-- /usr/local/lib/clap (<home>/rack/plugins.tsv: name, vendor, path, id), loads one and
-- says how it is (_norns.plugin_status, kept in core/zyxdrasil_audio.lua).
-- E2 picks, K3 loads it (and the input goes to PLUG), K3 on the loaded one opens or closes
-- its window, K3 on "none" unloads it. K2 goes back.
-- the plugin hears norns' virtual MIDI port: loading puts "virtual" into a free MIDI slot
-- (DEVICES > MIDI) when no slot has it, for Zyxdrasil to send to.

local util = require 'util'
local audio_controls = require 'core/zyxdrasil_audio'

local RACK = (os.getenv("HOME") or ".") .. "/rack"
local LIST = RACK .. "/plugins.tsv"
local CURRENT = RACK .. "/current"

local m = {
  pos = 1,
  list = {}, -- {name, vendor, path, id}
  scanning = false,
}

local function read_list()
  local list = {}
  local f = io.open(LIST)
  if f then
    for line in f:lines() do
      local name, vendor, path, id = line:match("^([^\t]*)\t([^\t]*)\t([^\t]+)\t([^\t]+)$")
      if name then
        table.insert(list, {name = name ~= "" and name or id, vendor = vendor, path = path, id = id})
      end
    end
    f:close()
  end
  table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  return list
end

-- the path and id of the plugin the host loads (it keeps it for the next start)
local function current()
  local f = io.open(CURRENT)
  if not f then return nil end
  local line = f:read("l") or ""
  f:close()
  local path, id = line:match("^([^\t]+)\t([^\t]+)$")
  return path and {path = path, id = id} or nil
end

local function is_loaded(p)
  if not audio_controls.plugin.loaded then return false end
  local c = current()
  if c then return c.path == p.path and c.id == p.id end
  return audio_controls.plugin.name == p.name
end

-- "virtual" (norns' MIDI port, which the plugin hears) into the first free slot
local function midi_slot()
  if midi == nil or midi.vports == nil then return end
  for i = 1, 16 do
    if midi.vports[i].name == "virtual" then return end
  end
  for i = 1, 16 do
    if midi.vports[i].name == "none" then
      midi.vports[i].name = "virtual"
      midi.update_devices()
      return
    end
  end
end

-- row 1 is "none", row i + 1 the plugin i
local function choose(pos)
  if not _norns.plugin_cmd then return end
  if pos == 1 then
    _norns.plugin_cmd("unload")
    if audio_controls.input == "plug" then audio_controls.set_input("off") end
    return
  end
  local p = m.list[pos - 1]
  if p == nil then return end
  if is_loaded(p) then
    if audio_controls.plugin.has_gui then _norns.plugin_cmd("gui") end
    return
  end
  _norns.plugin_cmd("load\t" .. p.path .. "\t" .. p.id)
  midi_slot()
  -- the host says "plugin: <name>" on the device
  if audio_controls.input ~= "plug" then audio_controls.set_input("plug", true) end
end

function m.refresh()
  m.list = read_list()
  m.scanning = false
  m.pos = util.clamp(m.pos, 1, #m.list + 1)
  if _menu.mode and _menu.page == "PLUGIN" then _menu.redraw() end
end

m.init = function()
  m.list = read_list()
  -- the row of the loaded plugin
  for i, p in ipairs(m.list) do
    if is_loaded(p) then m.pos = i + 1 end
  end
  m.pos = util.clamp(m.pos, 1, #m.list + 1)
  m.scanning = _norns.plugin_cmd ~= nil and _norns.plugin_cmd("scan") or false
end

m.deinit = norns.none

m.key = function(n, z)
  if z ~= 1 then return end
  if n == 2 then
    _menu.set_page("SYSTEM")
  elseif n == 3 then
    choose(m.pos)
    _menu.redraw()
  end
end

m.enc = function(n, delta)
  if n == 2 then
    m.pos = util.clamp(m.pos + delta, 1, #m.list + 1)
    _menu.redraw()
  end
end

local function row_text(i)
  if i == 1 then return "none", not audio_controls.plugin.loaded end
  local p = m.list[i - 1]
  local loaded = is_loaded(p)
  local text = p.name
  if loaded and audio_controls.plugin.has_gui then text = text .. (audio_controls.plugin.gui and " [window]" or " [K3 window]") end
  return text, loaded
end

m.redraw = function()
  screen.clear()
  local rows = #m.list + 1
  -- five rows, the chosen one in the middle; the last line says how it is
  for i = 1, 5 do
    local r = i + m.pos - 3
    if r >= 1 and r <= rows then
      local text, on = row_text(r)
      screen.level(i == 3 and 15 or 4)
      screen.move(0, 10 * i)
      screen.text((on and "> " or "  ") .. text)
    end
  end
  local note
  if _norns.plugin_cmd == nil then
    note = "no plugin host"
  elseif audio_controls.plugin.error ~= "" then
    note = audio_controls.plugin.error
  elseif m.scanning and #m.list == 0 then
    note = "looking for plugins..."
  elseif #m.list == 0 then
    note = "no plugins: put .clap in ~/.clap"
  else
    local p = m.list[m.pos - 1]
    note = p and p.vendor ~= "" and p.vendor or ""
  end
  screen.level(2)
  screen.move(0, 62)
  screen.text(note)
  screen.update()
end

return m
