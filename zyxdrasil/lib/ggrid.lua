-- the grid (16x8): launches patterns, mutes, solos, retrig holds, beat repeats and the transport.
-- Columns 1-8 are tracks 1-8. Rows 1-6 are the slot rows the Project screen shows: the grid
-- follows the screen's scroll, and UP/DOWN here scroll the screen.
--
--          1  2  3  4  5  6  7  8 | 9    10-14 15    16
--   1      slots, tracks 1-8      | row    .   SHIFT PLAY
--   2      slots                  | row    .   MARK  GO
--   3      slots                  | row    .   THROW UP
--   4      slots                  | row    .   KNOB  DOWN
--   5      slots                  | row    .   MIXER .
--   6      slots                  | row    .   NOTE  .
--   7      mute T1-T8             | stop T1-T8
--   8      solo T1-T8             | retrig hold T1-T8
--
-- Column 15 rows 1, 4-6 and column 16 row 1 are the same on every page: SHIFT, the page buttons
-- (KNOB, MIXER, NOTE: that page; the lit one again: back here) and PLAY.
--
--   slot          tap: queue it (an empty slot queues a stop); the screen's cursor goes there.
--                 Hold MARK + tap: mark/unmark it (SPACE). Lit: playing 15, queued blinks on
--                 the beat, marked 8, holds a pattern 3.
--   SHIFT held    the slot pads are beat repeats: column = track, row = its repeat 1-6 (lengths on
--                 the Track screen). Hold one: the track repeats (track:beat_repeat); let go: it is
--                 back where it would have been. Repeat pads stay shown while one is held, so
--                 letting go of SHIFT doesn't end a repeat. Two on one track: the last pressed.
--                 Lit: dim while the track plays, bright while held.
--   THROW held    slot row 1 is delay throws, row 2 reverb throws, column = track; rows 3-6 punch
--                 knobs 1-4 of the track to the instrument's punch value while held. Hold a pad: the track's send opens to the throw level (FX screen);
--                 let go: back to the instrument's send. Like the repeat pads, the throw pads stay
--                 while one is held. Lit: dim while the track plays, bright while held.
--   row launch    queue that row on all 8 tracks (CTRL+SHIFT+SPACE). Lit if the row holds a pattern.
--   mute          toggle (CTRL+M). Lit = playing (not muted), off = muted.
--   solo          toggle (SHIFT+M). Lit = soloed.
--   stop          only with SHIFT held, so it isn't hit by accident: stop the track at the next
--                 launch (now, if the transport is stopped). Dim while the track plays, blinks
--                 while its stop is queued.
--   retrig hold   held = the track's retrig hold (drum tracks). Dim on drum tracks, bright while held.
--   PLAY          start/stop (CTRL+ENTER), only with SHIFT held. GO: queue the marked slots (CTRL+SPACE).
--   UP/DOWN       scroll one row; held, they keep scrolling.
-- The keyboard's marks and the grid's are the same, so marking on one and firing from the other works.
-- A hold (MARK, THROW, a throw, a repeat, retrig, UP/DOWN) ends when its key is let go, whatever page
-- is shown by then.
--
-- NOTE plays the selected track live:
--
--          1 ... 12        | 13        14        15     16
--   1      notes           | velocity  track 1   SHIFT  PLAY
--   2      notes           | (a fader: track 2   .      .
--   3      notes           | 127 at    track 3   .      OCT up
--   4      notes           | the top,  track 4   KNOB   OCT down
--   5      notes           | 1 at the  track 5   MIXER  .
--   6      notes           | bottom)   track 6   NOTE   .
--   7      notes           |           track 7   STAG   .
--   8      notes           |           track 8   ORTH   .
--
--   notes     ORTH: each row an octave C-B, the top row highest (8 octaves). STAG: like a piano, a
--             row of sharps over a row of naturals (4 octaves). The column is the note in both.
--             Drum and oilcan tracks: rows 1-2, columns 1-8 are the pattern digits 0-F (oilcan 0-6).
--             A note lasts while the pad is held (drum, oilcan and a few others play their length).
--             Lit: C bright, notes in the track's scale dim, held pads full.
--   velocity  the velocity of the pads, lit from the bottom up to it (v in dB: 127 = 0 dB)
--   track     the track the pads play (CTRL+1-8)
--   OCT       move every row an octave up or down
--
-- KNOB sets the selected track's knobs 1-4 (the same knob params as the arc, the Mixer and MIDI)
-- and its volume:
--
--          1 ... 12        | 13   14        15     16
--   1      knob 1          | .    track 1   SHIFT  PLAY
--   2      knob 2          | .    track 2   .      .
--   3      knob 3          | .    track 3   .      .
--   4      knob 4          | .    track 4   KNOB   .
--   5      volume          | .    track 5   MIXER  .
--   6-8    .               | .    track 6-8 NOTE   .
--
--   knob      12 steps, 0 % at the left, 100 % at the right: a tap sets it there. With SHIFT held the
--             two end pads move it one step down (column 1) or up (column 12). Lit up to its live
--             value, the pad at the value bright; dark when the knob does nothing on this instrument.
--   volume    the track's volume (v): -48, -36, -27, -21, -16, -12, -9, -6, -3, 0, +3, +6 dB;
--             SHIFT and the end pads move it 0.5 dB.
--   track     the track the page sets (CTRL+1-8)
--
-- MIXER: the volumes of all 8 tracks, rows 1-8 = tracks 1-8, each like the knob page's volume row.
-- A muted track's row is dim.
local GGrid={}

local SLOT_ROWS=6
local COL_ROW_LAUNCH=9
local COL_CONTROLS=16 -- PLAY, GO, UP, DOWN
local COL_CONTROLS2=15 -- SHIFT, MARK, THROW, the page buttons
local ROW_PLAY,ROW_GO,ROW_UP,ROW_DOWN=1,2,3,4 -- column 16
local ROW_SHIFT,ROW_MARK,ROW_THROW=1,2,3 -- column 15
local ROW_KNOB,ROW_MIXER,ROW_NOTE=4,5,6 -- column 15, on every page
local PAGE_OF={[ROW_KNOB]="knob",[ROW_MIXER]="mixer",[ROW_NOTE]="note"}
local PAGE_ROW={knob=ROW_KNOB,mixer=ROW_MIXER,note=ROW_NOTE}
local THROW_ROWS={"delay","reverb"} -- slot rows 1 and 2 while THROW is held
local PUNCH_ROW0=2 -- slot rows 3-6 while THROW is held: punches of knobs 1-4
local ROW_MUTE,ROW_SOLO=7,8 -- columns 1-8
local ROW_STOP,ROW_RETRIG=7,8 -- columns 9-16
-- the note page
local NOTE_COLS=12
local COL_VEL,COL_TRACKS=13,14
local ROW_STAG,ROW_ORTH=7,8 -- column 15
local ROW_OCT_UP,ROW_OCT_DOWN=3,4 -- column 16
local VELOCITIES={127,111,95,79,63,31,15,1} -- rows 1-8 of the velocity column
local SHARP={[1]=true,[3]=true,[6]=true,[8]=true,[10]=true} -- pitch classes on the sharps rows
-- the knob and mixer pages
local FADER_COLS=12
local ROW_VOLUME=5
local VOLUME_STEPS={-48,-36,-27,-21,-16,-12,-9,-6,-3,0,3,6} -- dB, columns 1-12
local VOLUME_FINE=0.5 -- dB, SHIFT + an end pad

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
  self.page="launch" -- the page shown: launch, note, knob or mixer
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
  local lv
  if self.page=="note" then
    lv=self:note_levels()
  elseif self.page=="knob" then
    lv=self:knob_levels()
  elseif self.page=="mixer" then
    lv=self:mixer_levels()
  else
    lv=self:launch_levels()
  end
  -- on every page
  for page,row in pairs(PAGE_ROW) do
    lv[COL_CONTROLS2][row]=self.page==page and 15 or 4
  end
  lv[COL_CONTROLS2][ROW_SHIFT]=self.shift_held and 15 or 4
  lv[COL_CONTROLS][ROW_PLAY]=playing() and 15 or 4
  return lv
end

local function blank()
  local lv={}
  for x=1,16 do lv[x]={} for y=1,8 do lv[x][y]=0 end end
  return lv
end

function GGrid:launch_levels()
  local lv=blank()
  local shift=project_.view_shift()
  local repeats=self:repeat_layer()
  local throws=self:throw_layer()
  for t=1,8 do
    for r=1,SLOT_ROWS do
      if throws then
        if THROW_ROWS[r]~=nil then
          lv[t][r]=self.throw_pads[t..","..r]~=nil and 15 or (track_playing(t) and 4 or 1)
        elseif tracks[t]:knob_position(r-PUNCH_ROW0)~=nil then
          -- rows 3-6: punches of knobs 1-4, dark where the knob does nothing on this instrument
          lv[t][r]=self.throw_pads[t..","..r]~=nil and 15 or 2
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
  lv[COL_CONTROLS][ROW_UP]=self.held[COL_CONTROLS..","..ROW_UP] and 15 or 4
  lv[COL_CONTROLS][ROW_DOWN]=self.held[COL_CONTROLS..","..ROW_DOWN] and 15 or 4
  lv[COL_CONTROLS][ROW_GO]=next(queue_marks)~=nil and 12 or 0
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
  if autosave_busy~=nil then
    autosave_busy() -- no recovery copy is written while the pads are played
  end
  self.held[x..","..y]=z==1 or nil
  if z==0 then
    self:release(x,y)
  end
  if x==COL_CONTROLS2 and PAGE_OF[y]~=nil then
    if z==1 then
      self:set_page(self.page==PAGE_OF[y] and "launch" or PAGE_OF[y])
    end
    return
  end
  if self.page~="launch" then
    local handled=(self.page=="note" and self:note_key(x,y,z)) or (self.page=="knob" and self:knob_key(x,y,z))
      or (self.page=="mixer" and self:mixer_key(x,y,z))
    if handled then
      return
    end
    -- SHIFT and PLAY work as on the launcher; nothing else does here
    if not ((x==COL_CONTROLS2 and y==ROW_SHIFT) or (x==COL_CONTROLS and y==ROW_PLAY)) then
      return
    end
  end
  if x<=8 and y<=SLOT_ROWS then
    if z==1 and self:throw_layer() then
      self:throw_key(x,y,1) -- rows 1-2 throws, rows 3-6 knob punches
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
    if z==1 and not self.shift_held then
      show_message("hold SHIFT + stop") -- a stray tap doesn't stop a track live
    elseif z==1 then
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

-- a key let go: holds started on the launcher end, whatever page is shown now (each does nothing
-- when it wasn't held)
function GGrid:release(x,y)
  if x<=8 and y<=SLOT_ROWS then
    self:throw_key(x,y,0)
    self:repeat_key(x,y,0)
  elseif x>8 and y==ROW_RETRIG then
    self:retrig(x-8,0)
  elseif x==COL_CONTROLS2 and y==ROW_SHIFT then
    self.shift_held=false
  elseif x==COL_CONTROLS2 and y==ROW_MARK then
    self.mark_held=false
  elseif x==COL_CONTROLS2 and y==ROW_THROW then
    self.throw_held_mod=false
  elseif x==COL_CONTROLS and (y==ROW_UP or y==ROW_DOWN) then
    self:hold_scroll(y==ROW_UP and -1 or 1,0)
  end
end

-- the page shown: launch, note, knob or mixer. Notes held on the note page end when it goes.
function GGrid:set_page(page)
  if self.page=="note" and page~="note" then
    for k,_ in pairs(self.note_pads) do
      self:note_pad_off(k)
    end
  end
  self.page=page
  local names={launch="grid: patterns",note="grid: notes T"..TP_x,knob="grid: knobs T"..TP_x,mixer="grid: mixer"}
  show_message(names[page])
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
-- Rows 3-6 punch knobs 1-4 of the track: the knob's field jumps to the instrument's punch value while
-- the pad is held (track:punch).
function GGrid:throw_key(t,r,z)
  local k=t..","..r
  if z==1 then
    if self.throw_pads[k]~=nil then
      return
    end
    if THROW_ROWS[r]~=nil then
      self.throw_pads[k]={t,THROW_ROWS[r]}
      tracks[t]:throw(THROW_ROWS[r],"grid"..r,true)
    elseif r>PUNCH_ROW0 and r<=PUNCH_ROW0+KNOB_COUNT then
      self.throw_pads[k]={t,"punch",r-PUNCH_ROW0}
      tracks[t]:punch(r-PUNCH_ROW0,"grid",true)
    end
  elseif self.throw_pads[k]~=nil then
    local p=self.throw_pads[k]
    self.throw_pads[k]=nil
    if p[2]=="punch" then
      tracks[p[1]]:punch(p[3],"grid",false)
    else
      tracks[p[1]]:throw(p[2],"grid"..r,false)
    end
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

-- the pads follow the type the track's live notes play (track:live_type)
local function hex_type(t)
  local ty=tracks[t]:live_type()
  return ty==TYPE_DRUM or ty==TYPE_OILCAN or tracks[t]:live_kit()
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
  local lv=blank()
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
  lv[COL_CONTROLS2][ROW_STAG]=params:get("grid_note_layout")==2 and 15 or 4
  lv[COL_CONTROLS2][ROW_ORTH]=params:get("grid_note_layout")==1 and 15 or 4
  lv[COL_CONTROLS][ROW_OCT_UP]=self.held[COL_CONTROLS..","..ROW_OCT_UP] and 15 or 4
  lv[COL_CONTROLS][ROW_OCT_DOWN]=self.held[COL_CONTROLS..","..ROW_OCT_DOWN] and 15 or 4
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

-- the knob page -------------------------------------------------------------

-- the column (1-12) a 0-1 position lights up to
local function fader_col(x)
  return util.round(util.clamp(x,0,1)*(FADER_COLS-1))+1
end

-- the volume column: the step nearest the track's volume
local function volume_col(db)
  local best,dist=1,math.huge
  for i,v in ipairs(VOLUME_STEPS) do
    if math.abs(v-db)<dist then
      best,dist=i,math.abs(v-db)
    end
  end
  return best
end

-- row y lit up to column col, the pad at col bright (dim: both darker)
local function fader(lv,y,col,dim)
  for x=1,col do
    lv[x][y]=x==col and (dim and 6 or 15) or (dim and 2 or 4)
  end
end

function GGrid:knob_levels()
  local lv=blank()
  local t=TP_x
  local tr=tracks[t]
  for k=1,KNOB_COUNT do
    local pos=tr:knob_position(k)
    if pos~=nil then
      fader(lv,k,fader_col(pos))
    end
  end
  fader(lv,ROW_VOLUME,volume_col(params:get(t.."db")))
  for y=1,8 do
    lv[COL_TRACKS][y]=y==t and 15 or (track_playing(y) and 4 or 2)
  end
  return lv
end

-- a volume pad of track t: column x's step, or with SHIFT held the end pads move it a little
function GGrid:volume_pad(t,x)
  local id=t.."db"
  if self.shift_held then
    if x==1 or x==FADER_COLS then
      params:set(id,params:get(id)+(x==1 and -VOLUME_FINE or VOLUME_FINE))
    end
  else
    params:set(id,VOLUME_STEPS[x])
  end
  show_message(string.format("T%d volume %.1f dB",t,params:get(id)))
end

-- knob k of the selected track to x (0-1). Setting the param to the value it already has does
-- nothing, while the live value may have moved since (a pattern start, an instrument): then it is
-- applied directly.
local function set_knob(t,k,x)
  local id=t.."knob"..k
  x=util.clamp(x,0,1)
  if math.abs(params:get(id)-x)<0.001 then
    tracks[t]:knob_moved(k)
  else
    params:set(id,x)
  end
end

-- a key on the knob page; false: not one of its keys (SHIFT and PLAY go on to the launcher's)
function GGrid:knob_key(x,y,z)
  local t=TP_x
  if x<=FADER_COLS and y<=KNOB_COUNT then
    if z==1 then
      local tr=tracks[t]
      local pos=tr:knob_position(y)
      if pos==nil then
        show_message(a_~=nil and a_:text(y) or ("T"..t.." K"..y.." nothing"))
        return true
      end
      if self.shift_held then
        if x==1 or x==FADER_COLS then
          set_knob(t,y,pos+(x==1 and -0.01 or 0.01))
        end
      else
        set_knob(t,y,(x-1)/(FADER_COLS-1))
      end
      show_message(a_~=nil and a_:text(y) or ("T"..t.." K"..y))
    end
  elseif x<=FADER_COLS and y==ROW_VOLUME then
    if z==1 then
      self:volume_pad(t,x)
    end
  elseif x<=FADER_COLS then
    -- rows 6-8: nothing yet
  elseif x==COL_TRACKS then
    if z==1 then
      params:set("track",y)
      show_message("grid: knobs T"..y)
    end
  else
    return false
  end
  return true
end

-- the mixer page ------------------------------------------------------------

function GGrid:mixer_levels()
  local lv=blank()
  for t=1,8 do
    fader(lv,t,volume_col(params:get(t.."db")),params:get(t.."mute")==1)
  end
  return lv
end

-- a key on the mixer page; false: not one of its keys (SHIFT and PLAY go on to the launcher's)
function GGrid:mixer_key(x,y,z)
  if x<=FADER_COLS then
    if z==1 then
      self:volume_pad(y,x)
    end
    return true
  end
  return false
end

return GGrid
