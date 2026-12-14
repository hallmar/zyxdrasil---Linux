-- the arc: its 4 rings are knobs 1-4 of the selected track (the track param), the same knob params
-- as the Mixer screen's knob pages and MIDI mapping.
--   turn          moves that knob: one full turn is the whole range (TURN). It starts from the
--                 field's live value, so nothing jumps after a pattern start put the field back.
--   press         (arcs with push buttons) shows what it controls: "T3 K2 cutoff: 1.2 kHz". Held, the
--                 message stays and follows the turning; let go, it fades like the others.
--   ring          the field's live value, from 7 o'clock to 5 o'clock. A knob with nothing to do
--                 (none set, or a field this instrument doesn't use) shows a dim dotted ring.
local GArc={}

local RINGS=4
local LEDS=64
local SPAN=53 -- LEDs from 7 o'clock to 5 o'clock
local FIRST=38 -- the LED at 7 o'clock (LED 1 is 12 o'clock, clockwise)
GArc.TURN=1024 -- arc deltas in one full turn: the whole range of a knob

function GArc:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function GArc:init()
  self.a=arc.connect(1)
  self.held={} -- ring -> true while its button is down
  self.last_held=nil -- the ring whose message shows (the last pressed)
  self.target={} -- ring -> {track,field,x}: where turning has got to (finer than the knob's step)
  self.shown={} -- "ring,led" -> the level last sent, so the arc is only refreshed when something changed
  self.a.delta=function(n,d) self:delta(n,d) end
  self.a.key=function(n,z) self:key(n,z) end
  clock.run(function()
    while true do
      clock.sleep(1/30)
      self:redraw()
    end
  end)
end

local function selected_track()
  return tracks~=nil and tracks[params:get("track")] or nil
end

-- what knob n of track t moves: its assignment, or nil when it does nothing
local function assigned(t,n)
  local a=t:knob_assign(n)
  if a==nil or a.field==nil or a.min==nil or a.max==nil or a.max==a.min then
    return nil
  end
  local get=function(field) return t:val(field) end
  if schema.unused(t.v_type,get,a.field) then
    return nil
  end
  return a
end

function GArc:delta(n,d)
  if n<1 or n>RINGS then
    return
  end
  local t=selected_track()
  if t==nil then
    return
  end
  local a=assigned(t,n)
  if a==nil then
    return
  end
  local live=t:knob_position(n)
  local tg=self.target[n]
  -- start from the live value, unless turning has got there already (the knob's step is coarser)
  if tg==nil or tg.track~=t or tg.field~=a.field or math.abs(tg.x-live)>0.011 then
    tg={track=t,field=a.field,x=live}
    self.target[n]=tg
  end
  tg.x=util.clamp(tg.x+d/GArc.TURN,0,1)
  params:set(t.id.."knob"..n,tg.x)
end

-- the message for ring n: "T3 K2 cutoff: 1.2 kHz"
function GArc:text(n)
  local i=params:get("track")
  local t=selected_track()
  local head="T"..i.." K"..n
  if t==nil then
    return head
  end
  local a=assigned(t,n)
  if a==nil then
    local raw=t:knob_assign(n)
    if raw~=nil and raw.field~=nil then
      local get=function(field) return t:val(field) end
      return head.." "..schema.label_for(t.v_type,get,raw.field)..": unused here"
    end
    return head.." nothing"
  end
  local get=function(field) return t:val(field) end
  local v=t.v~=nil and t.v[a.field] or nil
  if v==nil then
    v=t:val(a.field)
  end
  return head.." "..schema.label_for(t.v_type,get,a.field)..": "..schema.format_for(t.v_type,get,a.field,v)
end

function GArc:key(n,z)
  if n<1 or n>RINGS then
    return
  end
  if z==1 then
    self.held[n]=true
    self.last_held=n
    show_message(self:text(n))
  else
    self.held[n]=nil
    if self.last_held==n then
      show_message(self:text(n)) -- the last value, fading
      self.last_held=nil
      for k=1,RINGS do
        if self.held[k] then
          self.last_held=k
        end
      end
    end
  end
end

-- the levels for each ring's 64 LEDs
function GArc:levels()
  local lv={}
  local t=selected_track()
  for n=1,RINGS do
    lv[n]={}
    for i=1,LEDS do
      lv[n][i]=0
    end
    local a=t~=nil and assigned(t,n) or nil
    local bright=self.held[n] and 3 or 0
    for k=0,SPAN-1 do
      local led=(FIRST-1+k)%LEDS+1
      if a==nil then
        lv[n][led]=(k%4==0) and 1 or 0
      else
        lv[n][led]=2
      end
    end
    if a~=nil then
      local fill=util.round(t:knob_position(n)*(SPAN-1))
      for k=0,fill do
        lv[n][(FIRST-1+k)%LEDS+1]=k==fill and 15 or 7+bright
      end
    end
  end
  return lv
end

function GArc:redraw()
  local a=self.a
  if a.device==nil then
    self.shown={} -- plugged in again later: send everything
    return
  end
  -- a held button keeps its message up, following the turning
  if self.last_held~=nil then
    show_message(self:text(self.last_held))
  end
  local lv=self:levels()
  local changed=false
  for n=1,RINGS do
    for i=1,LEDS do
      local k=n..","..i
      if self.shown[k]~=lv[n][i] then
        self.shown[k]=lv[n][i]
        a:led(n,i,lv[n][i])
        changed=true
      end
    end
  end
  if changed then
    a:refresh()
  end
end

return GArc
