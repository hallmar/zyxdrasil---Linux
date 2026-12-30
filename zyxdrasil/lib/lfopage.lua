-- the LFO page: CTRL+I on the Instrument screen (CTRL+I again goes back). One LFO at a time, its
-- settings on the left, its shape and where it is on the right, with its speed under it. The shape
-- row goes on past the LFO shapes to the envelopes (AD, AHD, ADSR), which have their own rows.
--   UP/DOWN, E2          select a setting (PAGE UP/DOWN: PAGE_ROWS at a time)
--   LEFT/RIGHT, E3       change it (SHIFT: coarse)
--   CTRL+LEFT/RIGHT, 1-4 the LFO shown
local LfoPage={}

-- the rows, per kind (lfo_.kinds)
local ROWS_OF={
  {"target","shape","rate","amount","dir","mode"},
  {"target","shape","attack","decay","amount"},
  {"target","shape","attack","hold","decay","amount"},
  {"target","shape","attack","decay","sustain","release","amount"},
}
local ENV_FIELD={attack="atk",hold="hld",decay="dec",sustain="sus",release="rel"}
local function rows_of(l)
  return ROWS_OF[l.kind] or ROWS_OF[1]
end
-- the drawing: x, top, width, height
local SX,SY,SW,SH=88,10,39,38
-- where a row's value starts: 4 pixels past the widest label ("sustain", "release")
local VX=37

function LfoPage:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o.slot=1
  o.row=1
  return o
end

-- the fields this LFO can pick: none, then the type's targets that no other LFO uses
function LfoPage:choices(inst)
  local used={}
  for i,l in ipairs(inst.lfos) do
    if i~=self.slot and l.target~="" then
      used[l.target]=true
    end
  end
  local list={""}
  local get=function(field) return instrument_.value(inst,field) end
  for _,field in ipairs(lfo_.target_fields(inst.type)) do
    if not used[field] and not schema.unused(inst.type,get,field) then
      table.insert(list,field)
    end
  end
  return list
end

function LfoPage:value(inst,row)
  local l=inst.lfos[self.slot]
  local name=rows_of(l)[row]
  if name=="target" then
    if l.target=="" then
      return "none"
    end
    return schema.label_for(inst.type,function(field) return instrument_.value(inst,field) end,l.target)
  elseif name=="shape" then
    return lfo_.is_env(l) and (lfo_.kinds[l.kind].." env") or lfo_.shapes[l.shape]
  elseif name=="sustain" then
    return string.format("%d%%",l.sus)
  elseif ENV_FIELD[name]~=nil then
    return string.format("%d ms",l[ENV_FIELD[name]])
  elseif name=="rate" then
    return string.format("%d pls",l.rate)
  elseif name=="amount" then
    return string.format("%d%%",l.amount)
  elseif name=="dir" then
    return lfo_.dirs[l.dir]
  elseif name=="mode" then
    return lfo_.modes[l.mode]
  end
  return ""
end

-- the next rate in lfo_.rate_steps from r, in direction d
local function rate_step(r,d)
  local steps=lfo_.rate_steps
  if d>0 then
    for _,x in ipairs(steps) do
      if x>r then
        return x
      end
    end
    return steps[#steps]
  end
  for i=#steps,1,-1 do
    if steps[i]<r then
      return steps[i]
    end
  end
  return steps[1]
end

function LfoPage:change(inst,d,coarse)
  local l={}
  for k,x in pairs(inst.lfos[self.slot]) do
    l[k]=x
  end
  local name=rows_of(l)[self.row]
  if name=="target" then
    local list=self:choices(inst)
    local idx=1
    for i,field in ipairs(list) do
      if field==l.target then
        idx=i
      end
    end
    l.target=list[util.clamp(idx+d,1,#list)]
  elseif name=="shape" then
    -- the LFO shapes, then the envelopes; an LFO keeps its shape while it's an envelope
    local n=#lfo_.shapes
    local i=util.clamp((l.kind>1 and n+l.kind-1 or l.shape)+d,1,n+#lfo_.kinds-1)
    l.kind=i>n and i-n+1 or 1
    if i<=n then
      l.shape=i
    end
    self.row=util.clamp(self.row,1,#rows_of(l))
  elseif name=="sustain" then
    l.sus=util.clamp(l.sus+d*(coarse and 10 or 1),0,100)
  elseif ENV_FIELD[name]~=nil then
    local k=ENV_FIELD[name]
    local step=l[k]<100 and 5 or (l[k]<1000 and 10 or 50)
    l[k]=util.clamp(l[k]+d*step*(coarse and 10 or 1),0,lfo_.ENV_MS_MAX)
  elseif name=="rate" then
    if coarse then
      l.rate=rate_step(l.rate,d)
    else
      l.rate=util.clamp(l.rate+d,lfo_.RATE_MIN,lfo_.RATE_MAX)
    end
  elseif name=="amount" then
    l.amount=util.clamp(l.amount+d*(coarse and 10 or 1),-100,100)
  elseif name=="dir" then
    l.dir=util.clamp(l.dir+d,1,#lfo_.dirs)
  elseif name=="mode" then
    l.mode=util.clamp(l.mode+d,1,#lfo_.modes)
  end
  instrument_.set_lfo(inst,self.slot,l)
end

function LfoPage:select_slot(n)
  self.slot=util.clamp(n,1,lfo_.COUNT)
end

function LfoPage:keyboard(inst,k,v)
  if v==0 then
    return
  end
  local count=#rows_of(inst.lfos[self.slot])
  if k=="UP" then
    self.row=util.clamp(self.row-1,1,count)
  elseif k=="DOWN" then
    self.row=util.clamp(self.row+1,1,count)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      self.row=util.clamp(self.row+(k=="PAGEUP" and -PAGE_ROWS or PAGE_ROWS),1,count)
    end
  elseif k=="LEFT" then
    self:change(inst,-1,false)
  elseif k=="RIGHT" then
    self:change(inst,1,false)
  elseif k=="SHIFT+LEFT" then
    self:change(inst,-1,true)
  elseif k=="SHIFT+RIGHT" then
    self:change(inst,1,true)
  elseif k=="CTRL+LEFT" then
    self:select_slot(self.slot-1)
  elseif k=="CTRL+RIGHT" then
    self:select_slot(self.slot+1)
  elseif tonumber(k)~=nil and tonumber(k)>=1 and tonumber(k)<=lfo_.COUNT then
    self:select_slot(tonumber(k))
  end
  self.row=util.clamp(self.row,1,#rows_of(inst.lfos[self.slot]))
end

function LfoPage:enc(inst,k,d)
  if k==2 then
    self.row=util.clamp(self.row+(d>0 and 1 or -1),1,#rows_of(inst.lfos[self.slot]))
  elseif k==3 then
    self:change(inst,d>0 and 1 or -1,false)
  end
end

-- where the LFO is in its cycle (0-1), for drawing: from the transport start, or for the modes that
-- restart on notes from the last note of the track at the cursor, when it plays this instrument.
-- nil: a hold/once LFO that hasn't started, or a once LFO that has finished.
function LfoPage:phase(inst,l)
  local start=lfo_.reset_beat or 0
  local t=tracks~=nil and tracks[TP_x] or nil
  local note_beat=t~=nil and t.loaded_inst==inst.id and t.lfo_note_beat or nil
  if lfo_.is_env(l) then
    -- an envelope: how far through its drawing, from the last note; nil once it has finished
    if note_beat==nil then
      return nil
    end
    local sec=(clock.get_beats()-note_beat)*clock.get_beat_sec()
    local ph=sec/lfo_.env_time(l)
    return ph<1 and ph or nil
  end
  if l.mode>1 then
    if note_beat~=nil and note_beat>=start then
      start=note_beat
    elseif l.mode>2 then
      return nil
    end
  end
  local cycles=(clock.get_beats()-start)*24/l.rate
  if l.mode<=2 then
    return cycles-math.floor(cycles)
  elseif cycles>=1 then
    return l.mode==3 and 0.9999 or nil
  end
  return math.max(cycles,0)
end

-- the shape's height at phase ph, in screen y. An envelope is drawn over lfo_.env_time, with an
-- ADSR's note a quarter second past its attack and decay; turned over when the amount is below 0.
local function shape_y(l,ph)
  if lfo_.is_env(l) then
    local len=(l.atk+l.dec)/1000+0.25
    local e=lfo_.env_value(l,ph*lfo_.env_time(l),len) or 0
    if l.amount<0 then
      e=1-e
    end
    return SY+SH-1-e*(SH-2)
  end
  local s=lfo_.shape_value(l.shape,ph)
  if l.amount<0 then
    s=-s
  end
  if l.dir==2 then
    return SY+SH-1-(s+1)/2*(SH-2)
  end
  return SY+SH/2-s*(SH/2-1)
end

function LfoPage:redraw(inst)
  local l=inst.lfos[self.slot]
  -- header: instrument, then which LFO
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text("I"..instrument_.hex(inst.id).." LFO "..self.slot)
  screen.move(127,6)
  local marks=""
  for i=1,lfo_.COUNT do
    marks=marks..(inst.lfos[i].target~="" and "~" or "-")
  end
  screen.text_right(marks)

  local rows=rows_of(l)
  for row=1,#rows do
    local y=8*row+7
    local selected=row==self.row
    if selected then
      screen.level(look.row_bg)
      screen.rect(0,y-6,SX-3,8)
      screen.fill()
    end
    screen.level(selected and look.selected or look.text)
    screen.move(2,y)
    screen.text(rows[row])
    screen.move(VX,y)
    screen.text(look.fit(self:value(inst,row),SX-4-VX)) -- never into the drawing
  end

  -- the shape over one cycle, dimmed while the LFO has no target
  local on=l.target~=""
  screen.level(look.off)
  screen.rect(SX,SY,SW,SH)
  screen.stroke()
  screen.level(on and look.graph or look.off)
  for x=0,SW-1 do
    local y=shape_y(l,x/SW)
    if x==0 then
      screen.move(SX+x,y)
    else
      screen.line(SX+x,y)
    end
  end
  screen.stroke()
  -- where it is now
  local ph=on and self:phase(inst,l) or nil
  if ph~=nil then
    screen.level(15)
    screen.rect(SX+ph*SW-1,shape_y(l,ph)-1,3,3)
    screen.fill()
  end
  screen.level(on and look.text or look.label)
  screen.move(127,SY+SH+7)
  screen.text_right(lfo_.is_env(l) and string.format("%.2fs",lfo_.env_time(l)) or lfo_.speed_text(l.rate))
end

return LfoPage
