-- MIDI feedback (Project settings, CTRL+U; the midi_feedback param, saved with the project): the
-- knob 1-4 params of every track that are mapped in PARAMS > MAP get their live value sent back
-- to the controller, on the mapping's device, channel and CC, in the mapping's range. So a
-- controller with motor faders or LED rings shows what the knob does now: after a pattern start
-- or a new instrument put the field back, an arc turn, an edit on the norns, a paste.
--   only changes are sent (and all of it when the setting is turned on, or a mapping changes)
--   the controller's own moves aren't sent back: while it turns a knob (HOLD_TICKS after its
--   last CC) nothing is sent for that knob, then only if the value settled somewhere else
--   (a field with few steps). Off by one from what it sent: left alone (rounding).
--   mappings with norns's own echo on are skipped (norns sends those)
--   a device that isn't plugged in: nothing sent, and all of it once it is
--   LFOs run in the engine, so the script doesn't see them: not sent
local MidiFb={}

MidiFb.HOLD_TICKS=4 -- ticks (1/15 s) after a controller's CC before its knob is sent again
local KNOBS=4

local sent={} -- param id -> {sig=device/channel/cc,v=the value the controller shows}
local hold={} -- param id -> ticks left while the controller is turning it

function MidiFb.reset()
  sent={}
  hold={}
end

local function on()
  return params.lookup["midi_feedback"]~=nil and params:get("midi_feedback")==2
end

local function pmap()
  return norns~=nil and norns.pmap~=nil and norns.pmap.data~=nil and norns.pmap or nil
end

-- a CC came in on vport port (midi_receive, before norns's mapping applies it): if it is mapped
-- to a knob param, the controller already shows it
function MidiFb.heard(port,ch,cc,v)
  local pm=pmap()
  if pm==nil or pm.rev==nil then
    return
  end
  local r=pm.rev[port] and pm.rev[port][ch] and pm.rev[port][ch][cc] or nil
  if r==nil or not tostring(r):match("knob%d$") then
    return
  end
  local d=pm.data[r]
  if d==nil then
    return
  end
  local sig=d.dev..","..d.ch..","..d.cc
  sent[r]={sig=sig,v=v,heard=true}
  hold[r]=MidiFb.HOLD_TICKS
end

-- the CC value for a 0-1 position, in the mapping's range
local function cc_value(d,x)
  local v=util.round(util.linlin(d.out_lo,d.out_hi,d.in_lo,d.in_hi,x))
  return util.clamp(v,0,127)
end

-- the redraw clock (1/15 s): send what changed
function MidiFb.tick()
  if not on() or tracks==nil then
    return
  end
  local pm=pmap()
  if pm==nil then
    return
  end
  for _,t in ipairs(tracks) do
    for k=1,KNOBS do
      local id=t.id.."knob"..k
      local d=pm.data[id]
      if d~=nil and not d.echo then
        if hold[id]~=nil and hold[id]>0 then
          hold[id]=hold[id]-1
        else
          hold[id]=nil
          local x=t:knob_position(k)
          local vp=midi.vports[d.dev]
          if x~=nil and vp~=nil and vp.device~=nil then
            local v=cc_value(d,x)
            local sig=d.dev..","..d.ch..","..d.cc
            local s=sent[id]
            if s~=nil and s.sig==sig and s.heard and math.abs(s.v-v)<=1 then
              sent[id]={sig=sig,v=v} -- rounding: the controller is there already
            elseif s==nil or s.sig~=sig or s.v~=v then
              vp:cc(d.cc,v,d.ch)
              sent[id]={sig=sig,v=v}
            end
          elseif vp==nil or vp.device==nil then
            sent[id]=nil -- plugged in later: send it then
          end
        end
      end
    end
  end
end

return MidiFb
