-- a pattern: a vterm holding its text (parsed by TLI), an instrument number and follow-action settings.
-- pattern.lua stores no text and parses nothing itself.
local pattern={}

STATE_VTERM=1
STATE_SAMPLE=2
STATE_LOADSCREEN=3
STATE_CLADE=4

-- TYPE_* numbers live in lib/instrument_schema.lua

FOLLOW_ACTIONS={"next","prev","first","last","again","any","other","jump","stop","none"}

-- the tempo a pattern sets when it starts playing (Pattern settings): 0 = off
PATTERN_TEMPO_MIN=20
PATTERN_TEMPO_MAX=300

function pattern.default_follow()
  return {a="next",a_row=1,b="none",b_row=1,chance=100,after=1}
end

-- MIDI program change sent when the pattern starts: program 0 = off, 1-128 (sent as 0-127);
-- bank msb (cc 0) and lsb (cc 32): -1 = off, 0-127
function pattern.default_midi_pc()
  return {program=0,msb=-1,lsb=-1}
end

function pattern:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function pattern:init()
  self.play_percent=0
  self.instrument=self.instrument or 0 -- 0 = none: the track keeps whatever it has loaded
  self.follow=self.follow or pattern.default_follow()
  self.midi_pc=self.midi_pc or pattern.default_midi_pc()
  self.tempo=self.tempo or 0 -- BPM set when the pattern starts playing; 0 = off (track:apply_tempo)
  self.state=STATE_VTERM
  self.states={}
  table.insert(self.states,vterm_:new{id=self.id,on_save=function(x)
    local success=self:parse_tli()
    return success
  end})
  self.last_note=0
end

-- the track this pattern belongs to right now. self.id is the pattern number, not a track,
-- so track params must go through this. Prefers the selected track, then the first track
-- that has the pattern in a slot, then track 1.
function pattern:track_id()
  if TP_x~=nil and track_patterns[TP_x]~=nil then
    for _,n in pairs(track_patterns[TP_x]) do
      if n==self.id then
        return TP_x
      end
    end
  end
  for i=1,8 do
    if track_patterns[i]~=nil then
      for _,n in pairs(track_patterns[i]) do
        if n==self.id then
          return i
        end
      end
    end
  end
  return 1
end

-- the pattern's length in pulses as it plays on track t. An empty pattern on a track playing a clip
-- is as long as the clip's loop (track:clip_pulses), so the loop and the slot's progress, follow
-- actions and launches go round together; with no clip loaded it is its parsed length (a bar).
function pattern:pulses(t)
  if self.tli==nil then
    return 0
  end
  if self.tli.empty and t~=nil then
    local n=t:clip_pulses()
    if n~=nil then
      return n
    end
  end
  return self.tli.pulses or 0
end

-- the instrument type this pattern plays: its own instrument's, or its track's loaded one
function pattern:instrument_type()
  if self.instrument~=nil and self.instrument>0 and instruments[self.instrument]~=nil then
    return instruments[self.instrument].type
  end
  if tracks~=nil and tracks[self:track_id()]~=nil then
    return tracks[self:track_id()]:type()
  end
  return TYPE_MXSYNTHS
end

-- true when this pattern plays a kit: its instrument (or its track's loaded one) is an annad or a
-- bilun with kit on. Its digits 0-7 are then the kit's slots
function pattern:is_kit()
  if self.instrument~=nil and self.instrument>0 and instruments[self.instrument]~=nil then
    local inst=instruments[self.instrument]
    return schema.is_kit(inst.type,function(f) return instrument_.value(inst,f) end)
  end
  local tr=tracks~=nil and tracks[self:track_id()] or nil
  return tr~=nil and schema.is_kit(tr:type(),function(f) return tr:val(f) end) or false
end

-- drum, oilcan and kit patterns are digits, not notes: true and the highest digit (CTRL+B and
-- CTRL+SHIFT+UP/DOWN on the Pattern screen ask)
function pattern:hex()
  local it=self:instrument_type()
  if it==TYPE_DRUM then
    return true,15
  elseif it==TYPE_OILCAN then
    return true,6
  elseif self:is_kit() then
    return true,ANNAD_SLOTS-1
  end
  return false
end

-- cloning ---------------------------------------------------------------------

-- no text: nothing but spaces and blank lines (a # comment counts as text)
function pattern:is_empty()
  return self.states[STATE_VTERM]:get_text():match("^%s*$")~=nil
end

-- a number is free for a clone when it isn't placed in any slot and has no text
function pattern.is_free(n)
  for t=1,8 do
    if track_patterns[t]~=nil then
      for _,m in pairs(track_patterns[t]) do
        if m==n then
          return false
        end
      end
    end
  end
  return patterns[n]==nil or patterns[n]:is_empty()
end

-- the lowest free number 01-FF, or nil when all are taken
function pattern.free_number()
  for n=1,255 do
    if pattern.is_free(n) then
      return n
    end
  end
end

local function copy_table(t)
  local c={}
  for k,v in pairs(t or {}) do
    c[k]=v
  end
  return c
end

-- a new pattern n with this one's text (as it is in the editor), instrument, follow and
-- program change settings. Fresh editor history. Replaces whatever was stored at n.
-- Parse it after placing it in a slot.
function pattern:clone(n)
  local c=pattern:new{id=n}
  c.instrument=self.instrument or 0
  c.follow=copy_table(self.follow)
  c.midi_pc=copy_table(self.midi_pc)
  c.tempo=self.tempo or 0
  local vt=c.states[STATE_VTERM]
  vt.history={}
  vt:load_text(self.states[STATE_VTERM]:get_text())
  patterns[n]=c
  return c
end

-- program change is only for patterns with their own MIDI instrument
function pattern:has_midi_instrument()
  local inst=(self.instrument or 0)>0 and instruments[self.instrument] or nil
  return inst~=nil and inst.type==TYPE_MIDI
end

-- assign an instrument (Instrument screen, ENTER). Drum and oilcan read their text as hex, so re-parse.
function pattern:set_instrument(n)
  self.instrument=n or 0
  self:parse_tli()
end

-- read-only summary of the follow settings, e.g. "A:next B:stop 75% x2"
function pattern:follow_summary()
  local f=self.follow
  local function part(action,row)
    if action=="jump" then
      return "jump "..string.format("%02X",row or 1)
    end
    return action
  end
  return string.format("A:%s B:%s %d%% x%d",part(f.a,f.a_row),part(f.b,f.b_row),f.chance or 100,f.after or 1)
end

function pattern:load_text(text)
  self.states[STATE_VTERM]:load_text(text)
  self:parse_tli()
end

function pattern:parse_tli()
  dprint("parsing",self.id)
  local text=self.states[STATE_VTERM]:get_text()
  local tli_parsed=nil
  -- drum, oilcan, clip and kit (annad, bilun) patterns are parsed as hex numbers, the rest as notes
  local itype=self:instrument_type()
  local is_hex=itype==TYPE_DRUM or itype==TYPE_OILCAN or itype==TYPE_CLIP or self:is_kit()
  local t=self:track_id()
  -- '"' (the note before, again) is written out first: the parser has no such word
  tli_parsed,err=tli:parse_tli(patternops_.expand_repeats(text),is_hex)
  if err~=nil then
    print("error: "..err)
    local foo=string.split(err,":")
    show_message(foo[#foo])
    do return end
  end
  -- a clip needs no notes: an empty pattern is as long as the clip's loop (pattern:pulses), or one
  -- bar (p96) without a clip, so the slot plays and its follow action comes round
  tli_parsed.empty=#(tli_parsed.track or {})==0
  if itype==TYPE_CLIP and (tli_parsed.pulses or 0)<=0 then
    tli_parsed.pulses=96
  end
  self.tli=tli_parsed
  self.track={}
  for i,v in ipairs(tli_parsed.track) do
    if self.track[v.start]==nil then
      self.track[v.start]={}
    end
    table.insert(self.track[v.start],v)
  end
  -- update the meta (header lines can set the remaining track params and global params)
  if self.tli.meta~=nil then
    for k,v in pairs(self.tli.meta) do
      local id=params.name_to_id[k]
      if id~=nil then
        id=id:gsub('^%d+','')
      end
      if params.name_to_id[k]~=nil and params.id_to_name[t..id]~=nil then
        local ok,err=pcall(function()
          dprint("setting "..t..id.." = "..v)
          params:set(t..id,v)
        end)
        if not ok then
          show_message("error setting "..params.id_to_name[t..id])
        end
      elseif params.id_to_name[k]~=nil then
        local ok,err=pcall(function()
          dprint("setting "..k.." = "..v)
          params:set(k,v)
        end)
        if not ok then
          show_message("error setting "..k)
        end
      elseif params.id_to_name[t..k]~=nil then
        local ok,err=pcall(function()
          dprint("setting "..t..k.." = "..v)
          params:set(t..k,v)
        end)
        if not ok then
          show_message("error setting "..t..k)
        end
      end
    end
    show_message(string.format("parsed pattern %02X",self.id),1)
  end
  -- add flag to turn off on notes
  self.flag_parsed=true

  return true
end

-- TAB, CTRL+O and CTRL+I are handled by the screens; the pattern only edits its text
function pattern:keyboard(k,v)
  local t=self:track_id()
  if k=="CTRL+SHIFT+UP" or k=="CTRL+SHIFT+DOWN" then
    if v>0 then
      -- the line's notes (the marked lines') a semitone (drum, oilcan: a digit) up or down; CTRL+S
      -- applies it, as typing does
      local it=self:instrument_type()
      if it==TYPE_CLIP then
        show_message("clip: no notes to move")
      else
        local hex,top=self:hex()
        self.states[STATE_VTERM]:semitone(k=="CTRL+SHIFT+UP" and 1 or -1,hex,top)
      end
    end
    do return end
  end
  if k=="CTRL+M" then
    if v==1 then
      params:set(t.."mute",1-params:get(t.."mute"))
      show_message((params:get(t.."mute")==1 and "muted" or "unmuted").." track "..t)
    end
    do return end
  end
  self.states[STATE_VTERM]:keyboard(k,v)
end

return pattern
