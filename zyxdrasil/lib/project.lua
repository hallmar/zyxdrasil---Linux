local Project={}

local gridmatrix_x={} -- create the matrix that has the coordinate grid for X
local gridmatrix_y={} -- create the matrix that has the coordinate grid for Y
local TP_y_rect = 1
local project_view_shift = 0
local last_pattern_no = 1

local function hex2(n)
  return string.format("%02X",n)
end

-- CTRL+SHIFT+C: the slot's pattern is copied to the lowest free number, and the copy takes its place
-- in the slot. The original stays wherever else it is placed. A playing or queued slot carries on
-- with the copy.
function Project.clone_slot(t,row)
  local from=track_patterns[t][row]
  local ptn=from~=0 and patterns[from] or nil
  if ptn==nil then
    show_message("nothing to clone")
    return
  end
  local n=pattern_.free_number()
  if n==nil then
    show_message("no free pattern")
    return
  end
  local c=ptn:clone(n)
  track_patterns[t][row]=n
  last_pattern_no=n
  c:parse_tli()
  if c.tli~=nil or c:is_empty() then
    show_message("cloned "..hex2(from).." > "..hex2(n))
  end
  -- a parse error keeps its own message
end
-- a pattern number exists when it has text or sits in a slot (CTRL+LEFT/RIGHT step through these)
local function pattern_exists(n)
  return n>=1 and n<=255 and not pattern_.is_free(n)
end

-- CTRL+LEFT/RIGHT: the nearest existing pattern number before (d=-1) or after (d=1) n; nil if none
function Project.step_pattern(n,d)
  local m=n+d
  while m>=1 and m<=255 do
    if pattern_exists(m) then
      return m
    end
    m=m+d
  end
end

-- CTRL+LEFT/RIGHT on a slot: the previous or next existing pattern. An empty slot gets the last
-- used one (or the first that exists). New patterns come from CTRL+SHIFT+RIGHT.
function Project.browse_slot(t,row,d)
  local cur=track_patterns[t][row]
  local n
  if cur==0 then
    n=pattern_exists(last_pattern_no) and last_pattern_no or Project.step_pattern(0,1)
  else
    n=Project.step_pattern(cur,d)
  end
  if n==nil then
    if cur==0 then
      show_message("no patterns: CTRL+SHIFT+RIGHT")
    else
      show_message(d<0 and "no earlier pattern" or "no later pattern")
    end
    return
  end
  track_patterns[t][row]=n
  tracks[t]:addPtn(n)
  last_pattern_no=n
end

-- CTRL+SHIFT+RIGHT: a new empty pattern (lowest free number, fresh settings) in the slot. The
-- pattern that was there stays wherever else it is placed.
function Project.new_slot_pattern(t,row)
  local n=pattern_.free_number()
  if n==nil then
    show_message("no free pattern")
    return
  end
  patterns[n]=pattern_:new{id=n}
  track_patterns[t][row]=n
  last_pattern_no=n
  show_message("new P"..hex2(n))
end

-- CTRL+SHIFT+BACKSPACE, twice within 2 seconds: the slot's pattern is deleted for good: it leaves
-- every slot that holds it (those tracks stop or dequeue) and its number is free again. Its
-- instrument stays.
local delete_armed=nil -- {n=pattern, until=time} after the first press
function Project.delete_slot_pattern(t,row)
  local n=track_patterns[t][row]
  if n==0 or patterns[n]==nil then
    show_message("no pattern here")
    return
  end
  if delete_armed==nil or delete_armed.n~=n or util.time()>delete_armed.until_time then
    delete_armed={n=n,until_time=util.time()+2}
    show_message("again: delete P"..hex2(n))
    return
  end
  delete_armed=nil
  local count=0
  for i=1,8 do
    for r,m in pairs(track_patterns[i] or {}) do
      if m==n then
        track_patterns[i][r]=0
        tracks[i]:slot_cleared(r)
        if queue_marks[i]==r then
          queue_marks[i]=nil
        end
        count=count+1
      end
    end
  end
  patterns[n]=nil
  show_message(string.format("deleted P%s (%d slot%s)",hex2(n),count,count==1 and "" or "s"))
end

TRIG_SHOW_TIME=0.1 -- seconds the pixel under a track number stays lit after the track triggers
ROW_NAME_MAX=4 -- characters in a row name (CTRL+N), shown right of the slots
SMALL_FONT={25,6} -- font face and size of the row numbers and names: tom-thumb, 3px wide letters (the rest: 1, 8)

track_patterns = {}          -- create the matrix that maps patterns to tracks. Just a 2D array with ID numbers. 
queue_marks = {}             -- SPACE on the Project screen: track -> marked row. CTRL+SPACE queues them all.
row_names = {}               -- CTRL+N on the Project screen: row -> name (up to ROW_NAME_MAX characters). Saved in project.json.

-- the row names for project.json: a JSON object keyed by row number (the table is sparse)
function Project.row_names_dump()
  local out={}
  for row,name in pairs(row_names) do
    if name~="" then
      out[tostring(row)]=name
    end
  end
  return out
end

-- the row names from project.json; an older project has none
function Project.row_names_load(data)
  row_names={}
  for k,name in pairs(type(data)=="table" and data or {}) do
    local row=tonumber(k)
    if row~=nil and row>=1 and row<=255 and type(name)=="string" and name~="" then
      row_names[row]=name:sub(1,ROW_NAME_MAX)
    end
  end
end

-- the key's character for a row name: letters (SHIFT: capitals), digits, space, - _ .
local function name_char(k)
  if k=="SPACE" then
    return " "
  elseif k=="MINUS" then
    return "-"
  elseif k=="SHIFT+MINUS" then
    return "_"
  elseif k=="DOT" then
    return "."
  elseif #k==1 and k:match("%w") then
    return k:lower()
  elseif k:sub(1,6)=="SHIFT+" and #k==7 and k:sub(7):match("%a") then
    return k:sub(7)
  end
end

-- launch quantize, in pulses: when a queued pattern (or queued stop) takes over, like Ableton's global quantization.
-- Boundaries count from when play was pressed. 24 pulses = 1 beat, 96 = 1 bar of 4/4.
-- "pattern end": a playing track switches when its pattern ends; an idle track starts on the next 96.
LAUNCH_QUANT_OPTIONS={"pattern end","none","6p","12p","24p","48p","96p","192p","384p","768p"}
LAUNCH_QUANT_PULSES={96,1,6,12,24,48,96,192,384,768}
LAUNCH_QUANT_DEFAULT=7 -- 96
transport_pulse=0 -- pulses since play was pressed

-- swing (PARAMS, global): the notes on the second 16th (or 8th) of each pair play late by whole
-- pulses. {pair length, delay} in pulses: the swung note lands at (pair/2+delay)/pair of the pair.
SWING_OPTIONS={"off","16th 58%","16th 67%","16th 75%","8th 54%","8th 58%","8th 63%","8th 67%","8th 71%","8th 75%"}
-- beat repeat (the grid: hold SHIFT and the slot pads become 6 repeats per track, track:beat_repeat).
-- Each track's repeat 1-6 in pulses (Track screen). Defaults: 1, 1/2, 1/3, 1/4, 1/6, 1/8 beat.
BEAT_REPEAT_COUNT=6
BEAT_REPEAT_DEFAULTS={24,12,8,6,4,3}
BEAT_REPEAT_MAX=96

-- a repeat length as shown: "6p 1/4", "48p 2 beats", "7p"
function beat_repeat_name(p)
  if 24%p==0 then
    return p.."p "..(p==24 and "1 beat" or "1/"..(24//p))
  elseif p%24==0 then
    return p.."p "..(p//24).." beats"
  end
  return p.."p"
end

SWING_STEPS={{12,0},{12,1},{12,2},{12,3},{24,1},{24,2},{24,3},{24,4},{24,5},{24,6}}

-- mark the slot for its track (one per track), or unmark it if it's already marked.
-- An empty slot marks a stop for that track.
function toggle_queue_mark(t,row)
  if queue_marks[t]==row then
    queue_marks[t]=nil
    show_message("unmarked track "..t)
    return
  end
  queue_marks[t]=row
  local n=0
  for _ in pairs(queue_marks) do n=n+1 end
  if track_patterns[t][row]==0 then
    show_message(string.format("T%d stop marked (%d)",t,n))
  else
    show_message(string.format("T%d P%02X marked (%d)",t,track_patterns[t][row],n))
  end
end

-- queue every marked slot together, then clear the marks. Returns how many were queued.
function queue_marked()
  local n=0
  for t,row in pairs(queue_marks) do
    tracks[t]:playPtn(row) -- an empty slot queues a stop
    n=n+1
  end
  queue_marks={}
  return n
end

-- queue/unqueue one slot (CTRL+SPACE with nothing marked, a grid slot). An empty slot queues a stop.
function queue_slot(t,row)
  tracks[t]:playPtn(row)
  if track_patterns[t][row]~=0 then
    show_message(" track "..t.." ptn "..string.format("%02X",track_patterns[t][row]).." queued")
  elseif tracks[t].queuedRow~=nil then
    show_message(" track "..t.." stop queued")
  else
    show_message(" dequeue "..t)
  end
end

-- the grid (lib/ggrid.lua) shows the slot rows the screen shows: rows view_shift()+1 to +6
function Project.view_shift()
  return project_view_shift
end

-- a grid slot puts the cursor there (row: 1-6, as shown)
function Project.grid_select(t,row)
  TP_y=project_view_shift+row
  TP_y_rect=row
  if TP_x~=t then
    params:set("track",t) -- sets TP_x, like LEFT/RIGHT
  end
  TP_x=t
end

-- the grid's UP/DOWN: the view scrolls one row (rows run 01-FF). The cursor stays on its slot,
-- unless that leaves the view: then it moves along with the view's edge.
function Project.grid_scroll(d)
  project_view_shift=util.clamp(project_view_shift+d,0,255-6)
  TP_y=util.clamp(TP_y,project_view_shift+1,project_view_shift+6)
  TP_y_rect=TP_y-project_view_shift
end

-- Magic numbers list:
-- 6 : this is the number of rows shown for the tracker in the display
-- 8 : this is the number of tracks
-- 256 : this is the number of patterns/rows that will be available overall.
-- Gridmatrix magic numbers: These are just hard coded offsets to center stuff and shift the UI around a bit.

function Project:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end
function Project:init()
  self.state=STATE_VTERM
  self.states={}
  self.ctrl_on=false
  self.shift_on=false
  self.alt_on=false
  self.meta_on=false
  self.norns_keyboard=0

  
  

  local x_resolution = 13 -- 2px between the columns
  local y_resolution = 9

  -- TODO: somehow store this track_patterns in the PSET for the script
  for i=1,8 do
    track_patterns[i] = {}     -- create a new row
    for j=1,256 do
      track_patterns[i][j] = 0
    end
  end

  

   for i=1,8 do
    if i == 1 then
    gridmatrix_x[i] = 8 -- right of the row numbers (small font), so a 4-character row name fits on the right
    else
      gridmatrix_x[i] = gridmatrix_x[i-1] + x_resolution --create a new row
    end
    dprint(gridmatrix_x[i])
  end
  for j=1,6 do
      if j == 1 then
        gridmatrix_y[j] = 11
      else
        gridmatrix_y[j] = gridmatrix_y[j-1] + y_resolution
      end
    end
  self.codes_keyboard={}
  for i,v in pairs(keyboard.codes) do
    self.codes_keyboard[v]=tonumber(i)
  end

end

-- the help page (hold CTRL+H): this screen's keys
function Project:help_rows()
  return help_.project_rows(),"HELP project"
end

function Project:keyboard(k,v)
  self:keyboard_inner(k,v)
end

-- naming a row (CTRL+N): typing goes into the name until ENTER, ESC or CTRL+N.
-- The arrows end it too, and then move as usual.
function Project:stop_naming()
  self.naming=nil
end

-- true when the key was used for the name
function Project:naming_key(k,v)
  if self.naming==nil then
    return false
  end
  local row=self.naming
  local name=row_names[row] or ""
  if k=="ENTER" or k=="ESC" or k=="CTRL+N" then
    if v==1 then
      self:stop_naming()
    end
    return true
  elseif k=="BACKSPACE" then
    if v>0 then
      name=name:sub(1,-2)
      row_names[row]=name~="" and name or nil
    end
    return true
  end
  local c=name_char(k)
  if c~=nil then
    if v==1 and #name<ROW_NAME_MAX then
      row_names[row]=name..c
    end
    return true
  end
  if k=="UP" or k=="DOWN" or k=="LEFT" or k=="RIGHT" then
    self:stop_naming()
  end
  return false
end

function Project:keyboard_inner(k,v)
  if self:naming_key(k,v) then
    do return end
  end
    if k=="TAB" then

    do return end
  elseif k=="CTRL+N" then -- name the cursor's row
    if v==1 then
      self.naming=TP_y
    end
    do return end
  elseif k=="CTRL+M" then
    if v==1 then
      params:set(TP_x.."mute",1-params:get(TP_x.."mute"))
      show_message((params:get(TP_x.."mute")==1 and "muted" or "unmuted").." track "..TP_x)
    end
    do return end
  elseif k=="SHIFT+M" then
    if v==1 then
      toggle_solo(TP_x)
    end
    do return end
  elseif k=="CTRL+UP" then
    if v==1 then
    -- change clade for the slot/pattern?
    end
    do return end
  elseif k=="CTRL+DOWN" then
    if v==1 then
    -- change clade? 
    end
    do return end
  elseif k=="CTRL+LEFT" then
    if v==1 then
      Project.browse_slot(TP_x,TP_y,-1)
    end
    do return end
  elseif k=="CTRL+RIGHT" then
    if v==1 then
      Project.browse_slot(TP_x,TP_y,1)
    end
    do return end
  elseif k=="CTRL+SHIFT+RIGHT" then
    if v==1 then
      Project.new_slot_pattern(TP_x,TP_y)
    end
    do return end
  elseif k=="CTRL+SHIFT+BACKSPACE" then
    if v==1 then
      Project.delete_slot_pattern(TP_x,TP_y)
    end
    do return end
  elseif k=="BACKSPACE" then
    if v==1 then
      track_patterns[TP_x][TP_y] = 0
      tracks[TP_x]:slot_cleared(TP_y) -- stop/dequeue it, so re-filling the slot doesn't bring it back
    end
    do return end
  elseif k=="SPACE" then
    if v==1 then
      toggle_queue_mark(TP_x,TP_y)
    end
    do return end
  elseif k=="DOWN" then
    if v>0 then -- held: the keyboard's repeats keep scrolling
      if(TP_y < 255) then -- rows run 01-FF (1-255)
        TP_y = TP_y + 1 --lower we go in tracker, higher the number.
        -- the highlight moves down; the view scrolls only when it's already on the bottom row
        -- (like UP, which scrolls only from the top row)
        if(TP_y_rect < 6) then
            TP_y_rect = TP_y_rect+1
        else
          project_view_shift = project_view_shift+1
        end
        -- print("TP_Y_rect: "..TP_y_rect)
        -- print("shift: "..project_view_shift)
      end
    end
    do return end
  elseif k=="UP" then
    if v>0 then -- held: the keyboard's repeats keep scrolling

      if(TP_y > 1) then
        TP_y = TP_y - 1 --this is the index for track_patterns, in other words the functional.
        --this below is for the UI itself, so the visual.
        if(TP_y_rect > 1) then
            TP_y_rect = TP_y_rect-1
        elseif(TP_y_rect == 1) then
            if(project_view_shift > 0) then
                project_view_shift = project_view_shift-1
            end
        end
      end 

    end
    do return end
  elseif k=="LEFT" then
    if v==1 then
      if(TP_x > 1) then
        TP_x = TP_x - 1
        params:set("track",TP_x)
      end
    end
    do return end
  elseif k=="RIGHT" then
    if v==1 then
      if(TP_x < 8) then
        TP_x = TP_x + 1
        params:set("track",TP_x)
      end
    end
    do return end
  elseif k=="CTRL+SHIFT+C" then
    if v==1 then
      Project.clone_slot(TP_x,TP_y)
    end
    do return end
  elseif k=="SHIFT+ENTER" then
    if v==1 then
    -- select pattern for playing
    end
    do return end
  elseif k=="SHIFT+P" then
    if v==1 then
    -- play/stop selected patterns
    end
    do return end
  end
  --self.states[self.state]:keyboard(k,v)
end

function Project:enc(k,d)
  tracks[TP_x]:enc(k,d)
end

function Project:key(k,z)
  tracks[TP_x]:key(k,z)
end

function Project:redraw() --TODO: make a sick UI
  -- draw tracker columns (redraw() in zyxdrasil.lua clears the screen before every frame)
  -- to get the current status of how far the pattern has played I need to call
  -- tracks[TP_x].cfgPtn.track[i] where i is the note number. Figure out what how many indices are in the table.
  -- marked slots (SPACE) get a dim background, drawn under the text
  for t,row in pairs(queue_marks) do
    local visible_row=row-project_view_shift
    if visible_row>=1 and visible_row<=6 then
      screen.level(4)
      screen.rect(gridmatrix_x[t],gridmatrix_y[visible_row],11,7)
      screen.fill()
    end
  end
  for i=1,track_count do
    -- every track's number (the slots below leave the level at 15): dark in a lit box when the track
    -- plays, dim with no box when it's muted, to stand out when playing live
    if params:get(i.."mute")==1 then
      screen.level(look.text)
    else
      screen.level(look.header)
      screen.rect(gridmatrix_x[i],1,11,7)
      screen.fill()
      screen.level(look.bar_text)
    end
    screen.move(gridmatrix_x[i]+5,7)
    screen.text_center(i)
    screen.stroke()
    for j=1,6 do
      screen.level(look.content)
      screen.move(gridmatrix_x[i]+5,gridmatrix_y[j]+6) --adding 5 and 6 to center with rect
      if track_patterns[i][j+project_view_shift] ~= 0 then -- if current pattern slot isn't a 0 (no pattern assigned)
        screen.text_center(string.format("%02X", track_patterns[i][j+project_view_shift])) --convert id to hex
      else
        screen.text_center("--")
      end
      
    end
    
  end
  -- the row numbers, once (drawn once per track before, the same text 8 times over itself),
  -- in the small font like the row names
  screen.level(look.content)
  screen.font_face(SMALL_FONT[1])
  screen.font_size(SMALL_FONT[2])
  for j=1,6 do
    screen.move(0,gridmatrix_y[j]+6)
    screen.text(string.format("%02X", j+project_view_shift))
  end
  screen.font_face(1)
  screen.font_size(8)
  -- draw indicators
  screen.stroke()
  screen.blend_mode(1)
  -- the cursor: a 1px box one pixel outside the slot, in the gaps around it. The half pixels put
  -- the line on whole pixels (on a whole number it would cover two half pixels and cut into the text).
  screen.rect(gridmatrix_x[TP_x]-0.5,gridmatrix_y[TP_y_rect]-0.5,12,8)
  screen.stroke()
  for i=1,track_count do --draw progress bar for the pattern playing, when its row is on screen
    local row=tracks[i].CurrentPtn
    local ptn=row~=nil and patterns[track_patterns[i][row]] or nil
    local visible_row=row~=nil and row-project_view_shift or 0
    if ptn~=nil and visible_row>=1 and visible_row<=6 then
      screen.level(15)
      screen.rect(gridmatrix_x[i],gridmatrix_y[visible_row],11*ptn.play_percent,7)
    end
  end
  -- a queued slot blinks on the beat (lit for the first half of each beat).
  -- With the transport stopped, the slot each track will start from blinks too.
  if clock.get_beats()%1<0.5 then
    for i=1,track_count do
      local t=tracks[i]
      local row=t.queuedRow -- a queued empty slot (a queued stop) blinks too
      if row==nil and params:get("play")==0 and t.CurrentPtn~=nil and track_patterns[i][t.CurrentPtn]~=0 then
        row=t.CurrentPtn
      end
      local visible_row=row~=nil and row-project_view_shift or 0
      if row~=nil and visible_row>=1 and visible_row<=6 then
        screen.level(15)
        screen.rect(gridmatrix_x[i],gridmatrix_y[visible_row],11,7)
      end
    end
  end
  screen.fill()
  screen.blend_mode(0)

  -- play state in the top-left corner, above the row numbers
  screen.level(15)
  if params:get("play")==1 then
    screen.move(1,1)
    screen.line(1,7)
    screen.line(5,4)
    screen.close()
    screen.fill()
  else
    screen.rect(1,2,4,4)
    screen.fill()
  end

  -- a pixel under each track number, lit for a moment whenever the track triggers. Muted tracks show nothing.
  local now=util.time()
  screen.level(15)
  for i=1,track_count do
    local t=tracks[i]
    if t.trig_time~=nil and now-t.trig_time<TRIG_SHOW_TIME and params:get(i.."mute")==0 then
      screen.rect(gridmatrix_x[i]+5,9,1,1)
    end
  end
  screen.fill()

  -- right edge: the row names (CTRL+N), in the small font. The row being named shows a blinking _
  -- while there's room.
  local blink=math.floor(clock.get_beats()*2)%2==0
  screen.font_face(SMALL_FONT[1])
  screen.font_size(SMALL_FONT[2])
  for j=1,6 do
    local row=j+project_view_shift
    local name=row_names[row] or ""
    if self.naming==row then
      screen.level(15)
      if blink and #name<ROW_NAME_MAX then
        name=name.."_"
      end
    else
      screen.level(look.content)
    end
    if name~="" then
      screen.move(128,gridmatrix_y[j]+6) -- the last letter's 1px spacing falls off the screen
      screen.text_right(name)
    end
  end
  screen.font_face(1)
  screen.font_size(8)
end

return Project
