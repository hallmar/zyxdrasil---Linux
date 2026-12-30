-- the Mixer screen (CTRL+L). 8 track strips, then "in" (audio in) and "out" (the norns OUTPUT level).
-- Each strip: a value bar and a left/right level meter.
--   LEFT/RIGHT, E2       select a strip: track 1-8, in, out
--   UP/DOWN, E3          change the selected strip's value (SHIFT: big steps)
--   TAB                  page: volume > knob 1 > knob 2 > knob 3 > knob 4 (in and out always show level)
--   M, CTRL+M            mute or unmute the selected track
--   SHIFT+M              solo the selected track; again clears it
--   1-8 / Q-I            quick keys: raise / lower track 1-8 (SHIFT: big steps)
--   9 / O, 0 / P         quick keys: raise / lower in, out
--   ALT+digit            mute groups (handled in zyxdrasil.lua)
--   CTRL+L               the AUDIO OUT screen, as ENTER on "out"; CTRL+L there comes back here
--   ENTER                on in / out: the AUDIO IN / AUDIO OUT screen (lib/audiopages.lua; keys in zyxdrasil.lua)
--   ESC                  back to the screen the Mixer was opened from (CTRL+L and ESC: zyxdrasil.lua)
-- in sets the audio in amp (audioinampL; R follows). While an external instrument takes the inputs
-- (audioin_external) the in strip is gone: out moves into its place, and 9 / O do nothing.
-- out is the system param output_level, the same as SYSTEM > LEVELS > output; it is not saved with the project.
local Mixer={}

local PAGE_NAMES={"VOL","K1","K2","K3","K4"}
-- steps in param quanta: volume 0.5 dB (big: 3 dB), knobs 2% (big: 10%)
local STEP={db={5,30},knob={2,10}}
-- in and out: dB steps, and their range
local IO_STEP={0.5,3}
local IO_MIN=-60
local IO_MAX={["in"]=6,out=6}
local LOWER={"Q","W","E","R","T","Y","U","I"}
local IO_KEYS={["9"]={"in",1},O={"in",-1},["0"]={"out",1},P={"out",-1}}
local STRIP_W=12
local GAP=6 -- between track 8 and in

function Mixer:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function Mixer:init()
  self.levels={}
  for i=1,8 do
    self.levels[i]={-48,-48}
  end
  self.vu={0,0,0,0} -- in L, in R, out L, out R (0-64, from norns)
  self.io=nil -- "in" or "out" when one of those strips is selected
  self.io_track=nil -- the track selected when it was: another track selected elsewhere drops it
  self.vu_fn=function(in1,in2,out1,out2) self.vu={in1,in2,out1,out2} end
end

-- from the engine's "amplitude" message: left/right dB per channel (10 channels, 8 used)
function Mixer:set_levels(levels)
  for i=1,8 do
    local l,r=tonumber(levels[2*i-1]),tonumber(levels[2*i])
    if l~=nil and r~=nil then
      self.levels[i]={l,r}
    end
  end
end

-- norns reports its input and output levels to _norns.vu (its LEVELS page uses it too).
-- Listen while the Mixer is shown; the norns menu sets it back to nothing when it closes.
function Mixer:vu_on()
  if _norns~=nil and _norns.vu~=self.vu_fn then
    _norns.vu=self.vu_fn
  end
end

function Mixer:vu_off()
  if _norns~=nil and _norns.vu==self.vu_fn then
    _norns.vu=norns.none
  end
end

function Mixer:param_id(i)
  return i..params:string("mixer_param")
end

-- CTRL+SHIFT+M (lib/midilearn.lua): what the selected strip shows (a track's volume or knob, the
-- level of in or out), and a name for it
function Mixer:learn_target()
  local sel=self:selected()
  if sel=="in" then
    return "audioinampL","audio in level"
  elseif sel=="out" then
    return "output_level","output level"
  end
  local id=self:param_id(sel)
  return id,"T"..sel.." "..params:string("mixer_param")
end

-- the selected strip: "in", "out" or a track number
-- the in strip is hidden while an external instrument takes the inputs
local function in_hidden()
  return audioin_external()~=nil
end

function Mixer:selected()
  if self.io~=nil and self.io_track~=TP_x then
    self.io=nil -- a track was selected elsewhere (CTRL+1-8, Project screen)
  end
  if self.io=="in" and in_hidden() then
    self.io="out" -- the in strip went away while selected: out took its place
  end
  return self.io or TP_x
end

-- in and out as dB
function Mixer:io_db(which)
  if which=="out" then
    return params:get("output_level")
  end
  local amp=params:get("audioinampL")
  return amp>0 and 20*math.log(amp,10) or -math.huge
end

function Mixer:io_set(which,db)
  db=util.clamp(db,IO_MIN,IO_MAX[which])
  if which=="out" then
    params:set("output_level",db)
  else
    params:set("audioinampL",util.clamp(10^(db/20),0,2))
  end
end

function Mixer:io_text(which)
  local db=self:io_db(which)
  return db<=-math.huge and "off" or string.format("%.1f dB",db)
end

function Mixer:change(i,d,coarse)
  if i=="in" and in_hidden() then
    return
  end
  if i=="in" or i=="out" then
    local db=self:io_db(i)
    if db<IO_MIN then
      db=IO_MIN -- from off (or below): the first step up lands on -60
      if d<0 then
        return
      end
      self:io_set(i,db)
      return
    end
    self:io_set(i,db+d*(coarse and IO_STEP[2] or IO_STEP[1]))
    return
  end
  local s=params:get("mixer_param")==1 and STEP.db or STEP.knob
  params:delta(self:param_id(i),d*(coarse and s[2] or s[1]))
end

local ORDER={1,2,3,4,5,6,7,8,"in","out"}

function Mixer:select_strip(s)
  if s=="in" or s=="out" then
    self.io=s
    self.io_track=TP_x
  else
    self.io=nil
    params:set("track",s)
  end
end

function Mixer:select(d)
  local order={}
  for _,s in ipairs(ORDER) do
    if s~="in" or not in_hidden() then
      table.insert(order,s)
    end
  end
  local cur=self:selected()
  local idx=1
  for i,s in ipairs(order) do
    if s==cur then
      idx=i
    end
  end
  self:select_strip(order[util.clamp(idx+d,1,#order)])
end

-- the help page (CTRL+H): this screen's keys
function Mixer:help_rows()
  return help_.mixer_rows(),"HELP mixer"
end

function Mixer:keyboard(k,v)
  if v==0 then
    return
  end
  local coarse=k:sub(1,6)=="SHIFT+"
  local base=coarse and k:sub(7) or k
  for i=1,8 do
    if base==tostring(i) or base==LOWER[i] then
      self:select_strip(i)
      self:change(i,base==LOWER[i] and -1 or 1,coarse)
      return
    end
  end
  if IO_KEYS[base]~=nil then
    local which,d=IO_KEYS[base][1],IO_KEYS[base][2]
    if which=="in" and in_hidden() then
      return
    end
    self:select_strip(which)
    self:change(which,d,coarse)
    return
  end
  local sel=self:selected()
  if k=="LEFT" then
    self:select(-1)
  elseif k=="RIGHT" then
    self:select(1)
  elseif k=="UP" or k=="SHIFT+UP" then
    self:change(sel,1,coarse)
  elseif k=="DOWN" or k=="SHIFT+DOWN" then
    self:change(sel,-1,coarse)
  elseif k=="TAB" and v==1 then
    params:set("mixer_param",params:get("mixer_param")%#PAGE_NAMES+1)
  elseif type(sel)=="number" and (k=="M" or k=="CTRL+M") and v==1 then
    params:set(sel.."mute",1-params:get(sel.."mute"))
    show_message((params:get(sel.."mute")==1 and "muted" or "unmuted").." track "..sel)
  elseif type(sel)=="number" and k=="SHIFT+M" and v==1 then
    toggle_solo(sel)
  end
end

function Mixer:enc(k,d)
  if k==2 then
    self:select(d>0 and 1 or -1)
  elseif k==3 then
    self:change(self:selected(),d>0 and 1 or -1,false)
  end
end

function Mixer:key(k,z)
end

-- left edge of strip n (1-8 tracks, 9 in, 10 out)
local function strip_left(n)
  return (n-1)*STRIP_W+(n>8 and GAP or 0)
end

function Mixer:redraw()
  self:vu_on()
  local sel=self:selected()
  -- header: page (or IN / OUT), selected track, its exact value
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  if type(sel)=="number" then
    screen.text(PAGE_NAMES[params:get("mixer_param")].."  T"..sel)
    screen.move(127,6)
    screen.text_right(params:string(self:param_id(sel)))
  else
    screen.text(sel=="in" and "AUDIO IN" or "OUTPUT")
    screen.move(127,6)
    screen.text_right(self:io_text(sel))
  end

  local top,bottom=9,56 -- bar area
  local h=bottom-top
  local hide_in=in_hidden()
  for n=1,10 do
    if n==9 and hide_in then
      goto next_strip
    end
    local left=strip_left((n==10 and hide_in) and 9 or n)
    local x=left+2
    local which=n==9 and "in" or (n==10 and "out" or nil)
    local muted=which==nil and params:get(n.."mute")==1
    local selected=(which or n)==sel
    if selected then
      screen.level(look.row_bg)
      screen.rect(left,8,STRIP_W,56)
      screen.fill()
    end
    -- value bar
    local raw
    if which~=nil then
      raw=util.linlin(IO_MIN,IO_MAX[which],0,1,math.max(self:io_db(which),IO_MIN))
    else
      raw=params:get_raw(self:param_id(n))
    end
    screen.level(muted and look.off or (selected and look.selected or look.graph))
    local y=bottom-raw*h
    screen.rect(x,y,2,bottom-y)
    screen.fill()
    -- left/right meters: tracks from the engine (dB), in/out from norns (0-64, as on its LEVELS page)
    screen.level(muted and 1 or 4)
    for c=1,2 do
      local frac
      if which=="in" then
        frac=(self.vu[c] or 0)/64
      elseif which=="out" then
        frac=(self.vu[c+2] or 0)/64
      else
        frac=util.linlin(-48,12,0,1,self.levels[n][c] or -48)
      end
      y=bottom-util.clamp(frac,0,1)*h
      screen.rect(x+3*c,y,2,bottom-y)
      screen.fill()
    end
    -- label: soloed track boxed, muted dim
    if which==nil and solo_track==n then
      screen.level(look.selected)
      screen.rect(x-1,57,9,7)
      screen.fill()
      screen.level(0)
    else
      screen.level(muted and look.off or (selected and look.selected or look.text))
    end
    screen.move(left+STRIP_W/2,63)
    screen.text_center(which or n)
    ::next_strip::
  end
  -- a dim line between the tracks and in/out
  screen.level(look.off)
  screen.rect(strip_left(9)-GAP/2,9,1,47)
  screen.fill()
end

return Mixer
