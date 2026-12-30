-- the Track screen (CTRL+J). Shows the track params of the track the cursor is on.
-- The same params stay in PARAMETERS > EDIT > TRACK n, where they can be MIDI-mapped.
--   UP/DOWN, E2          select a row (PAGE UP/DOWN: PAGE_ROWS at a time)
--   LEFT/RIGHT, E3       change the value by one step (SHIFT: coarse)
--   + / _                add / take off one step
--   BACKSPACE            back to its default
--   CTRL+LEFT/RIGHT      previous / next track
--   CTRL+M               mute the track
--   retrig hold row:     hold RIGHT (or ENTER) to hold
local trackview={}

local VISIBLE_ROWS=6

-- headings are drawn but never selected. coarse: how many steps SHIFT moves.
local ROWS={
  {heading="level"},
  {param="db",label="volume",coarse=10},
  {param="mute",label="mute"},
  {param="mute_group",label="mute group"},
  {param="probability",label="probability",coarse=10},
  -- the track's own sends, pan and hold (track:own): "inst" leaves the field to the instrument
  {heading="own (inst: the instrument's)"},
  {param="own_reverb",label="reverb send",coarse=10},
  {param="own_delay",label="delay send",coarse=10},
  {param="own_flanger",label="flanger send",coarse=10},
  {param="own_pan",label="pan",coarse=10},
  {param="own_hold",label="hold",coarse=12},
  {heading="pitch"},
  {param="pitch",label="note",coarse=10},
  {param="transpose",label="transpose",coarse=12},
  {param="scale_mode",label="scale mode"},
  {param="root_note",label="root note",coarse=12},
  {heading="drum"},
  {param="retrig_add",label="activated retrig",coarse=4},
  {param="activate_dnr",label="retrig hold",hold=true},
  {heading="beat repeat"}, -- the grid: hold SHIFT, then a pad in this track's column
  {param="repeat1",label="repeat 1",coarse=6},
  {param="repeat2",label="repeat 2",coarse=6},
  {param="repeat3",label="repeat 3",coarse=6},
  {param="repeat4",label="repeat 4",coarse=6},
  {param="repeat5",label="repeat 5",coarse=6},
  {param="repeat6",label="repeat 6",coarse=6},
  {param="repeat_decay",label="decay",coarse=3},
  {param="repeat_pitch",label="pitch",coarse=12},
}

function trackview:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function trackview:init()
  self.row=2 -- first row that isn't a heading
  self.top=1
end

function trackview:open()
  self:release_hold()
end

function trackview:id(r)
  return TP_x..r.param
end

-- CTRL+SHIFT+M (lib/midilearn.lua): the row's setting of the selected track, and a name for it
function trackview:learn_target()
  local r=ROWS[self.row]
  if r==nil or r.param==nil then
    return nil
  end
  return self:id(r),"T"..TP_x.." "..r.label
end

-- let go of a retrig hold started from this screen
function trackview:release_hold()
  if self.holding~=nil then
    params:set(self.holding,0)
    self.holding=nil
  end
end

function trackview:select_row(d)
  local n=self.row
  repeat
    n=n+d
  until n<1 or n>#ROWS or ROWS[n].heading==nil
  if n>=1 and n<=#ROWS then
    self.row=n
  end
  -- keep the selected row, and its heading where it fits, on screen
  local first=self.row
  if first>1 and ROWS[first-1].heading~=nil then
    first=first-1
  end
  if first<self.top then
    self.top=first
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
end

function trackview:change(r,d,coarse)
  if r.hold then
    return
  end
  local id=self:id(r)
  if r.param=="mute" then
    params:set(id,d>0 and 1 or 0)
    return
  end
  params:delta(id,d*(coarse and (r.coarse or 1) or 1))
end

function trackview:browse(d)
  self:release_hold()
  params:set("track",util.clamp(TP_x+d,1,#tracks))
end

function trackview:keyboard(k,v)
  local r=ROWS[self.row]
  -- retrig hold follows the key: down holds, up lets go
  if r.hold and (k=="RIGHT" or k=="ENTER") then
    if v==1 then
      self.holding=self:id(r)
      params:set(self.holding,1)
    elseif v==0 then
      self:release_hold()
    end
    return
  end
  if v==0 then
    return
  end
  if k=="CTRL+M" then
    if v==1 then
      params:set(TP_x.."mute",1-params:get(TP_x.."mute"))
      show_message((params:get(TP_x.."mute")==1 and "muted" or "unmuted").." track "..TP_x)
    end
  elseif k=="BACKSPACE" then
    -- back to its default (an own row: "inst")
    if v==1 and not r.hold then
      local p=params:lookup_param(self:id(r))
      if p~=nil and p.set_default~=nil then
        p:set_default()
      end
    end
  elseif k=="CTRL+LEFT" then
    self:browse(-1)
  elseif k=="CTRL+RIGHT" then
    self:browse(1)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      self:release_hold()
      for i=1,PAGE_ROWS do self:select_row(k=="PAGEUP" and -1 or 1) end
    end
  elseif k=="UP" then
    self:release_hold()
    self:select_row(-1)
  elseif k=="DOWN" then
    self:release_hold()
    self:select_row(1)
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

function trackview:enc(k,d)
  if k==2 then
    self:release_hold()
    self:select_row(d>0 and 1 or -1)
  elseif k==3 then
    self:change(ROWS[self.row],d>0 and 1 or -1,false)
  end
end

function trackview:key(k,z)
end

-- "P03", "P03>05" while 05 is queued, "P--" when nothing plays
function trackview:pattern_text(t)
  local function slot(row)
    local p=row~=nil and track_patterns[t.id][row] or 0
    return (p~=nil and p~=0) and string.format("%02X",p) or nil
  end
  local now=params:get("play")==1 and slot(t.CurrentPtn) or nil
  if t.queuedRow~=nil then
    return "P"..(now or "--")..">"..(slot(t.queuedRow) or "stop")
  end
  return "P"..(now or "--")
end

function trackview:value(r)
  local id=self:id(r)
  if r.param=="mute" then
    return params:get(id)==1 and "on" or "off"
  elseif r.hold then
    return params:get(id)==1 and "HELD" or "hold RIGHT"
  end
  return params:string(id)
end

function trackview:redraw()
  local t=tracks[TP_x]

  -- header: track, loaded instrument, playing (and queued) pattern
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  local title="T"..TP_x
  local inst=t.loaded_inst~=nil and t.loaded_inst>0 and instruments[t.loaded_inst] or nil
  if inst~=nil then
    title=title.." I"..instrument_.hex(inst.id)
    if inst.name~="" then
      title=title.." "..inst.name
    end
  else
    title=title.." I--"
  end
  screen.text(look.left(1,title,self:pattern_text(t)))
  screen.move(127,6)
  screen.text_right(self:pattern_text(t))

  for i=self.top,math.min(#ROWS,self.top+VISIBLE_ROWS-1) do
    local r=ROWS[i]
    local y=8*(i-self.top+1)+7
    if r.heading~=nil then
      screen.level(look.label)
      screen.move(1,y)
      screen.text(r.heading)
      -- a filled 1px rect, not a line: a line straddles two pixel rows and draws dimmer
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

return trackview
