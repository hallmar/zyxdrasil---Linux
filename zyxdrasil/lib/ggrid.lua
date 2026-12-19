-- the grid (16x8): launches patterns, mutes, solos, retrig holds, beat repeats and the transport.
-- Columns 1-8 are tracks 1-8. Rows 1-6 are the slot rows the Project screen shows: the grid
-- follows the screen's scroll, and UP/DOWN here scroll the screen.
--
--          1  2  3  4  5  6  7  8 | 9    10-14 15    16
--   1      slots, tracks 1-8      | row    .   NOTE  UP
--   2      slots                  | row    .   .     DOWN
--   3      slots                  | row    .   SHIFT PLAY
--   4      slots                  | row    .   MARK  GO
--   5      slots                  | row    .   THROW .
--   6      slots                  | row    .   .     .
--   7      mute T1-T8             | stop T1-T8
--   8      solo T1-T8             | retrig hold T1-T8
--
--   slot          tap: queue it (an empty slot queues a stop); the screen's cursor goes there.
--                 Hold MARK + tap: mark/unmark it (SPACE). Lit: playing 15, queued blinks on
--                 the beat, marked 8, holds a pattern 3.
--   SHIFT held    the slot pads are beat repeats: column = track, row = its repeat 1-6 (lengths on
--                 the Track screen). Hold one: the track repeats (track:beat_repeat); let go: it is
--                 back where it would have been. Repeat pads stay shown while one is held, so
--                 letting go of SHIFT doesn't end a repeat. Two on one track: the last pressed.
--                 Lit: dim while the track plays, bright while held.
--   THROW held    slot row 1 is delay throws, row 2 reverb throws, column = track (rows 3-6 do
--                 nothing). Hold a pad: the track's send opens to the throw level (FX screen);
--                 let go: back to the instrument's send. Like the repeat pads, the throw pads stay
--                 while one is held. Lit: dim while the track plays, bright while held.
--   row launch    queue that row on all 8 tracks (CTRL+SHIFT+SPACE). Lit if the row holds a pattern.
--   mute          toggle (CTRL+M). Lit = playing (not muted), off = muted.
--   solo          toggle (SHIFT+M). Lit = soloed.
--   stop          stop the track at the next launch (now, if the transport is stopped).
--                 Dim while the track plays, blinks while its stop is queued.
--   retrig hold   held = the track's retrig hold (drum tracks). Dim on drum tracks, bright while held.
--   PLAY          start/stop (CTRL+ENTER), only with SHIFT held. GO: queue the marked slots (CTRL+SPACE).
--   UP/DOWN       scroll one row; held, they keep scrolling.
-- The keyboard's marks and the grid's are the same, so marking on one and firing from the other works.
--
-- NOTE (column 15, row 1) switches to the note page and back. It plays the selected track live:
--
--          1 ... 12        | 13        14        15     16
--   1      notes           | velocity  track 1   NOTE   OCT up
--   2      notes           | (a fader: track 2   .      OCT down
--   3      notes           | 127 at    track 3   SHIFT  PLAY
--   4-6    notes           | the top,  ...       .      .
--   7      notes           | 1 at the  track 7   STAG   .
--   8      notes           | bottom)   track 8   ORTH   .
--
--   notes     ORTH: each row an octave C-B, the top row highest (8 octaves). STAG: like a piano, a
--             row of sharps over a row of naturals (4 octaves). The column is the note in both.
--             Drum and oilcan tracks: rows 1-2, columns 1-8 are the pattern digits 0-F (oilcan 0-6).
--             A note lasts while the pad is held (drum, oilcan and a few others play their length).
--             Lit: C bright, notes in the track's scale dim, held pads full.
--   velocity  the velocity of the pads, lit from the bottom up to it (v in dB: 127 = 0 dB)
--   track     the track the pads play (CTRL+1-8)
--   OCT       move every row an octave up or down
local GGrid={}

local SLOT_ROWS=6
local COL_ROW_LAUNCH=9
local COL_CONTROLS=16 -- UP, DOWN, PLAY, GO
local COL_CONTROLS2=15 -- SHIFT, MARK
local ROW_UP,ROW_DOWN,ROW_PLAY,ROW_GO=1,2,3,4 -- column 16
local ROW_SHIFT,ROW_MARK,ROW_THROW=3,4,5 -- column 15
local THROW_ROWS={"delay","reverb"} -- slot rows 1 and 2 while THROW is held
local ROW_MUTE,ROW_SOLO=7,8 -- columns 1-8
local ROW_STOP,ROW_RETRIG=7,8 -- columns 9-16
local ROW_NOTE=1 -- column 15, on both pages
-- the note page
local NOTE_COLS=12
local COL_VEL,COL_TRACKS=13,14
local ROW_STAG,ROW_ORTH=7,8 -- column 15
local ROW_OCT_UP,ROW_OCT_DOWN=1,2 -- column 16
local VELOCITIES={127,111,95,79,63,31,15,1} -- rows 1-8 of the velocity column
local SHARP={[1]=true,[3]=true,[6]=true,[8]=true,[10]=true} -- pitch classes on the sharps rows

-- the note page's settings, saved with the project
function GGrid.add_params()
  params:add_group("GRID NOTES",3)
  params:add_option("grid_note_layout","layout",{"orthogonal","staggered"},1)
  params:add_number("grid_note_velocity","velocity row",1,#VELOCITIES,1)
  params:add_number("grid_note_octave","octave shift",-3,3,0)
end

function GGrid:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function GGrid:init()
  self.g=grid.connect(1)
  self.mark_held=false
  self.shift_held=false
  self.repeat_held={} -- track -> the repeat rows held, in the order pressed (the last one plays)
  self.throw_held_mod=false -- THROW (column 15) held
  self.throw_pads={} -- "x,y" -> {track,kind}: throw pads held
  self.held={} -- "x,y" -> true while pressed (row launch, UP, DOWN light while held)
  self.retrig_held={} -- track -> true: retrig holds started here
  self.shown={} -- the levels last sent, so the grid is only refreshed when something changed
  self.note_mode=false -- the note page is shown
  self.note_pads={} -- "x,y" -> {t=track,h=live_on's handle,note=}: note pads held
  self.g.key=function(x,y,z) self:key(x,y,z) end
  clock.run(function()
    while true do
      clock.sleep(1/30)
      self:redraw()
    end
  end)
end

-- the beat's first half: queued things are lit, like on the Project screen
local function blink_on()
  return clock.get_beats()%1<0.5
end

local function playing()
  return params:get("play")==1
end

local function filled(t,row)
  local n=track_patterns[t][row]
  return n~=nil and n~=0 and patterns[n]~=nil
end

-- a track sounds a pattern right now
local function track_playing(t)
  local tr=tracks[t]
  return playing() and tr.CurrentPtn~=nil and filled(t,tr.CurrentPtn)
end

function GGrid:slot_level(t,row)
  local tr=tracks[t]
  -- queued, or (transport stopped) the slot the track will start from: blinks, like on the screen
  local waiting=tr.queuedRow==row or (not playing() and tr.CurrentPtn==row and filled(t,row))
  if waiting then
    return blink_on() and 12 or 2
  end
  if playing() and tr.CurrentPtn==row and filled(t,row) then
    return 15
  end
  if queue_marks[t]==row then
    return 8
  end
  return filled(t,row) and 3 or 0
end

-- the level of every key, [x][y]
function GGrid:levels()
  if self.note_mode then
    return self:note_levels()
  end
  local lv={}
  for x=1,16 do lv[x]={} for y=1,8 do lv[x][y]=0 end end
  lv[COL_CONTROLS2][ROW_NOTE]=4
  local shift=project_.view_shift()
  local repeats=self:repeat_layer()
  local throws=self:throw_layer()
  for t=1,8 do
    for r=1,SLOT_ROWS do
      if throws then
        if THROW_ROWS[r]~=nil then
          lv[t][r]=self.throw_pads[t..","..r]~=nil and 15 or (track_playing(t) and 4 or 1)
        end
      elseif repeats then
        lv[t][r]=self:repeat_is_held(t,r) and 15 or (track_playing(t) and 4 or 0)
      else
        lv[t][r]=self:slot_level(t,shift+r)
      end
    end
    lv[t][ROW_MUTE]=params:get(t.."mute")==0 and 10 or 0
    lv[t][ROW_SOLO]=solo_track==t and 10 or 0
    local tr=tracks[t]
    local stop_queued=tr.queuedRow~=nil and not filled(t,tr.queuedRow)
    if stop_queued then
      lv[8+t][ROW_STOP]=blink_on() and 12 or 0
    elseif track_playing(t) then
      lv[8+t][ROW_STOP]=4
    end
    if tr:type()==TYPE_DRUM then
      lv[8+t][ROW_RETRIG]=params:get(t.."activate_dnr")==1 and 15 or 4
    end
  end
  for r=1,SLOT_ROWS do
    local any=false
    for t=1,8 do any=any or filled(t,shift+r) end
    lv[COL_ROW_LAUNCH][r]=self.held[COL_ROW_LAUNCH..","..r] and 15 or (any and 3 or 0)
  end
  lv[COL_CONTROLS][ROW_PLAY]=playing() and 15 or 4
  lv[COL_CONTROLS][ROW_UP]=self.held[COL_CONTROLS..","..ROW_UP] and 15 or 4
  lv[COL_CONTROLS][ROW_DOWN]=self.held[COL_CONTROLS..","..ROW_DOWN] and 15 or 4
  lv[COL_CONTROLS][ROW_GO]=next(queue_marks)~=nil and 12 or 0
  lv[COL_CONTROLS2][ROW_SHIFT]=self.shift_held and 15 or 4
  lv[COL_CONTROLS2][ROW_MARK]=self.mark_held and 15 or 4
  lv[COL_CONTROLS2][ROW_THROW]=self.throw_held_mod and 15 or 4
  return lv
end

function GGrid:redraw()
  local g=self.g
  if g.device==nil then
    self.shown={} -- plugged in again later: send everything
    return
  end
  local lv=self:levels()
  local changed=false
  for x=1,16 do
    for y=1,8 do
      local k=x+16*(y-1)
      if self.shown[k]~=lv[x][y] then
        self.shown[k]=lv[x][y]
        g:led(x,y,lv[x][y])
        changed=true
      end
    end
  end
  if changed then
    g:refresh()
  end
end

function GGrid:key(x,y,z)
  if x<1 or x>16 or y<1 or y>8 then
    return
  end
  self.held[x..","..y]=z==1 or nil
  if x==COL_CONTROLS2 and y==ROW_NOTE then
    if z==1 then
      self:set_note_mode(not self.note_mode)
    end
    return
  end
  if self.note_mode then
    if self:note_key(x,y,z) then
      return
    end
    -- SHIFT and PLAY work as on the launcher; nothing else does here
    if not ((x==COL_CONTROLS2 and y==ROW_SHIFT) or (x==COL_CONTROLS and y==ROW_PLAY)) then
      return
    end
  end
  if x<=8 and y<=SLOT_ROWS then
    if z==1 and self:throw_layer() then
      self:throw_key(x,y,1) -- rows 3-6 do nothing while throws are shown
    elseif z==1 then
      if self:repeat_layer() then
        self:repeat_key(x,y,1)
      else
        self:slot(x,y)
      end
    else
      self:throw_key(x,y,0) -- letting go ends a throw or a repeat held on this pad, whatever is shown now
      self:repeat_key(x,y,0)
    end
  elseif x<=8 and y==ROW_MUTE then
    if z==1 then
      params:set(x.."mute",1-params:get(x.."mute"))
      show_message((params:get(x.."mute")==1 and "muted" or "unmuted").." track "..x)
    end
  elseif x<=8 and y==ROW_SOLO then
    if z==1 then toggle_solo(x) end
  elseif x==COL_ROW_LAUNCH and y<=SLOT_ROWS then
    if z==1 then
      local row=project_.view_shift()+y
      if row>255 then
        return -- rows run 01-FF
      end
      for i=1,8 do
        tracks[i]:playPtn(row)
      end
      show_message(string.format("queueing row %02X",row))
    end
  elseif x>8 and y==ROW_STOP then
    if z==1 then
      local t=x-8
      local was_playing=track_playing(t)
      tracks[t]:queue_stop()
      show_message(was_playing and ("T"..t.." stop queued") or ("stopped track "..t))
    end
  elseif x>8 and y==ROW_RETRIG then
    self:retrig(x-8,z)
  elseif x==COL_CONTROLS and y==ROW_PLAY then
    if z==1 then
      if not self.shift_held then
        show_message("hold SHIFT + PLAY") -- a stray tap doesn't stop the set
      elseif playing() then
        stop()
      else
        play()
      end
    end
  elseif x==COL_CONTROLS2 and y==ROW_SHIFT then
    self.shift_held=z==1
  elseif x==COL_CONTROLS and (y==ROW_UP or y==ROW_DOWN) then
    self:hold_scroll(y==ROW_UP and -1 or 1,z)
  elseif x==COL_CONTROLS2 and y==ROW_MARK then
    self.mark_held=z==1
  elseif x==COL_CONTROLS2 and y==ROW_THROW then
    self.throw_held_mod=z==1
  elseif x==COL_CONTROLS and y==ROW_GO then
    if z==1 then
      if next(queue_marks)~=nil then
        local n=queue_marked()
        show_message(" queued "..n.." track"..(n==1 and "" or "s"))
      else
        show_message("nothing marked")
      end
    end
  end
end

-- UP/DOWN: one row on press; held, it keeps scrolling after a moment, like a keyboard's key repeat.
-- The last one pressed wins; letting go of the other doesn't stop it.
local REPEAT_DELAY=0.4
local REPEAT_TIME=1/15
function GGrid:hold_scroll(d,z)
  if z==0 and self.scroll_dir~=d then
    return
  end
  if self.scroll_clock~=nil then
    clock.cancel(self.scroll_clock)
    self.scroll_clock=nil
    self.scroll_dir=nil
  end
  if z==1 then
    project_.grid_scroll(d)
    self.scroll_dir=d
    self.scroll_clock=clock.run(function()
      clock.sleep(REPEAT_DELAY)
      while true do
        project_.grid_scroll(d)
        clock.sleep(REPEAT_TIME)
      end
    end)
  end
end

-- a slot: mark it (MARK held) or queue it; the screen's cursor goes there either way
function GGrid:slot(t,y)
  local row=project_.view_shift()+y
  if row>255 then
    return -- rows run 01-FF; the screen can scroll past FF with the keyboard
  end
  project_.grid_select(t,y)
  if self.mark_held then
    toggle_queue_mark(t,row)
  else
    queue_slot(t,row)
  end
end

-- the slot pads' rows 1-2 are FX throws while THROW is held, or while any throw pad is held
function GGrid:throw_layer()
  return self.throw_held_mod or next(self.throw_pads)~=nil
end

-- a throw pad pressed (z 1) or let go (z 0): the track's delay (row 1) or reverb (row 2) send
-- opens while it's held (track:throw)
function GGrid:throw_key(t,r,z)
  local k=t..","..r
  if z==1 then
    if THROW_ROWS[r]~=nil and self.throw_pads[k]==nil then
      self.throw_pads[k]={t,THROW_ROWS[r]}
      tracks[t]:throw(THROW_ROWS[r],"grid"..r,true)
    end
  elseif self.throw_pads[k]~=nil then
    local p=self.throw_pads[k]
    self.throw_pads[k]=nil
    tracks[p[1]]:throw(p[2],"grid"..r,false)
  end
end

-- the slot pads are beat repeats while SHIFT is held, or while any repeat pad is held
function GGrid:repeat_layer()
  return self.shift_held or next(self.repeat_held)~=nil
end

function GGrid:repeat_is_held(t,r)
  for _,h in ipairs(self.repeat_held[t] or {}) do
    if h==r then
      return true
    end
  end
  return false
end

-- a repeat pad pressed (z 1) or let go (z 0). The last pressed pad still held plays; the track's
-- repeat only changes when that changes.
function GGrid:repeat_key(t,r,z)
  local held=self.repeat_held[t] or {}
  local before=held[#held]
  for i=#held,1,-1 do
    if held[i]==r then
      table.remove(held,i)
    end
  end
  if z==1 then
    table.insert(held,r)
  end
  self.repeat_held[t]=#held>0 and held or nil
  local now=held[#held]
  if now~=before then
    tracks[t]:beat_repeat(now~=nil and params:get(t.."repeat"..now) or nil)
  end
end

-- retrig hold follows the key, on drum tracks. Letting go always ends a hold started here.
function GGrid:retrig(t,z)
  if z==1 then
    if tracks[t]:type()==TYPE_DRUM then
      self.retrig_held[t]=true
      params:set(t.."activate_dnr",1)
    end
  elseif self.retrig_held[t] then
    self.retrig_held[t]=nil
    params:set(t.."activate_dnr",0)
  end
end

-- the note page -------------------------------------------------------------

function GGrid:set_note_mode(on)
  self.note_mode=on
  if not on then
    for k,_ in pairs(self.note_pads) do
      self:note_pad_off(k)
    end
  end
  show_message(on and ("grid: notes T"..TP_x) or "grid: patterns")
end

-- the pads follow the type the track's live notes play (track:live_type)
local function hex_type(t)
  local ty=tracks[t]:live_type()
  return ty==TYPE_DRUM or ty==TYPE_OILCAN
end

-- the note a pad plays for the selected track, as a pattern writes it (drum, oilcan: digit+1); nil:
-- no pad there
function GGrid:pad_note(x,y)
  if hex_type(TP_x) then
    if x>8 or y>2 then
      return nil
    end
    local digit=(y-1)*8+x-1
    if tracks[TP_x]:live_type()==TYPE_OILCAN and digit>6 then
      return nil
    end
    return digit+1
  end
  if x>NOTE_COLS then
    return nil
  end
  local pc=x-1
  local shift=params:get("grid_note_octave")
  local up=8-y -- 0 on the bottom row
  local note
  if params:get("grid_note_layout")==1 then
    note=12*(up+2+shift)+pc -- the bottom row is octave 1 (C1 = 24)
  else
    if (SHARP[pc]==true)~=(up%2==1) then
      return nil -- a sharp on a naturals row, or the other way
    end
    note=12*(up//2+3+shift)+pc -- the bottom pair is octave 2 (C2 = 36)
  end
  if note<0 or note>127 then
    return nil
  end
  return note
end

function GGrid:note_levels()
  local lv={}
  for x=1,16 do lv[x]={} for y=1,8 do lv[x][y]=0 end end
  local tr=tracks[TP_x]
  local hex=hex_type(TP_x)
  local li=tr:live_inst()
  local smp=nil
  if hex then
    smp=li~=nil and instruments[li]~=nil and instrument_.sample(instruments[li]) or (tr:type()==TYPE_DRUM and tr:sample() or nil)
  end
  for x=1,NOTE_COLS do
    for y=1,8 do
      local n=self:pad_note(x,y)
      if n~=nil then
        if self.note_pads[x..","..y]~=nil then
          lv[x][y]=15
        elseif hex then
          lv[x][y]=(smp==nil or (smp.cursors~=nil and n<=#smp.cursors)) and 5 or 1
        elseif n%12==0 then
          lv[x][y]=10
        else
          lv[x][y]=tr:note_in_scale(n)==n and 4 or 1
        end
      end
    end
  end
  local vel=params:get("grid_note_velocity")
  for y=1,8 do
    lv[COL_VEL][y]=y==vel and 12 or (y>vel and 5 or 0)
    lv[COL_TRACKS][y]=y==TP_x and 15 or (track_playing(y) and 4 or 2)
  end
  lv[COL_CONTROLS2][ROW_NOTE]=15
  lv[COL_CONTROLS2][ROW_SHIFT]=self.shift_held and 15 or 4
  lv[COL_CONTROLS2][ROW_STAG]=params:get("grid_note_layout")==2 and 15 or 4
  lv[COL_CONTROLS2][ROW_ORTH]=params:get("grid_note_layout")==1 and 15 or 4
  lv[COL_CONTROLS][ROW_OCT_UP]=self.held[COL_CONTROLS..","..ROW_OCT_UP] and 15 or 4
  lv[COL_CONTROLS][ROW_OCT_DOWN]=self.held[COL_CONTROLS..","..ROW_OCT_DOWN] and 15 or 4
  lv[COL_CONTROLS][ROW_PLAY]=playing() and 15 or 4
  return lv
end

-- a key on the note page; false: not one of its keys (SHIFT and PLAY go on to the launcher's)
function GGrid:note_key(x,y,z)
  if x<=NOTE_COLS then
    if z==1 then
      self:note_pad_on(x,y)
    else
      self:note_pad_off(x..","..y)
    end
  elseif x==COL_VEL then
    if z==1 then
      params:set("grid_note_velocity",y)
      show_message("velocity "..VELOCITIES[y])
    end
  elseif x==COL_TRACKS then
    if z==1 then
      params:set("track",y)
      show_message("grid: notes T"..y)
    end
  elseif x==COL_CONTROLS2 and (y==ROW_STAG or y==ROW_ORTH) then
    if z==1 then
      params:set("grid_note_layout",y==ROW_ORTH and 1 or 2)
      show_message(y==ROW_ORTH and "orthogonal" or "staggered")
    end
  elseif x==COL_CONTROLS and (y==ROW_OCT_UP or y==ROW_OCT_DOWN) then
    if z==1 then
      params:delta("grid_note_octave",y==ROW_OCT_UP and 1 or -1)
      show_message(string.format("octave %+d",params:get("grid_note_octave")))
    end
  else
    return false
  end
  return true
end

function GGrid:note_pad_on(x,y)
  local n=self:pad_note(x,y)
  if n==nil then
    return
  end
  local k=x..","..y
  self:note_pad_off(k) -- a pad pressed again before its release came
  local t=TP_x
  local vel=VELOCITIES[params:get("grid_note_velocity")] or 127
  self.note_pads[k]={t=t,h=tracks[t]:live_on(n,vel),note=n}
end

-- a held pad let go (the track and note it started, whatever the page shows now)
function GGrid:note_pad_off(k)
  local p=self.note_pads[k]
  if p==nil then
    return
  end
  self.note_pads[k]=nil
  tracks[p.t]:live_off(p.h)
end

return GGrid
