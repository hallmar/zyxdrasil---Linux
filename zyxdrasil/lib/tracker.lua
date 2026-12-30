-- the Pattern screen: the selected slot's pattern text, or (TAB) the sample of its instrument, or
-- (CTRL+O) the MIDI import page (lib/midiimport.lua)
local Tracker={}

function Tracker:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function Tracker:init()
  self.mode="vterm" -- "vterm", "sample" or "midi"
  self.midi=midiimport_:new()
end

-- the help page (CTRL+H): the shortcodes of this pattern's instrument
function Tracker:help_rows()
  return help_.pattern_rows(self:instrument()),"HELP pattern"
end

function Tracker:pattern()
  return patterns[track_patterns[TP_x][TP_y]]
end

-- the current instrument: the pattern's own, or the one its track has loaded
function Tracker:instrument()
  local ptn=self:pattern()
  local n=(ptn~=nil and (ptn.instrument or 0)>0) and ptn.instrument or tracks[TP_x].loaded_inst
  return instruments[n]
end

function Tracker:sample()
  local smp=instrument_.sample(self:instrument())
  if smp~=nil and smp.loaded then
    return smp
  end
end

function Tracker:keyboard(k,v)
  if k=="CTRL+O" then
    if v==1 then
      if self.mode=="midi" then
        self.mode="vterm"
      elseif self:pattern()~=nil then
        self.midi:open()
        self.mode="midi"
      end
    end
    return
  end
  if self.mode=="midi" then
    if k=="TAB" or self.midi:keyboard(k,v,self:pattern()) then
      self.mode="vterm"
    end
    return
  end
  if k=="TAB" then
    if v==1 then
      if self.mode=="sample" then
        self.mode="vterm"
        if self.sample_from~=nil then
          goto_screen(self.sample_from) -- it was opened from the Project screen (TAB on a slot)
        end
      elseif self:sample()~=nil then
        self.mode="sample"
      else
        show_message("no sample for this instrument")
      end
    end
    return
  end
  if self.mode=="sample" then
    local smp=self:sample()
    if k=="CTRL+M" or smp==nil then
      tracks[TP_x]:keyboard(k,v)
    else
      smp:keyboard(k,v)
    end
    return
  end
  tracks[TP_x]:keyboard(k,v)
end

function Tracker:enc(k,d)
  if self.mode=="midi" and k~=1 then -- E1 stays the track's volume
    self.midi:enc(k,d,self:pattern())
    return
  end
  if self.mode=="sample" and self:sample()~=nil then
    self:sample():enc(k,d)
    return
  end
  tracks[TP_x]:enc(k,d)
end

function Tracker:key(k,z)
  if k==1 then
    self.k1=z==1
  end
  if self.mode=="midi" and k~=1 and not self.k1 then -- K1 and K1+K2/K3 stay the track's (mute, play)
    if self.midi:key(k,z,self:pattern()) then
      self.mode="vterm"
    end
    return
  end
  if self.mode=="sample" and self:sample()~=nil then
    self:sample():key(k,z)
    return
  end
  tracks[TP_x]:key(k,z)
end

function Tracker:redraw()
  local smp=self.mode=="sample" and self:sample() or nil
  if self.mode=="midi" and self:pattern()~=nil then
    self.midi:redraw(self:pattern())
  elseif smp~=nil then
    shown_sample=smp
    smp:redraw()
  else
    self.mode="vterm"
    tracks[TP_x]:redraw() -- the pattern text (vterm)
  end
  screen.level(look.bar) -- the side strip, like a title bar
  screen.rect(0,8,6,66)
  screen.fill()
  screen.level(params:get("play")==0 and look.bar or 12) -- 12: playing
  screen.rect(0,0,6,7)
  screen.fill()
  screen.level(params:get("play")==0 and 1 or 0)
  screen.move(3,6)
  screen.text_center(TP_x)
  -- the pattern number, stacked: "P" and its two hex digits, "--" if the slot is empty
  local n=track_patterns[TP_x][TP_y] or 0
  local hex=n>0 and string.format("%02X",n) or "--"
  screen.level(0)
  screen.move(3,15)
  screen.text_center("P")
  screen.move(3,23)
  screen.text_center(hex:sub(1,1))
  screen.move(3,30)
  screen.text_center(hex:sub(2,2))
  -- play progress of this slot, filling top to bottom, like the Project screen
  local t=tracks[TP_x]
  local ptn=self:pattern()
  if ptn~=nil and params:get("play")==1 and t.CurrentPtn==TP_y then
    screen.level(look.content)
    screen.rect(1,34,4,math.floor(29*(ptn.play_percent or 0)+0.5))
    screen.fill()
  end
end

return Tracker
