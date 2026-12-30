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
  Project.note_clone(t,row,n) -- the slot takes the copy, as a step for CTRL+Z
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
-- pattern that was there stays wherever else it is placed. When the slot already holds an empty
-- pattern, CTRL+SHIFT+RIGHT takes the next free number above it and CTRL+SHIFT+LEFT the next below, so
-- presses count up or down (the one left behind is free again, so the lowest free would flip between
-- two numbers).
function Project.new_slot_pattern(t,row,d)
  d=d or 1
  local cur=track_patterns[t][row] or 0
  local n
  if cur~=0 and patterns[cur]~=nil and patterns[cur]:is_empty() then
    local m=cur+d
    while m>=1 and m<=255 and not pattern_.is_free(m) do
      m=m+d
    end
    if m<1 or m>255 then
      show_message(d>0 and "no free pattern above" or "no free pattern below")
      return
    end
    n=m
  elseif d<0 then
    show_message("CTRL+SHIFT+RIGHT: new pattern")
    return
  else
    n=pattern_.free_number()
  end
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

-- selecting, copying, cutting and pasting slots. SHIFT+arrows grow a box from where the cursor was
-- (self.sel) to the cursor; plain arrows or ESC drop it. CTRL+C/X take the box (or the cursor's slot)
-- into the clipboard, CTRL+V puts it down with its top-left on the cursor, over whatever is there,
-- empty slots too. CTRL+SHIFT+V puts down copies: each pattern in it gets a new number once (the
-- same pattern twice stays one pattern). Whole rows (all 8 tracks) take their row names along and
-- paste from track 1. CTRL+Z undoes a cut, a paste or a BACKSPACE, the last first.
local clipboard=nil -- {w=tracks,h=rows,cells[dx][dy]=pattern number,names[dy]=row name (whole rows)}
local edits={} -- the undo list: {what=,cells={{t,row,old,new}},names={{row,old,new}},created={numbers}}
-- (rows moved: {what=,map=,fill=,follow=}, see permute)
local redos={} -- what CTRL+Z took back, for CTRL+Y; any new edit empties it
local EDITS_MAX=32
local ROWS=255

local function area_name(t1,t2,r1,r2)
  local tr=t1==t2 and ("T"..t1) or ("T"..t1.."-"..t2)
  local rr=r1==r2 and hex2(r1) or (hex2(r1).."-"..hex2(r2))
  return tr.." "..rr
end

-- a slot gets a pattern number (0: empty). Emptied, its track stops or dequeues it, like BACKSPACE.
local function set_slot(t,row,n)
  track_patterns[t][row]=n
  if n==0 then
    tracks[t]:slot_cleared(row)
  else
    tracks[t]:addPtn(n)
  end
end

-- the slots and row names an edit changes, as an entry for the undo list (empty changes leave none)
local function apply(what,cells,names,created)
  local e={what=what,cells={},names={},created=created or {}}
  for _,c in ipairs(cells) do
    local t,row,n=c[1],c[2],c[3]
    local old=track_patterns[t][row]
    if old~=n then
      set_slot(t,row,n)
      table.insert(e.cells,{t,row,old,n})
    end
  end
  for _,c in ipairs(names or {}) do
    local row,name=c[1],c[2]
    local old=row_names[row]
    if old~=name then
      row_names[row]=name
      table.insert(e.names,{row,old,name})
    end
  end
  if #e.cells>0 or #e.names>0 or #e.created>0 then
    table.insert(edits,e)
    redos={}
    if #edits>EDITS_MAX then
      table.remove(edits,1)
    end
  end
  return e
end

-- CTRL+SHIFT+C (Project.clone_slot): the copy n takes the slot
function Project.note_clone(t,row,n)
  apply("clone",{{t,row,n}},nil,{n})
end

-- whole rows moved -------------------------------------------------------------
-- INSERT, CTRL+DELETE, ALT+UP/DOWN and CTRL+D work on whole rows, all 8 tracks (from Zyxi's
-- lua/edits.lua). The row's name goes along, and so does what points at a row: a slot that plays or
-- waits keeps doing so in its new place, a mark stays on its slot, and a follow action's "jump to row"
-- follows the row it meant.

local function row_content(r)
  local c={cells={},name=row_names[r]}
  for t=1,8 do
    c.cells[t]=track_patterns[t][r] or 0
  end
  return c
end

-- every row r goes to map[r] (nil: it goes away); a row nothing comes to takes fill[r], or is empty.
-- follow: the cursor and the box go along too. It gives back the map and the fill that take it all back.
local function permute(self,map,fill,follow)
  local rows,inv,lost={},{},{}
  for r=1,ROWS do
    local c=row_content(r)
    if map[r]~=nil then
      rows[map[r]]=c
      inv[map[r]]=r
    else
      lost[r]=c
    end
  end
  -- a row that goes away: a track that plays it or waits for it lets go of it first
  for r,_ in pairs(lost) do
    for t=1,8 do
      if tracks[t]~=nil then
        tracks[t]:slot_cleared(r)
      end
      if queue_marks[t]==r then
        queue_marks[t]=nil
      end
    end
  end
  for r=1,ROWS do
    local c=rows[r] or (fill~=nil and fill[r]) or {cells={}}
    for t=1,8 do
      track_patterns[t][r]=c.cells[t] or 0
    end
    row_names[r]=c.name
  end
  local function to(r)
    if r==nil then
      return nil
    end
    return map[r] or r
  end
  for t=1,8 do
    local tr=tracks[t]
    if queue_marks[t]~=nil then
      queue_marks[t]=to(queue_marks[t])
    end
    if tr~=nil then
      for _,k in ipairs({"CurrentPtn","PtnStart","queuedRow","pc_row","tempo_row","clip_row","round_row"}) do
        if tr[k]~=nil and tr[k]>=1 then -- (queuedRow 0 is a queued stop)
          if lost[tr[k]]~=nil then
            tr[k]=nil -- its row went away
          else
            tr[k]=to(tr[k])
          end
        end
      end
    end
  end
  for _,p in pairs(patterns) do
    if type(p.follow)=="table" then
      for _,k in ipairs({"a_row","b_row"}) do
        local r=tonumber(p.follow[k])
        if r~=nil and map[r]~=nil then
          p.follow[k]=map[r]
        end
      end
    end
  end
  lap_.rows_moved(map)
  if follow then
    self:goto_row(to(TP_y))
    if self.sel~=nil then
      self.sel.row=to(self.sel.row)
    end
  end
  return inv,lost
end

local function move_rows(self,what,map,follow,ends)
  local inv,lost=permute(self,map,nil,follow)
  local last=edits[#edits]
  if ends~=nil and last~=nil and last.ends~=nil and last.ends[3]==ends[1] and last.ends[4]==ends[2] then
    -- the same rows carried one further: one step to undo, back to where they started
    local m={}
    for r=1,ROWS do
      m[r]=last.map[inv[r]]
    end
    last.map=m
    last.ends={last.ends[1],last.ends[2],ends[3],ends[4]}
    if last.ends[1]==last.ends[3] then
      table.remove(edits) -- and back where they were: nothing to undo
    end
  else
    table.insert(edits,{what=what,map=inv,fill=lost,follow=follow,ends=ends})
    if #edits>EDITS_MAX then
      table.remove(edits,1)
    end
  end
  redos={}
end

local function row_empty_at(r)
  for t=1,8 do
    if (track_patterns[t][r] or 0)~=0 then
      return false
    end
  end
  return row_names[r]==nil
end

local function rows_word(r1,r2)
  return r1==r2 and ("row "..hex2(r1)) or ("rows "..hex2(r1).."-"..hex2(r2))
end

-- INSERT: empty rows at the cursor (as many as the box has rows); the rows from there down move down
function Project:insert_rows()
  local _,_,r1,r2=self:area()
  local k=r2-r1+1
  self.sel=nil
  for r=ROWS-k+1,ROWS do
    if not row_empty_at(r) then
      show_message("no room: row "..hex2(r).." is in use")
      return
    end
  end
  local map={}
  for r=1,ROWS-k do
    map[r]=r<r1 and r or r+k
  end
  move_rows(self,"insert",map,false)
  self:goto_row(r1)
  show_message(k==1 and ("new row "..hex2(r1)) or (k.." new "..rows_word(r1,r2)))
end

-- CTRL+DELETE: the cursor's row (the box's rows) goes; the rows below move up
function Project:delete_rows()
  local _,_,r1,r2=self:area()
  local k=r2-r1+1
  self.sel=nil
  local map={}
  for r=1,ROWS do
    if r<r1 then
      map[r]=r
    elseif r>r2 then
      map[r]=r-k
    end
  end
  move_rows(self,"delete",map,false)
  self:goto_row(r1)
  show_message("deleted "..rows_word(r1,r2))
end

-- ALT+UP/DOWN: the cursor's row (the box's rows) changes places with the row above, below
function Project:shift_rows(d)
  local _,_,r1,r2=self:area()
  if (d<0 and r1==1) or (d>0 and r2==ROWS) then
    return
  end
  local map={}
  for r=1,ROWS do
    map[r]=r
  end
  for r=r1,r2 do
    map[r]=r+d
  end
  if d<0 then
    map[r1-1]=r2
  else
    map[r2+1]=r1
  end
  move_rows(self,"move",map,true,{r1,r2,r1+d,r2+d})
end

-- CTRL+D: the cursor's row (the box's rows) again in the rows right below, over what is there;
-- copies (CTRL+SHIFT+D): as new patterns
function Project:duplicate_rows(copies)
  local _,_,r1,r2=self:area()
  local k=r2-r1+1
  self.sel=nil
  if r2+k>ROWS then
    show_message("no rows left below")
    return
  end
  local new,created={},{}
  if copies then
    local taken={}
    for r=r1,r2+k do
      for t=1,8 do
        taken[track_patterns[t][r]]=true -- (the numbers under the copy may look free)
      end
    end
    for r=r1,r2 do
      for t=1,8 do
        local n=track_patterns[t][r]
        if n~=0 and patterns[n]~=nil and new[n]==nil then
          local m=Project.free_number_but(taken)
          if m==nil then
            show_message("no free pattern")
            return
          end
          taken[m]=true
          new[n]=m
          table.insert(created,m)
        end
      end
    end
    for n,m in pairs(new) do
      patterns[n]:clone(m)
    end
  end
  local cells,names={},{}
  for r=r1,r2 do
    for t=1,8 do
      local n=track_patterns[t][r]
      table.insert(cells,{t,r+k,new[n] or n})
    end
    table.insert(names,{r+k,row_names[r]})
  end
  apply(copies and "duplicate as copies" or "duplicate",cells,names,created)
  for _,m in ipairs(created) do
    patterns[m]:parse_tli() -- placed now: its track and instrument are known
  end
  self:goto_row(r1+k)
  show_message("duplicated "..rows_word(r1,r2)..(#created>0 and string.format(": %d new",#created) or ""))
end

-- HOME, END: the first and the last row with a pattern in it (nil: there is none)
function Project.used_rows()
  local first,last=nil,nil
  for r=1,ROWS do
    for t=1,8 do
      if (track_patterns[t][r] or 0)~=0 then
        first=first or r
        last=r
        break
      end
    end
  end
  return first,last
end

-- the box: tracks t1-t2, rows r1-r2 (the cursor's slot when nothing is selected)
function Project:area()
  local t,r=TP_x,TP_y
  local s=self.sel or {t=t,row=r}
  return math.min(s.t,t),math.max(s.t,t),math.min(s.row,r),math.max(s.row,r)
end

function Project:copy_area(cut)
  local t1,t2,r1,r2=self:area()
  self.sel=nil
  local whole=t1==1 and t2==8
  clipboard={w=t2-t1+1,h=r2-r1+1,cells={},names=whole and {} or nil}
  local cells,names={},{}
  for t=t1,t2 do
    clipboard.cells[t-t1+1]={}
    for r=r1,r2 do
      clipboard.cells[t-t1+1][r-r1+1]=track_patterns[t][r]
      table.insert(cells,{t,r,0})
    end
  end
  if whole then
    for r=r1,r2 do
      clipboard.names[r-r1+1]=row_names[r]
      table.insert(names,{r,nil})
    end
  end
  if cut then
    apply("cut",cells,names)
  end
  show_message((cut and "cut " or "copied ")..area_name(t1,t2,r1,r2))
end

-- a number for a copy: free (pattern_.is_free) and not one of these
local function free_number_but(taken)
  for n=1,255 do
    if not taken[n] and pattern_.is_free(n) then
      return n
    end
  end
end

Project.free_number_but=free_number_but

function Project:paste(copies)
  self.sel=nil
  if clipboard==nil then
    show_message("nothing copied")
    return
  end
  local t0=clipboard.names~=nil and 1 or TP_x
  local r0=TP_y
  local w=math.min(clipboard.w,8-t0+1)
  local h=math.min(clipboard.h,255-r0+1)
  -- copies: every pattern in the pasted part gets its number first, so nothing changes when they
  -- run out. Not taken: the numbers under the paste or in the clipboard (they may look free).
  local new={}
  local created={}
  if copies then
    local taken={}
    for dx=1,w do
      for dy=1,h do
        taken[track_patterns[t0+dx-1][r0+dy-1]]=true
        taken[clipboard.cells[dx][dy]]=true
      end
    end
    for dx=1,w do
      for dy=1,h do
        local n=clipboard.cells[dx][dy]
        if n~=0 and patterns[n]~=nil and new[n]==nil then
          local m=free_number_but(taken)
          if m==nil then
            show_message("no free pattern")
            return
          end
          taken[m]=true
          new[n]=m
          table.insert(created,m)
        end
      end
    end
    for n,m in pairs(new) do
      patterns[n]:clone(m)
    end
  end
  local cells={}
  for dx=1,w do
    for dy=1,h do
      local n=clipboard.cells[dx][dy]
      if patterns[n]==nil then
        n=0 -- deleted since (CTRL+SHIFT+BACKSPACE)
      end
      table.insert(cells,{t0+dx-1,r0+dy-1,new[n] or n})
    end
  end
  local names={}
  if clipboard.names~=nil then
    for dy=1,h do
      table.insert(names,{r0+dy-1,clipboard.names[dy]})
    end
  end
  apply(copies and "paste copies" or "paste",cells,names,created)
  for _,m in ipairs(created) do
    patterns[m]:parse_tli() -- placed now: its track and instrument are known
  end
  if #created>0 then
    show_message(string.format("pasted %d new pattern%s",#created,#created==1 and "" or "s"))
  else
    show_message("pasted "..area_name(t0,t0+w-1,r0,r0+h-1))
  end
end

-- BACKSPACE: the box's slots (or the cursor's) are emptied
function Project:clear_area()
  local t1,t2,r1,r2=self:area()
  local many=self.sel~=nil
  self.sel=nil
  local cells={}
  for t=t1,t2 do
    for r=r1,r2 do
      table.insert(cells,{t,r,0})
    end
  end
  apply("clear",cells)
  if many then
    show_message("cleared "..area_name(t1,t2,r1,r2))
  end
end

-- true when pattern n sits in a slot
local function placed(n)
  for t=1,8 do
    for _,m in pairs(track_patterns[t]) do
      if m==n then
        return true
      end
    end
  end
  return false
end

-- Project settings > clean up: the patterns in no slot, then the instruments that no pattern left
-- uses and no track has loaded (a track's loaded one plays its patterns without an instrument).
-- counted: the instruments among them that are real (edited, named or assigned): untouched ones,
-- made by browsing on the Instrument screen, go too without being counted.
function Project.cleanup_plan()
  local in_slot={}
  for t=1,8 do
    for _,m in pairs(track_patterns[t] or {}) do
      if (m or 0)>0 then
        in_slot[m]=true
      end
    end
  end
  local plan={patterns={},instruments={},counted=0}
  local used={}
  local assigned={}
  for n,ptn in pairs(patterns) do
    local i=ptn.instrument or 0
    if i>0 then
      assigned[i]=true
    end
    if not in_slot[n] then
      table.insert(plan.patterns,n)
    elseif i>0 then
      used[i]=true
    end
  end
  for _,t in ipairs(tracks or {}) do
    if (t.loaded_inst or 0)>0 then
      used[t.loaded_inst]=true
    end
  end
  for n,inst in pairs(instruments) do
    if not used[n] then
      table.insert(plan.instruments,n)
      if inst.dirty or assigned[n] then
        plan.counted=plan.counted+1
      end
    end
  end
  table.sort(plan.patterns)
  table.sort(plan.instruments)
  return plan
end

-- delete what the plan lists. No undo: the saved project keeps them until the next save. The
-- Project screen's undo list and clipboard go (they could put a deleted number back in a slot).
function Project.cleanup(plan)
  for _,n in ipairs(plan.patterns) do
    patterns[n]=nil
  end
  for _,n in ipairs(plan.instruments) do
    instruments[n]=nil
  end
  Project.forget_edits(true)
end

-- CTRL+Z: the last cut, paste, clear, clone or move of rows is taken back. A slot or row name changed
-- since keeps the change. Copies a paste made go again when no slot holds them any more (kept, for a
-- redo). CTRL+Y (back=false): what was taken back is done again.
local function step(self,e,back)
  if e.map~=nil then
    e.map,e.fill=permute(self,e.map,e.fill,e.follow)
    return
  end
  local from,to=back and 4 or 3,back and 3 or 4
  for i=back and #e.cells or 1,back and 1 or #e.cells,back and -1 or 1 do
    local c=e.cells[i]
    if track_patterns[c[1]][c[2]]==c[from] then
      set_slot(c[1],c[2],c[to])
    end
  end
  from,to=back and 3 or 2,back and 2 or 3
  for _,c in ipairs(e.names) do
    if row_names[c[1]]==c[from] then
      row_names[c[1]]=c[to]
    end
  end
  if back then
    e.kept=e.kept or {}
    for _,n in ipairs(e.created) do
      if patterns[n]~=nil and not placed(n) then
        e.kept[n]=patterns[n]
        patterns[n]=nil
      end
    end
  end
end

-- a slot gets another pattern, as one step CTRL+Z takes back (a bounce: lib/bounce.lua). created: the
-- pattern numbers made for it, which go with the undo and come back with the redo
function Project.slot_step(what,t,row,n,created)
  apply(what,{{t,row,n}},nil,created)
end

function Project:undo()
  local e=table.remove(edits)
  if e==nil then
    show_message("nothing to undo")
    return
  end
  self.sel=nil
  step(self,e,true)
  table.insert(redos,e)
  show_message("undid "..e.what)
end

function Project:redo()
  local e=table.remove(redos)
  if e==nil then
    show_message("nothing to redo")
    return
  end
  self.sel=nil
  -- the patterns the edit made come back first, if their numbers are still free
  for n,ptn in pairs(e.kept or {}) do
    if patterns[n]==nil then
      patterns[n]=ptn
    end
  end
  e.kept=nil
  step(self,e,false)
  table.insert(edits,e)
  show_message("redid "..e.what)
end

-- a project loaded, new or merged into: the undo list refers to the old slots. The clipboard holds
-- pattern numbers, which mean other patterns in another project.
function Project.forget_edits(clip_too)
  edits={}
  redos={}
  if clip_too then
    clipboard=nil
  end
end

TRIG_SHOW_TIME=0.1 -- seconds the pixel under a track number stays lit after the track triggers
ROW_NAME_MAX=4 -- characters in a row name (CTRL+N), shown right of the slots
SMALL_FONT={25,6} -- font face and size of the row numbers and names: tom-thumb, 3px wide letters (the rest: 1, 8)

track_patterns = {}          -- create the matrix that maps patterns to tracks. Just a 2D array with ID numbers. 
queue_marks = {}             -- SPACE on the Project screen: track -> marked row. CTRL+SPACE queues them all.
row_names = {}               -- CTRL+N on the Project screen: row -> name (up to ROW_NAME_MAX characters). Saved in project.json.

-- track names (CTRL+SHIFT+N): track -> name, shown in place of the track's number. Saved in project.json
-- as track_names, keyed by the track's number as text, as Zyxi saves them. Zyxi's are up to 4 letters;
-- the header box has room for TRACK_NAME_MAX of them in the small font, so that many are typed and shown
-- (a longer name from a Zyxi project is kept as it is).
TRACK_NAME_MAX=3
track_names={}

function Project.track_label(t)
  local n=track_names[t]
  return (n~=nil and n~="") and n or ("T"..t)
end

function Project.track_names_dump()
  local out={}
  for t,name in pairs(track_names) do
    if name~="" then
      out[tostring(t)]=name
    end
  end
  return out
end

function Project.track_names_load(data)
  track_names={}
  for k,name in pairs(type(data)=="table" and data or {}) do
    local t=tonumber(k)
    if t~=nil and t>=1 and t<=8 and type(name)=="string" and name~="" then
      track_names[t]=name:sub(1,4)
    end
  end
end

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
  Project.forget_edits(true) -- every load and new project comes through here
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
-- An empty slot marks a stop for that track. No message: the screen shows the marks.
function toggle_queue_mark(t,row)
  if queue_marks[t]==row then
    queue_marks[t]=nil
    return
  end
  queue_marks[t]=row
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
-- quiet: no message (CTRL+SPACE: the screen shows the queued slot blinking)
-- On the slot whose launch (or stop) waits: the launch is taken back.
function queue_slot(t,row,quiet)
  if params:get("play")==1 and tracks[t].queuedRow==row then
    tracks[t]:unqueue()
    show_message("track "..t..": launch taken back")
    return
  end
  tracks[t]:playPtn(row)
  if quiet then
    return
  end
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
        gridmatrix_y[j] = 10 -- the last row ends at 61 (its cursor at 62): 63 is the launch line
      else
        gridmatrix_y[j] = gridmatrix_y[j-1] + y_resolution
      end
    end
  self.codes_keyboard={}
  for i,v in pairs(keyboard.codes) do
    self.codes_keyboard[v]=tonumber(i)
  end

end

-- the help page (CTRL+H): this screen's keys
function Project:help_rows()
  return help_.project_rows(),"HELP project"
end

function Project:keyboard(k,v)
  if self.placing~=nil then
    self:placing_key(k,v)
    return
  end
  self:keyboard_inner(k,v)
end

-- placing a merge (Project settings > merge; lib/merge.lua): the block is an outline over the grid
-- that UP/DOWN move (SHIFT: to the next row it fits at) and ENTER puts in. ESC cancels. It fits
-- where its rows are empty on all 8 tracks with an empty row above and below; elsewhere the
-- outline blinks. norns: E2/E3 move, K3 places, K2 cancels.
function Project:start_placing(block,plan,row)
  self:stop_naming()
  self:release_throws()
  self.placing={block=block,plan=plan,row=row}
  self:show_placing()
  show_message(string.format("place %s: %d row%s",block.name,block.height,block.height==1 and "" or "s"),3)
end

function Project:cancel_placing()
  if self.placing~=nil then
    self.placing=nil
    show_message("merge cancelled")
  end
end

-- the view follows the block: its first row, with the row above it, on screen; the cursor on it
function Project:show_placing()
  local p=self.placing
  TP_y=p.row
  project_view_shift=util.clamp(p.row-2,0,255-6)
  TP_y_rect=TP_y-project_view_shift
end

function Project:move_placing(d,to_fit)
  local p=self.placing
  local last=255-p.block.height+1
  local row=util.clamp(p.row+d,1,last)
  if to_fit then
    row=merge_.next_fit(p.block,row,d) or p.row
  end
  p.row=row
  self:show_placing()
end

function Project:place()
  local p=self.placing
  local ok,what=merge_.apply(p.block,p.row)
  if not ok then
    show_message(what=="needs empty rows" and "needs empty rows, one above and below" or what)
    return
  end
  self.placing=nil
  Project.forget_edits()
  if what.samples~=nil then
    show_message(string.format("merged %s: %s",p.block.name,what.samples),4)
  else
    show_message(string.format("merged %s: %s-%s",p.block.name,what.first,what.last),3)
  end
end

function Project:placing_key(k,v)
  if v==0 then
    return
  end
  if k=="UP" or k=="DOWN" then
    self:move_placing(k=="UP" and -1 or 1)
  elseif k=="SHIFT+UP" or k=="SHIFT+DOWN" then
    self:move_placing(k=="SHIFT+UP" and -1 or 1,true)
  elseif (k=="PAGEUP" or k=="PAGEDOWN") and v==1 then
    self:move_placing(k=="PAGEUP" and -6 or 6)
  elseif k=="ENTER" and v==1 then
    self:place()
  elseif (k=="ESC" or k=="BACKSPACE") and v==1 then
    self:cancel_placing()
  end
end

-- naming a row (CTRL+N): typing goes into the name until ENTER, ESC or CTRL+N.
-- The arrows end it too, and then move as usual.
function Project:stop_naming()
  self.naming=nil
end

-- true when the key was used for the name. self.naming: the row being named, or "track" (the
-- selected track, CTRL+SHIFT+N)
function Project:naming_key(k,v)
  if self.naming==nil then
    return false
  end
  local track=self.naming=="track"
  local names=track and track_names or row_names
  local key=track and TP_x or self.naming
  local max=track and TRACK_NAME_MAX or ROW_NAME_MAX
  local name=names[key] or ""
  if k=="ENTER" or k=="ESC" or k=="CTRL+N" or k=="CTRL+SHIFT+N" then
    if v==1 then
      self:stop_naming()
    end
    return true
  elseif k=="BACKSPACE" then
    if v>0 then
      name=name:sub(1,-2)
      names[key]=name~="" and name or nil
    end
    return true
  end
  local c=name_char(k)
  if c~=nil then
    if v==1 and #name<max then
      names[key]=name..c
    end
    return true
  end
  if k:match("UP$") or k:match("DOWN$") or k:match("LEFT$") or k:match("RIGHT$") then
    self:stop_naming()
  end
  return false
end

-- SHIFT+arrows start a box where the cursor is (or keep growing it); plain arrows drop it
function Project:select_key(k)
  if k:sub(1,6)=="SHIFT+" then
    self.sel=self.sel or {t=TP_x,row=TP_y}
  else
    self.sel=nil
  end
end

-- UP/DOWN: rows run 01-FF. The highlight moves; the view scrolls only when it's on its top or
-- bottom row.
function Project:move_row(d)
  if TP_y+d<1 or TP_y+d>255 then
    return
  end
  TP_y=TP_y+d
  if TP_y_rect+d>=1 and TP_y_rect+d<=6 then
    TP_y_rect=TP_y_rect+d
  else
    project_view_shift=util.clamp(project_view_shift+d,0,255-6)
  end
end

-- the cursor to a row: the view moves only as far as it has to
function Project:goto_row(row)
  TP_y=util.clamp(row,1,255)
  project_view_shift=util.clamp(project_view_shift,math.max(TP_y-6,0),math.min(TP_y-1,255-6))
  TP_y_rect=TP_y-project_view_shift
end

-- the cursor to a slot (the list of CTRL+F)
function Project:goto_slot(t,row)
  self.sel=nil
  self:goto_row(row)
  if TP_x~=t then
    params:set("track",t)
  end
end

function Project:move_track(d)
  if TP_x+d>=1 and TP_x+d<=8 then
    TP_x=TP_x+d
    params:set("track",TP_x)
  end
end

function Project:keyboard_inner(k,v)
  if self:naming_key(k,v) then
    do return end
  end
  if k=="CTRL+B" then -- bounce the slot (lib/bounce.lua): its audio as a clip in the slot, or a .mid file
    if v==1 then
      bounce_.key(TP_x,TP_y)
    end
    do return end
  end
    if k=="TAB" then
      -- the sample of the slot's instrument (the Pattern screen's sample view); TAB there comes back
      if v==1 then
        if patterns[track_patterns[TP_x][TP_y]]==nil then
          show_message("no pattern here")
        elseif screens[3]:sample()==nil then
          show_message("no sample for this instrument")
        else
          screens[3].mode="sample"
          goto_screen(3)
          screens[3].sample_from=2
        end
      end
    do return end
  elseif k=="CTRL+N" then -- name the cursor's row
    if v==1 then
      self.naming=TP_y
    end
    do return end
  elseif k=="CTRL+SHIFT+N" then -- name the selected track
    if v==1 then
      self.naming="track"
      show_message("track "..TP_x..": name, ENTER")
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
  elseif k=="CTRL+UP" or k=="CTRL+DOWN" or k=="CTRL+SHIFT+UP" or k=="CTRL+SHIFT+DOWN" then
    -- the tempo, as in Zyxi: a bpm a press (held: it goes on), with SHIFT ten
    if v>0 then
      local d=(k:find("UP") and 1 or -1)*(k:find("SHIFT") and 10 or 1)
      params:set("clock_tempo",util.clamp(math.floor(params:get("clock_tempo")+0.5)+d,20,300))
      show_message("tempo: "..math.floor(params:get("clock_tempo")+0.5).." bpm",1)
    end
    do return end
  elseif k=="CTRL+Q" or k=="CTRL+SHIFT+Q" then -- the launch quantize: the next one, with SHIFT the one before
    if v==1 then
      params:delta("launch_quant",k=="CTRL+Q" and 1 or -1)
      show_message("launch quantize: "..params:string("launch_quant"))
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
  elseif k=="CTRL+SHIFT+RIGHT" or k=="CTRL+SHIFT+LEFT" then
    if v==1 then
      Project.new_slot_pattern(TP_x,TP_y,k=="CTRL+SHIFT+RIGHT" and 1 or -1)
    end
    do return end
  elseif k=="CTRL+SHIFT+BACKSPACE" then
    if v==1 then
      Project.delete_slot_pattern(TP_x,TP_y)
    end
    do return end
  elseif k=="BACKSPACE" then
    if v==1 then
      self:clear_area() -- stops/dequeues them, so re-filling a slot doesn't bring it back
    end
    do return end
  elseif k=="SPACE" then
    if v==1 then
      toggle_queue_mark(TP_x,TP_y)
    end
    do return end
  elseif k=="UP" or k=="DOWN" or k=="SHIFT+UP" or k=="SHIFT+DOWN" then
    if v>0 then -- held: the keyboard's repeats keep scrolling
      self:select_key(k)
      self:move_row(k:sub(-2)=="UP" and -1 or 1)
    end
    do return end
  elseif k=="LEFT" or k=="RIGHT" or k=="SHIFT+LEFT" or k=="SHIFT+RIGHT" then
    if v==1 then
      self:select_key(k)
      self:move_track(k:sub(-4)=="LEFT" and -1 or 1)
    end
    do return end
  elseif k=="ESC" then
    if v==1 and self.sel~=nil then
      self.sel=nil
    end
    do return end
  elseif k=="CTRL+C" or k=="CTRL+X" then
    if v==1 then
      self:copy_area(k=="CTRL+X")
    end
    do return end
  elseif k=="CTRL+V" or k=="CTRL+SHIFT+V" then
    if v==1 then
      self:paste(k=="CTRL+SHIFT+V")
    end
    do return end
  elseif k=="CTRL+Z" then
    if v==1 then
      self:undo()
    end
    do return end
  elseif k=="CTRL+Y" or k=="CTRL+SHIFT+Z" then
    if v==1 then
      self:redo()
    end
    do return end
  elseif k=="INSERT" then
    if v==1 then
      self:insert_rows()
    end
    do return end
  elseif k=="CTRL+DELETE" then
    if v==1 then
      self:delete_rows()
    end
    do return end
  elseif k=="ALT+UP" or k=="ALT+DOWN" then
    if v>0 then -- held, the rows are carried along
      self:shift_rows(k=="ALT+UP" and -1 or 1)
    end
    do return end
  elseif k=="CTRL+D" or k=="CTRL+SHIFT+D" then
    if v==1 then
      self:duplicate_rows(k=="CTRL+SHIFT+D")
    end
    do return end
  elseif k=="HOME" or k=="END" then
    -- the first, the last row with a pattern
    if v==1 then
      self.sel=nil
      local first,last=Project.used_rows()
      if first~=nil then
        self:goto_row(k=="HOME" and first or last)
      end
    end
    do return end
  elseif k=="CTRL+HOME" then
    -- the row that plays on the cursor's track (or waits to)
    if v==1 then
      self.sel=nil
      local t=tracks[TP_x]
      local row=t.CurrentPtn or ((t.queuedRow or 0)>0 and t.queuedRow or nil)
      if row~=nil then
        self:goto_row(row)
      else
        show_message(Project.track_label(TP_x).." plays nothing")
      end
    end
    do return end
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v>0 then
      self.sel=nil
      self:goto_row(util.clamp(TP_y+(k=="PAGEUP" and -6 or 6),1,ROWS))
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
  if self.placing~=nil then
    if (k==2 or k==3) and d~=0 then
      self:move_placing(d>0 and 1 or -1)
    end
    return
  end
  tracks[TP_x]:enc(k,d)
end

-- norns keys: hold K2 = delay throw, hold K3 = reverb throw on the selected track (FX throws,
-- track:throw). K1+K2 mutes the track, K1+K3 plays/stops.
local THROW_KEYS={[2]="delay",[3]="reverb"}
function Project:key(k,z)
  if self.placing~=nil then
    if z==1 and k==3 then
      self:place()
    elseif z==1 and k==2 then
      self:cancel_placing()
    end
    return
  end
  self.thrown=self.thrown or {} -- norns key -> the track its throw went to
  if k==1 then
    self.k1=z==1
    return
  end
  if THROW_KEYS[k]==nil then
    return
  end
  if z==0 then
    local t=self.thrown[k]
    if t~=nil then
      self.thrown[k]=nil
      tracks[t]:throw(THROW_KEYS[k],"key",false)
    end
    return
  end
  if self.k1 then
    if k==2 then
      params:set(TP_x.."mute",1-params:get(TP_x.."mute"))
      show_message((params:get(TP_x.."mute")==1 and "muted" or "unmuted").." track "..TP_x)
    else
      params:set("play",1-params:get("play"))
    end
    return
  end
  self.thrown[k]=TP_x
  tracks[TP_x]:throw(THROW_KEYS[k],"key",true)
end

-- leaving the screen lets go of its throws (the key's release goes to the next screen)
function Project:release_throws()
  for k,t in pairs(self.thrown or {}) do
    tracks[t]:throw(THROW_KEYS[k],"key",false)
  end
  self.thrown={}
  self.k1=false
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
  -- the selection (SHIFT+arrows): a dim background under its slots on screen, the outline comes later
  if self.sel~=nil then
    local t1,t2,r1,r2=self:area()
    local v1,v2=math.max(r1-project_view_shift,1),math.min(r2-project_view_shift,6)
    if v1<=v2 then
      screen.level(look.row_bg)
      screen.rect(gridmatrix_x[t1],gridmatrix_y[v1],gridmatrix_x[t2]-gridmatrix_x[t1]+11,gridmatrix_y[v2]-gridmatrix_y[v1]+7)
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
      screen.rect(gridmatrix_x[i],0,11,7)
      screen.fill()
      screen.level(look.bar_text)
    end
    -- its name (CTRL+SHIFT+N) in the small font, else its number; a blinking _ while it is typed
    local tname=track_names[i]
    if self.naming=="track" and i==TP_x then
      tname=(tname or "")
      if #tname<TRACK_NAME_MAX and math.floor(clock.get_beats()*2)%2==0 then
        tname=tname.."_"
      end
    end
    if tname~=nil then
      screen.font_face(SMALL_FONT[1])
      screen.font_size(SMALL_FONT[2])
      screen.move(gridmatrix_x[i]+6,6)
      screen.text_center(tname:sub(1,TRACK_NAME_MAX))
      screen.font_face(1)
      screen.font_size(8)
    else
      screen.move(gridmatrix_x[i]+5,6)
      screen.text_center(i)
    end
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
  if self.placing==nil then
    screen.rect(gridmatrix_x[TP_x]-0.5,gridmatrix_y[TP_y_rect]-0.5,12,8)
    screen.stroke()
  end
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

  -- the selection's outline, round its slots like the cursor's box (the part on screen)
  if self.sel~=nil then
    local t1,t2,r1,r2=self:area()
    local v1,v2=math.max(r1-project_view_shift,1),math.min(r2-project_view_shift,6)
    if v1<=v2 then
      screen.level(look.text)
      screen.rect(gridmatrix_x[t1]-0.5,gridmatrix_y[v1]-0.5,gridmatrix_x[t2]-gridmatrix_x[t1]+12,gridmatrix_y[v2]-gridmatrix_y[v1]+8)
      screen.stroke()
    end
    -- the cursor again, lit, over the outline and the dim background
    screen.level(15)
    screen.rect(gridmatrix_x[TP_x]-0.5,gridmatrix_y[TP_y_rect]-0.5,12,8)
    screen.stroke()
  end

  -- play state in the top-left corner, above the row numbers
  screen.level(15)
  if params:get("play")==1 then
    screen.move(1,0)
    screen.line(1,6)
    screen.line(5,3)
    screen.close()
    screen.fill()
  else
    screen.rect(1,1,4,4)
    screen.fill()
  end
  -- a small dot at its lower right while there is work the saved project does not have
  -- (project_unsaved, zyxdrasil.lua): clear of both shapes, a pixel short of track 1's box
  if project_unsaved~=nil and project_unsaved() then
    screen.rect(5,5,2,2)
    screen.fill()
  end

  -- a pixel under each track number, lit for a moment whenever the track triggers. Muted tracks show nothing.
  local now=util.time()
  screen.level(15)
  for i=1,track_count do
    local t=tracks[i]
    if t.trig_time~=nil and now-t.trig_time<TRIG_SHOW_TIME and params:get(i.."mute")==0 then
      screen.rect(gridmatrix_x[i]+5,8,1,1)
    end
  end
  screen.fill()

  self:draw_launch_line()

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
  if self.placing~=nil then
    self:draw_placing()
  end
end

-- the launch line: one pixel along the bottom, under the slot columns, showing where play is in the
-- launch quantize length (like NerdSeq's clock bar). A dim line; while playing it fills from the left,
-- its head lit, and starts again at each launch point (the right end). While a launch is queued the
-- fill is bright and the end blinks on the beat; it flashes when the launch happens. "pattern end":
-- the highlighted track's pattern instead. "none": no line.
function Project:draw_launch_line()
  local mode=params:get("launch_quant")
  if LAUNCH_QUANT_PULSES[mode]==nil or LAUNCH_QUANT_PULSES[mode]<=1 then
    return
  end
  local x0=gridmatrix_x[1]
  local w=gridmatrix_x[8]+11-x0
  local y=63
  local playing=params:get("play")==1
  local queued=0
  for i=1,track_count do
    if tracks[i].queuedRow~=nil then
      queued=queued+1
    end
  end
  -- a launch: a queue went (play went on, or a slot started) since the last frame
  local now=util.time()
  if playing and queued<(self.line_queued or 0) then
    self.line_flash=now+0.15
  end
  self.line_queued=queued
  -- where play is in the length (0-1)
  local frac=nil
  if playing then
    if mode==1 then
      local t=tracks[TP_x]
      local ptn=t~=nil and t.CurrentPtn~=nil and patterns[track_patterns[TP_x][t.CurrentPtn]] or nil
      local n=ptn~=nil and ptn:pulses(t) or 0
      if n>0 then
        frac=(t.PlayIndex%n)/n
      end
    else
      local n=LAUNCH_QUANT_PULSES[mode]
      frac=(transport_pulse%n)/n
    end
  end
  if self.line_flash~=nil and now<self.line_flash then
    screen.level(15)
    screen.rect(x0,y,w,1)
    screen.fill()
    return
  end
  screen.level(look.off)
  screen.rect(x0,y,w,1)
  screen.fill()
  if frac~=nil then
    local fill=math.floor(frac*w+0.5)
    if fill>0 then
      screen.level(queued>0 and look.header or look.text)
      screen.rect(x0,y,fill,1)
      screen.fill()
    end
    screen.level(15)
    screen.rect(x0+math.min(fill,w-1),y,1,1)
    screen.fill()
  end
  if queued>0 and playing and clock.get_beats()%1<0.5 then
    -- the launch point blinks
    screen.level(15)
    screen.rect(x0+w-2,y,2,1)
    screen.fill()
  end
end

-- the block being placed: its patterns as lit slots with their new numbers, its row names, and an
-- outline round its rows (blinking where it doesn't fit)
function Project:draw_placing()
  local p=self.placing
  local b=p.block
  local top=p.row-project_view_shift -- the block's first row on screen (may be above or below it)
  local fits=merge_.fits(b,p.row)
  for j=1,6 do
    local br=j-top+1
    if br>=1 and br<=b.height then
      for t=1,8 do
        local old=b.slots[br] and b.slots[br][t]
        if old~=nil then
          screen.level(look.header)
          screen.rect(gridmatrix_x[t],gridmatrix_y[j],11,7)
          screen.fill()
          screen.level(0)
          screen.move(gridmatrix_x[t]+5,gridmatrix_y[j]+6)
          screen.text_center(string.format("%02X",p.plan.patterns[old]))
        end
      end
      local name=b.row_names[br]
      if name~=nil then
        screen.level(0)
        screen.rect(gridmatrix_x[8]+13,gridmatrix_y[j],128-gridmatrix_x[8]-13,7)
        screen.fill()
        screen.level(look.header)
        screen.font_face(SMALL_FONT[1])
        screen.font_size(SMALL_FONT[2])
        screen.move(128,gridmatrix_y[j]+6)
        screen.text_right(name)
        screen.font_face(1)
        screen.font_size(8)
      end
    end
  end
  -- the outline: on the pixels round the slots, like the cursor's box, from the block's first row to
  -- its last (the part on screen); the half pixels put the line on whole pixels
  local first=math.max(1,top)
  local last=math.min(6,top+b.height-1)
  if first<=last and (fits or math.floor(util.time()*4)%2==0) then
    screen.level(15)
    screen.rect(gridmatrix_x[1]-0.5,gridmatrix_y[first]-0.5,gridmatrix_x[8]-gridmatrix_x[1]+12,gridmatrix_y[last]-gridmatrix_y[first]+8)
    screen.stroke()
  end
end

return Project
