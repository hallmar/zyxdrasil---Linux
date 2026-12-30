-- the FX screen: CTRL+K on the Project screen; CTRL+K again goes back to the project.
-- The AUDIO IN / AUDIO OUT screens (lib/audiopages.lua) are
-- this one with their own rows, title and help.
-- Edits the shared reverb, the tape delay and the flanger. The rows are params (PARAMETERS > ZYXVERB,
-- AUDIO OUT and FLANGER), so they're saved with the project like before.
--   UP/DOWN, E2          select a row (PAGE UP/DOWN: PAGE_ROWS at a time)
--   LEFT/RIGHT, E3       change the value by one step (SHIFT: ten steps)
--   + / _                add / take off one step
--   BACKSPACE            back to the default
local fxview={}

local VISIBLE_ROWS=6

local function hz(v)
  if v>=1000 then
    return string.format("%.1f kHz",v/1000)
  end
  return string.format("%d Hz",math.floor(v+0.5))
end

local function pct(v)
  return string.format("%g%%",v)
end

-- 0.5 -> "0.5", 1 -> "1", 0.333.. -> "0.33"
local function short(v)
  local s=string.format("%.2f",v):gsub("0+$",""):gsub("%.$","")
  return s
end

-- delay time in seconds and in beats at the current tempo
local function delay_time(v)
  local b=v/clock.get_beat_sec()
  return string.format("%.2f s  %s beat%s",v,short(b),math.abs(b-1)<0.005 and "" or "s")
end

-- headings are drawn but never selected. id: the param; fmt: how its value reads (else the param's own text).
-- A row can also bring its own change(d) and reset() (AUDIO IN / OUT levels in dB, as on the Mixer).
-- A screen whose rows depend on a setting gives build(): it makes the rows again before each use,
-- and the selection stays on the row with the same id, or else the same key.
local ROWS={
  {heading="reverb"},
  {id="decay",label="decay",fmt=function(v) return string.format("%.1f s",v) end},
  {id="predelay",label="predelay",fmt=function(v) return string.format("%d ms",math.floor(v+0.5)) end},
  {id="shimmer",label="shimmer"},
  {id="damping",label="damping",fmt=hz},
  {id="input_lowpass_cutoff",label="input lowpass",fmt=hz},
  {id="input_highpass_cutoff",label="input highpass",fmt=hz},
  {id="input_diffusion_1",label="diffusion 1",fmt=pct},
  {id="input_diffusion_2",label="diffusion 2",fmt=pct},
  {id="tail_density",label="tail density",fmt=pct},
  {id="modulator_frequency",label="mod rate",fmt=function(v) return string.format("%.2f Hz",v) end},
  {id="modulator_depth",label="mod depth",fmt=function(v) return string.format("%.2f ms",v) end},
  {id="input_amount",label="input level",fmt=pct},
  {id="compressible",label="ducked by sidechain"},
  {id="reverb_throw",label="throw",fmt=pct},
  {heading="delay"},
  {id="delay_time",label="time",fmt=delay_time},
  {id="delay_feedback",label="feedback time",fmt=function(v) return string.format("%.1f s",v) end},
  {id="delay_throw",label="throw",fmt=pct},
  {id="delay_mode",label="mode"},
  {id="delay_type",label="type"},
  {id="delay_pitch",label="repeat pitch",only="pitch"},
  {id="delay_wow",label="wow and flutter"},
  {id="delay_saturation",label="saturation"},
  {id="delay_tone",label="repeat tone"},
  {heading="flanger"},
  {id="flanger_type",label="type"},
  {id="flanger_rate",label="rate",only="flanger"},
  {id="flanger_depth",label="depth",only="flanger"},
  {id="flanger_delay",label="delay",only="flanger"},
  {id="flanger_feedback",label="feedback",only="flanger"},
  {id="flanger_width",label="stereo width",only="flanger"},
  {id="chorus_depth",label="depth",only="chorus"},
  {id="ensemble_depth",label="depth",only="ensemble"},
  {id="flanger_level",label="level"},
}
-- the effects that idle until a track sends to them: the header shows whether they run
local RUNS={reverb="reverb_on",flanger="flanger_on",chorus="flanger_on",ensemble="flanger_on"}
fxview.ROWS=ROWS

-- the FX screen's rows as they are now: the flanger send's heading is its type (flanger, chorus,
-- ensemble) and only that type's rows are there; "repeat pitch" only with the delay's type pitch
function fxview.fx_rows()
  local kind=params:string("flanger_type")
  local delay=params:string("delay_type")
  local rows={}
  for _,r in ipairs(ROWS) do
    if r.heading=="flanger" then
      table.insert(rows,{heading=kind})
    elseif r.only==nil or r.only==kind or r.only==delay then
      table.insert(rows,r)
    end
  end
  return rows
end
fxview.TITLE="FX"

function fxview:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function fxview:init()
  self.row=2 -- first row that isn't a heading
  self.top=1
end

function fxview:open()
  self:rebuild()
  self:select_row(0)
end

-- rows made from a setting (build): make them again, keeping the selected row where it still is
function fxview:rebuild()
  if self.build==nil then
    return
  end
  local old=self.ROWS~=nil and self.ROWS[self.row] or nil
  self.ROWS=self.build()
  if old==nil then
    return
  end
  local found=nil
  for i,r in ipairs(self.ROWS) do
    if r.heading==nil and r.id==old.id then
      found=i
      break
    end
  end
  if found==nil and old.key~=nil then
    for i,r in ipairs(self.ROWS) do
      if r.heading==nil and r.key==old.key then
        found=i
        break
      end
    end
  end
  if found~=nil then
    self.row=found
  end
  self:select_row(0)
end

function fxview:select_row(d)
  local n=util.clamp(self.row,1,#self.ROWS)
  local step=d~=0 and d or 1 -- d=0 only moves off a heading
  if d~=0 or self.ROWS[n].heading~=nil then
    repeat
      n=n+step
    until n<1 or n>#self.ROWS or self.ROWS[n].heading==nil
  end
  if n>=1 and n<=#self.ROWS then
    self.row=n
  end
  -- keep the selected row, and its heading where it fits, on screen
  local first=self.row
  if first>1 and self.ROWS[first-1].heading~=nil then
    first=first-1
  end
  if first<self.top then
    self.top=first
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
end

function fxview:value(r)
  if r.fmt~=nil then
    return r.fmt(params:get(r.id))
  end
  return params:string(r.id)
end

function fxview:change(r,d)
  if r==nil or r.heading~=nil then
    return
  end
  if r.change~=nil then
    r.change(d)
    return
  end
  params:delta(r.id,d)
end

function fxview:reset(r)
  if r==nil or r.heading~=nil then
    return
  end
  if r.reset~=nil then
    r.reset()
    return
  end
  local p=params:lookup_param(r.id)
  if p.controlspec~=nil and p.controlspec.default~=nil then
    params:set(r.id,p.controlspec.default)
  elseif p.default~=nil then
    params:set(r.id,p.default) -- an option
  end
end

-- undo (CTRL+Z, CTRL+Y or CTRL+SHIFT+Z; also on the AUDIO IN and AUDIO OUT screens, each with steps
-- of its own): a row's value as it was before a key or an encoder changed it. A held key, or a run of
-- one key on one row within a second, is one step. A change from a MIDI controller, the arc or
-- PARAMETERS is no step. The norns' own output level (not the project's) is none either. Not kept
-- with the project.
local UNDO_MAX=64
local UNDO_RUN=1.0

local function undo_id(r)
  if r==nil or r.heading~=nil or r.id==nil or r.id=="output_level" or params.lookup[r.id]==nil then
    return nil
  end
  return r.id
end

-- runs fn, which may change row r, and keeps what the row was as a step
function fxview:undo_wrap(r,key,fn)
  local id=undo_id(r)
  if id==nil then
    fn()
    return
  end
  local before=params:get(id)
  fn()
  if params:get(id)==before then
    return
  end
  self.undo_past=self.undo_past or {}
  local t=util.time()
  if not (self.undo_key==key and self.undo_row==id and t-(self.undo_time or 0)<UNDO_RUN) then
    table.insert(self.undo_past,{id=id,v=before})
    if #self.undo_past>UNDO_MAX then
      table.remove(self.undo_past,1)
    end
  end
  self.undo_future={}
  self.undo_key,self.undo_row,self.undo_time=key,id,t
end

-- d -1: undo, 1: redo. The cursor goes to the row
function fxview:undo_step(d)
  local from=(d<0 and self.undo_past or self.undo_future) or {}
  local st=table.remove(from)
  while st~=nil and params.lookup[st.id]==nil do
    st=table.remove(from) -- a setting that is gone
  end
  if st==nil then
    show_message(d<0 and "nothing to undo" or "nothing to redo")
    return false
  end
  local to=d<0 and "undo_future" or "undo_past"
  self[to]=self[to] or {}
  table.insert(self[to],{id=st.id,v=params:get(st.id)})
  params:set(st.id,st.v)
  self.undo_key=nil
  self:rebuild()
  for i,r in ipairs(self.ROWS) do
    if r.id==st.id then
      self.row=i
      self:select_row(0)
    end
  end
  show_message(string.format("%s: %d to undo, %d to redo",d<0 and "undo" or "redo",#(self.undo_past or {}),#(self.undo_future or {})))
  return true
end

-- CTRL+SHIFT+M (lib/midilearn.lua): the row's setting, and a name for it
function fxview:learn_target()
  self:rebuild()
  local r=self.ROWS[self.row]
  if r==nil or r.heading~=nil or r.id==nil then
    return nil
  end
  return r.id,(self:section(self.row) or "").." "..(r.label or r.id)
end

function fxview:keyboard(k,v)
  if v==0 then
    return
  end
  if k=="CTRL+Z" or k=="CTRL+Y" or k=="CTRL+SHIFT+Z" then
    self:undo_step(k=="CTRL+Z" and -1 or 1)
    return
  end
  self:rebuild()
  local r=self.ROWS[self.row]
  local own=false
  self:undo_wrap(r,k,function()
    own=self.keys~=nil and r~=nil and r.heading==nil and self.keys(r,k,v)
    if own then
      return -- a key of this screen's own (AUDIO OUT: cutoff jumps)
    end
    self:keyboard_inner(r,k,v)
  end)
end

function fxview:keyboard_inner(r,k,v)
  if k=="UP" then
    self:select_row(-1)
  elseif k=="DOWN" then
    self:select_row(1)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      for i=1,PAGE_ROWS do self:select_row(k=="PAGEUP" and -1 or 1) end
    end
  elseif k=="LEFT" or k=="SHIFT+MINUS" or k=="KPMINUS" then
    self:change(r,-1)
  elseif k=="RIGHT" or k=="SHIFT+EQUAL" or k=="KPPLUS" then
    self:change(r,1)
  elseif k=="SHIFT+LEFT" then
    self:change(r,-10)
  elseif k=="SHIFT+RIGHT" then
    self:change(r,10)
  elseif k=="BACKSPACE" and v==1 then
    self:reset(r)
  end
end

function fxview:enc(k,d)
  self:rebuild()
  if k==2 then
    self:select_row(d>0 and 1 or -1)
  elseif k==3 then
    local r=self.ROWS[self.row]
    self:undo_wrap(r,"E3",function() self:change(r,d) end)
  end
end

function fxview:key(k,z)
end

-- the heading the row is under
function fxview:section(n)
  for i=n,1,-1 do
    if self.ROWS[i].heading~=nil then
      return self.ROWS[i].heading
    end
  end
end

function fxview:help_rows()
  if self.help~=nil then
    return self.help()
  end
  return help_.fx_rows(),"HELP fx"
end

-- a row's value as a small bar from the middle (bar="center": the param's range is centred on 0)
function fxview:center_bar(r,y)
  local p=params:lookup_param(r.id)
  local v=params:get(r.id)
  local half=math.max(math.abs(p.controlspec.minval),math.abs(p.controlspec.maxval))
  local mid,w=68,14
  screen.level(look.label)
  screen.rect(mid,y-5,1,5)
  screen.fill()
  local x=util.round(util.clamp(v/half,-1,1)*w)
  if x~=0 then
    screen.level(r==self.ROWS[self.row] and look.selected or look.graph)
    screen.rect(math.min(mid,mid+x),y-3,math.abs(x),2)
    screen.fill()
  end
end

function fxview:redraw()
  -- header: the screen's name, and whether the selected row's effect runs (the reverb and the
  -- flanger start when a track sends to them)
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text(self.TITLE)
  screen.move(127,6)
  self:rebuild()
  self.row=util.clamp(self.row,1,#self.ROWS)
  local sec=self:section(self.row)
  if RUNS[sec]~=nil then
    screen.text_right(sec..(params:get(RUNS[sec])==1 and " on" or " idle"))
  end

  for i=self.top,math.min(#self.ROWS,self.top+VISIBLE_ROWS-1) do
    local r=self.ROWS[i]
    local y=8*(i-self.top+1)+7
    if r.heading~=nil then
      screen.level(look.label)
      screen.move(1,y)
      screen.text(r.heading)
      local x=screen.text_extents(r.heading)+4
      screen.rect(x,y-3,127-x,1)
      screen.fill()
    else
      local selected=i==self.row
      if selected then
        screen.level(look.row_bg)
        screen.rect(0,y-6,128,8)
        screen.fill()
      end
      screen.level(selected and look.selected or look.text)
      screen.move(4,y)
      screen.text(r.label)
      if r.bar=="center" then
        self:center_bar(r,y)
      end
      screen.move(127,y)
      screen.text_right(look.value(4,r.label,self:value(r)))
    end
  end
end

return fxview
