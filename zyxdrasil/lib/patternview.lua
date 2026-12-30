-- the Pattern settings screen: CTRL+P on the Pattern screen; CTRL+P again goes back to the pattern.
-- Shows the settings of the pattern in the highlighted slot, stored in the pattern itself
-- (pattern.follow, pattern.tempo, and pattern.midi_pc for patterns with their own MIDI instrument).
--   UP/DOWN, E2          select a row (PAGE UP/DOWN: PAGE_ROWS at a time)
--   LEFT/RIGHT, E3       change the value by one step (SHIFT: coarse)
--   + / _                add / take off one step
local patternview={}

local VISIBLE_ROWS=6

local function hex(n)
  return string.format("%02X",n)
end

-- headings are drawn but never selected. key: the pattern.follow field; midi: the pattern.midi_pc field;
-- ptn: a field of the pattern itself;
-- global: a setting for all patterns.
-- show(f,ptn): the row only appears when this is true for the pattern's follow table and the pattern.
local function off_or(v,off)
  return v==off and "off" or tostring(v)
end
local function midi_only(f,ptn)
  return ptn~=nil and ptn:has_midi_instrument()
end

local ROWS={
  {heading="follow action"},
  {key="a",label="action A",options=FOLLOW_ACTIONS},
  {key="a_row",label="  A: jump to row",min=1,max=255,coarse=16,format=hex,show=function(f) return f.a=="jump" end},
  {key="b",label="action B",options=FOLLOW_ACTIONS},
  {key="b_row",label="  B: jump to row",min=1,max=255,coarse=16,format=hex,show=function(f) return f.b=="jump" end},
  {key="chance",label="chance of A",min=0,max=100,coarse=10,format=function(v) return v.."%" end},
  {key="after",label="plays before acting",min=1,coarse=4,format=function(v) return "x"..v end}, -- max: FOLLOW_AFTER_MAX
  {heading="tempo"},
  -- off, or the BPM set when the pattern starts playing. From off, the first step up takes the tempo now.
  {ptn="tempo",label="tempo at start",min=PATTERN_TEMPO_MIN,max=PATTERN_TEMPO_MAX,coarse=10,format=function(v) return v==0 and "off" or v.." bpm" end},
  {heading="midi",show=midi_only},
  {midi="program",label="program",min=0,max=128,coarse=10,format=function(v) return program_text(v) end,show=midi_only},
  {midi="msb",label="bank msb (cc 0)",min=-1,max=127,coarse=10,format=function(v) return off_or(v,-1) end,show=midi_only},
  {midi="lsb",label="bank lsb (cc 32)",min=-1,max=127,coarse=10,format=function(v) return off_or(v,-1) end,show=midi_only},
  {heading="display"},
  {global="show_follow_summary",label="summary line (all)"},
}

function patternview:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function patternview:init()
  self.row=2 -- first row that isn't a heading
  self.top=1
end

function patternview:open()
  self:select_row(0)
end

function patternview:pattern()
  local n=track_patterns[TP_x][TP_y]
  return n~=0 and patterns[n] or nil
end

function patternview:midi_pc()
  local ptn=self:pattern()
  if ptn==nil then
    return nil
  end
  ptn.midi_pc=ptn.midi_pc or pattern_.default_midi_pc()
  return ptn.midi_pc
end

function patternview:follow()
  local ptn=self:pattern()
  if ptn==nil then
    return nil
  end
  ptn.follow=ptn.follow or pattern_.default_follow()
  return ptn.follow
end

-- the rows shown for the current pattern (jump rows only when their action is jump)
function patternview:rows()
  local f=self:follow() or pattern_.default_follow()
  local ptn=self:pattern()
  local rows={}
  for _,r in ipairs(ROWS) do
    if r.show==nil or r.show(f,ptn) then
      table.insert(rows,r)
    end
  end
  return rows
end

function patternview:select_row(d)
  local rows=self:rows()
  local n=util.clamp(self.row,1,#rows)
  repeat
    n=n+d
  until n<1 or n>#rows or rows[n].heading==nil
  if n>=1 and n<=#rows then
    self.row=n
  elseif rows[util.clamp(self.row,1,#rows)].heading~=nil then
    self.row=2
  end
  self.row=util.clamp(self.row,1,#rows)
  -- keep the selected row, and its heading where it fits, on screen
  local first=self.row
  if first>1 and rows[first-1].heading~=nil then
    first=first-1
  end
  if first<self.top then
    self.top=first
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
end

local function index_of(list,value)
  for i,v in ipairs(list) do
    if v==value then
      return i
    end
  end
  return 1
end

function patternview:value(r)
  if r.global=="show_follow_summary" then
    return show_follow_summary and "on" or "off"
  end
  if r.ptn~=nil then
    local ptn=self:pattern()
    return ptn~=nil and r.format(ptn[r.ptn] or 0) or ""
  end
  if r.midi~=nil then
    local pc=self:midi_pc()
    return pc~=nil and r.format(pc[r.midi] or pattern_.default_midi_pc()[r.midi]) or ""
  end
  local f=self:follow()
  if f==nil then
    return ""
  end
  local default=pattern_.default_follow()[r.key]
  local v=f[r.key]
  if v==nil then
    v=default
  end
  if r.options then
    return v
  end
  return r.format(v)
end

function patternview:change(r,d,coarse)
  if r==nil or r.heading~=nil then
    return
  end
  if r.global=="show_follow_summary" then
    show_follow_summary=d>0
    return
  end
  if r.ptn~=nil then
    local ptn=self:pattern()
    if ptn==nil then
      show_message("no pattern here")
      return
    end
    local v=ptn[r.ptn] or 0
    if v==0 then
      if d>0 then
        v=util.clamp(math.floor(clock.get_tempo()+0.5),r.min,r.max) -- off: start from the tempo now
      end
    else
      v=v+d*(coarse and r.coarse or 1)
      v=v<r.min and 0 or math.min(v,r.max) -- below the lowest: off
    end
    ptn[r.ptn]=v
    return
  end
  if r.midi~=nil then
    local pc=self:midi_pc()
    if pc==nil then
      show_message("no pattern here")
      return
    end
    local v=pc[r.midi] or pattern_.default_midi_pc()[r.midi]
    pc[r.midi]=util.clamp(v+d*(coarse and r.coarse or 1),r.min,r.max)
    return
  end
  local f=self:follow()
  if f==nil then
    show_message("no pattern here")
    return
  end
  local v=f[r.key]
  if v==nil then
    v=pattern_.default_follow()[r.key]
  end
  if r.options then
    f[r.key]=r.options[util.clamp(index_of(r.options,v)+d,1,#r.options)]
  else
    f[r.key]=util.clamp(v+d*(coarse and r.coarse or 1),r.min,r.max or FOLLOW_AFTER_MAX)
  end
end

function patternview:keyboard(k,v)
  if v==0 then
    return
  end
  local rows=self:rows()
  local r=rows[self.row]
  if k=="UP" then
    self:select_row(-1)
  elseif k=="DOWN" then
    self:select_row(1)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      for i=1,PAGE_ROWS do self:select_row(k=="PAGEUP" and -1 or 1) end
    end
  elseif k=="LEFT" then
    self:change(r,-1,false)
  elseif k=="RIGHT" then
    self:change(r,1,false)
  elseif k=="SHIFT+LEFT" then
    self:change(r,-1,true)
  elseif k=="SHIFT+RIGHT" then
    self:change(r,1,true)
  elseif k=="SHIFT+EQUAL" or k=="KPPLUS" then
    self:change(r,1,false)
  elseif k=="SHIFT+MINUS" or k=="KPMINUS" then
    self:change(r,-1,false)
  end
end

function patternview:enc(k,d)
  if k==2 then
    self:select_row(d>0 and 1 or -1)
  elseif k==3 then
    self:change(self:rows()[self.row],d>0 and 1 or -1,false)
  end
end

function patternview:key(k,z)
end

function patternview:redraw()
  local ptn=self:pattern()

  -- header: pattern and its instrument, then which slot it's in
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  local title="P--"
  if ptn~=nil then
    title="P"..hex(ptn.id)
    local inst=(ptn.instrument or 0)>0 and instruments[ptn.instrument] or nil
    if inst~=nil then
      title=title.." I"..instrument_.hex(inst.id)..(inst.name~="" and " "..inst.name or "")
    end
  end
  screen.text(look.left(1,title,"T"..TP_x.." "..hex(TP_y)))
  screen.move(127,6)
  screen.text_right("T"..TP_x.." "..hex(TP_y))

  local rows=self:rows()
  self.row=util.clamp(self.row,1,#rows)
  for i=self.top,math.min(#rows,self.top+VISIBLE_ROWS-1) do
    local r=rows[i]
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
      screen.move(127,y)
      screen.text_right(look.value(4,r.label,self:value(r)))
    end
  end
end

return patternview
