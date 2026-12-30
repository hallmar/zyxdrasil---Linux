-- MIDI learn where the setting is (from Zyxi): CTRL+SHIFT+M on a row of the FX, AUDIO IN, AUDIO OUT
-- and Track screens, on a Mixer strip, or on a knob row of the Instrument screen. The next controller
-- (CC) that moves is mapped to that setting; on a setting that is mapped already, CTRL+SHIFT+M takes
-- the mapping away. ESC, or another screen, ends the wait.
-- The mapping is the norns' own (norns.pmap, the list of PARAMETERS > MAP, kept in the script's
-- .pmap file): it shows there, where its range can be set, and works as one made there. A
-- controller that was on another setting leaves that one.
local MidiLearn={}

local waiting=nil -- {id=,label=}

local function pmap()
  return norns~=nil and norns.pmap~=nil and norns.pmap.data~=nil and norns.pmap or nil
end

-- a level learned with CTRL+SHIFT+M ends at 0 dB (as in Zyxi): a controller all the way up is 0 dB,
-- not the +6 or +12 dB the setting can go to by hand. For the track volumes, the output level, the
-- audio in level and the metronome level. Only a default: PARAMETERS > MAP sets the range to
-- anything, and a mapping made there is the norns' own, over the whole range. The EQ and the low
-- boost are gains around 0 dB, not levels: over their whole range.
-- The value of a level param at 0 dB, nil: not a level
local function unity(id)
  id=tostring(id)
  if id:match("^%d+db$") or id=="output_level" or id=="metronome_level" then
    return 0
  elseif id=="audioinampL" or id=="audioinampR" then
    return 1 -- an amplitude
  end
  return nil
end

-- where a mapping's range may end for a level: its travel (0-1) at 0 dB
function MidiLearn.top(id)
  local u=unity(id)
  if u==nil or params.lookup[id]==nil then
    return nil
  end
  local p=params:lookup_param(id)
  if p==nil or p.controlspec==nil then
    return nil
  end
  local ok,x=pcall(function() return p.controlspec:unmap(u) end)
  if not ok or type(x)~="number" or x~=x or x<=0 or x>1 then
    return nil
  end
  return x
end

function MidiLearn.active()
  return waiting~=nil
end

function MidiLearn.cancel(quiet)
  if waiting~=nil and not quiet then
    show_message("learn: ended")
  end
  waiting=nil
end

-- the mapping of a setting as text ("cc 74 ch 1"), nil: none
function MidiLearn.mapped(id)
  local pm=pmap()
  local d=pm~=nil and pm.data[id] or nil
  if d==nil then
    return nil
  end
  return string.format("cc %d ch %d",d.cc,d.ch)
end

-- CTRL+SHIFT+M: scr is the screen in front; it says what its cursor is on (learn_target: a param's
-- id and a name for it, or nil)
function MidiLearn.key(scr)
  local pm=pmap()
  if pm==nil then
    show_message("no MIDI map here")
    return
  end
  if waiting~=nil then
    MidiLearn.cancel()
    return
  end
  local id,label
  if scr~=nil and scr.learn_target~=nil then
    id,label=scr:learn_target()
  end
  if id==nil or params.lookup[id]==nil then
    show_message("nothing to map here")
    return
  end
  label=label or id
  if pm.data[id]~=nil then
    local was=MidiLearn.mapped(id)
    pm.remove(id)
    pm.write()
    if midifb_~=nil then
      midifb_.reset()
    end
    show_message(label..": "..was.." taken off")
    return
  end
  waiting={id=id,label=label}
  show_message("move a controller: "..label)
end

-- a CC came in on vport port (midi_receive). True when it was learned
function MidiLearn.heard(port,ch,cc)
  local pm=pmap()
  if waiting==nil or pm==nil then
    return false
  end
  if pm.rev[port]==nil or pm.rev[port][ch]==nil then
    return false
  end
  local id,label=waiting.id,waiting.label
  waiting=nil
  if params.lookup[id]==nil then
    return false
  end
  pm.new(id)
  local d=pm.data[id]
  -- the range a new mapping has in PARAMETERS > MAP: a control's whole travel, a number's or an
  -- option's every value
  local t=params:t(id)
  if t==params.tNUMBER or t==params.tOPTION then
    local r=params:get_range(id)
    d.out_lo,d.out_hi=r[1],r[2]
  end
  local top=MidiLearn.top(id)
  if top~=nil then
    d.out_hi=top -- a level: the controller's top is 0 dB
  end
  pm.assign(id,port,ch,cc)
  pm.write()
  if midifb_~=nil then
    midifb_.reset()
  end
  show_message(string.format("%s: cc %d ch %d",label,cc,ch))
  return true
end

return MidiLearn
