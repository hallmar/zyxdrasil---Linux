local VTerm={}

-- CTRL+B: the list of ways to write a line again (lib/patternops.lua, from Zyxi). op: what ENTER does;
-- value: a setting of the op above it, changed with LEFT/RIGHT. The settings are kept from pattern to
-- pattern. steps, turn: euclid's circle and how far it is turned; root, mode: what "to scale" brings the
-- notes to (mode: its place in scales.names); ramp: the code, and its value on the line's first and
-- last note.
local MENU={
  {op="invert",label="invert"},
  {op="reverse",label="reverse"},
  {op="rotl",label="rotate left"},
  {op="rotr",label="rotate right"},
  {op="shuffle",label="shuffle"},
  {op="strip",label="strip codes"},
  {op="mirror",label="mirror"},
  {op="fold",label="octave fold"},
  {op="scatter",label="octave scatter"},
  {op="chords",label="chords to notes"},
  {op="arp",label="arp to notes"},
  {op="euclid",label="euclid"},
  {op="euclid",value="steps",label="  steps"},
  {op="euclid",value="turn",label="  rotation"},
  {op="scale",label="to scale"},
  {op="scale",value="root",label="  root"},
  {op="scale",value="mode",label="  scale"},
  {op="ramp",label="ramp a code"},
  {op="ramp",value="code",label="  code"},
  {op="ramp",value="from",label="  first"},
  {op="ramp",value="to",label="  last"},
}
local MENU_VISIBLE=6
local MENU_X=38 -- the list's left edge: the start of the lines stays in view beside it
local ROOTS={"c","c#","d","d#","e","f","f#","g","g#","a","a#","b"}
local RAMP_CODES={"v","q","w","z","Z","n","i","j","k","l","h","u","T","N","x"}
local RAMP_NAMES={v="volume",q="chance",w="pan",z="reverb",Z="delay",n="note",h="hold",u="rate",T="tune",N="glide",x="retrig"}
local euclid_steps,euclid_turn=16,0
local scale_root,scale_mode=0,2
local ramp_code,ramp_from,ramp_to=1,-12,0

function VTerm:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function VTerm:init()
  self.history={}
  self.history_pos=0
  self.view={row=1,col=1}
  self.cursor={row=4,col=8,x=0,blink=0}
  self.text=""
  self.lines={""}
  self.mark=nil -- SHIFT+UP/DOWN: the line the marking started on; the marked lines run from it to the cursor's
  self.menu=nil -- CTRL+B: the row its list is on while it is open
  self.menu_top=1
  self.tosave={"history","history_pos","view","cursor","text"}
  self:move_cursor(0,0)

end

function VTerm:dumps()
  local data={}
  for _,k in ipairs(self.tosave) do
    data[k]=self[k]
  end
  return json.encode(data)
end

function VTerm:loads(s)
  local data=json.decode(s)
  if data==nil then
    do return end
  end
  for k,v in pairs(data) do
    self[k]=v
  end
  self:load_text(self.text)
  if self.on_save~=nil then
    self.on_save(table.concat(self.lines,"\n"))
  end
end

function VTerm:insert(row,col,s)
  return self.lines[row]:sub(1,col)..s..self.lines[row]:sub(col+1)
end

function VTerm:cursor_insert(s)
  self.history_dirty=true
  local row=self.cursor.row
  local col=self.cursor.col
  if s=="\n" then
    dprint("enter")
    local lines={}
    for i,line in ipairs(self.lines) do
      if i==row then
        table.insert(lines,line:sub(1,col))
        table.insert(lines,line:sub(col+1))
      else
        table.insert(lines,line)
      end
    end
    self.lines=lines
    self:move_cursor(0,1000)
  else
    if col==0 then
      self.lines[row]=s..self.lines[row]
    else
      self.lines[row]=self:insert(row,col,s)
    end
    self:move_cursor(0,1)
  end
  self:update_text()
end

function VTerm:cursor_delete()
  local row=self.cursor.row
  local col=self.cursor.col
  if col==0 then
    if row>1 then
      -- combine current line with previous line
      local lines={}
      local pos=0
      for i,line in ipairs(self.lines) do
        if i==row-1 then
          pos=#line
          table.insert(lines,line..self.lines[i+1])
        elseif i==row then
        else
          table.insert(lines,line)
        end
      end
      self.lines=lines
      self:move_cursor(-1,pos)
    end
    do return end
  end
  self.lines[row]=self.lines[row]:sub(1,col-1)..self.lines[row]:sub(col+1)
  self:move_cursor(0,-1)
  self:update_text()
end

function VTerm:update_text()
  if self.lines~=nil then
    self.text=table.concat(self.lines,"\n")
    self.unsaved=true -- used to add to the history
  end
end

function VTerm:get_text()
  return table.concat(self.lines,"\n")
end

function VTerm:save()
  if self.on_save==nil then
    do return end
  end
  local success=self.on_save(table.concat(self.lines,"\n"))
  if not success then
    do return end
  end
  self.history_dirty=false
  -- remove future history
  for i=self.history_pos+1,#self.history do
    self.history[i]=nil
  end
  -- add to history if it is a new entry
  if self.text~=self.history[#self.history] then
    table.insert(self.history,self.text)
    self.history_pos=#self.history
  end
end

function VTerm:undo()
  if #self.history==0 then
    do return end
  end
  if self.history_dirty then
    self.history_pos=#self.history
    self.history_dirty=false
  elseif self.history_pos>1 then
    self.history_pos=self.history_pos-1
  end
  self:load_text(self.history[self.history_pos])
  show_message("undo")
end

function VTerm:redo()
  if self.history_pos<#self.history and self.history_pos>0 then
    self.history_pos=self.history_pos+1
    self:load_text(self.history[self.history_pos])
    show_message("redo")
  end
end

-- the marked lines, first and last: from where SHIFT+UP/DOWN started to the cursor's line (no marks:
-- the cursor's line)
function VTerm:marked()
  local m=util.clamp(self.mark or self.cursor.row,1,#self.lines)
  return math.min(m,self.cursor.row),math.max(m,self.cursor.row)
end

-- the lines were changed by a key other than typing: CTRL+S applies them, CTRL+Z takes them back
function VTerm:edited()
  if #self.lines==0 then
    self.lines={""}
  end
  self:update_text()
  self.history_dirty=true
  self:move_cursor(0,0)
end

-- CTRL+C, CTRL+X: the line, or the marked lines; CTRL+X takes them out as well
function VTerm:copy(cut)
  local m1,m2=self:marked()
  vterm_clipboard={table.unpack(self.lines,m1,m2)}
  if cut then
    for _=m1,m2 do
      table.remove(self.lines,m1)
    end
    self.cursor.row=m1
    self.mark=nil
    self:edited()
  end
  local k=m2-m1+1
  show_message((cut and "cut" or "copied")..(k>1 and string.format(" %d lines",k) or ""))
end

function VTerm:copy_all()
  vterm_clipboard_all = {}
  -- copy the current line
  for i,v in ipairs(self.lines) do
    table.insert(vterm_clipboard_all,v)
  end
  --vterm_clipboard_all = self.lines[1]
  show_message("copied all")
end

function VTerm:paste_all()
  if vterm_clipboard_all==nil or #vterm_clipboard_all==0 then
    do return end
  end
  self.lines={table.unpack(vterm_clipboard_all)}
  self:edited()
  show_message("pasted all")
end

-- CTRL+V: what was copied goes in above the cursor's line
function VTerm:paste()
  if type(vterm_clipboard)~="table" or #vterm_clipboard==0 then
    do return end
  end
  for i,line in ipairs(vterm_clipboard) do
    table.insert(self.lines,self.cursor.row+i-1,line)
  end
  self:edited()
  show_message("pasted"..(#vterm_clipboard>1 and string.format(" %d lines",#vterm_clipboard) or ""))
end

-- CTRL+D: the line (the marked lines) again, below; the cursor and the marks go to the copy
function VTerm:duplicate()
  local m1,m2=self:marked()
  local k=m2-m1+1
  for i=m1,m2 do
    table.insert(self.lines,i+k,self.lines[i])
  end
  self.cursor.row=self.cursor.row+k
  self.mark=self.mark~=nil and self.mark+k or nil
  self:edited()
end

-- ALT+UP/DOWN: the line (the marked lines) changes places with the line above, below
function VTerm:shift_lines(d)
  local m1,m2=self:marked()
  if (d<0 and m1<=1) or (d>0 and m2>=#self.lines) then
    return
  end
  if d<0 then
    table.insert(self.lines,m2,table.remove(self.lines,m1-1))
  else
    table.insert(self.lines,m1,table.remove(self.lines,m2+1))
  end
  self.cursor.row=self.cursor.row+d
  self.mark=self.mark~=nil and self.mark+d or nil
  self:edited()
end

-- CTRL+UP/DOWN: every octave number that follows a note name (c4, c#4, Cmaj;4, c-1) on the line (the
-- marked lines) moves by d, each number once
function VTerm:octave(d)
  local m1,m2=self:marked()
  local any=false
  for i=m1,m2 do
    local new=self.lines[i]:gsub("([a-g#;])(%-?%d)",function(name,oct)
      return name..math.floor(tonumber(oct)+d)
    end)
    if new~=self.lines[i] then
      self.lines[i]=new
      any=true
    end
  end
  if any then
    self:edited()
  end
end

-- CTRL+SHIFT+UP/DOWN: the notes of the line (the marked lines) a semitone up or down; hex (drum,
-- oilcan): each digit one up or down, and nothing moves when one of them is at the end
function VTerm:semitone(d,hex,hex_max)
  local m1,m2=self:marked()
  local out,edge={},false
  for i=m1,m2 do
    local e
    out[i],e=VTerm.transpose_line(self.lines[i],d,hex,hex_max)
    edge=edge or e
  end
  if edge then
    show_message(d>0 and "a digit is at the top" or "a digit is at 0")
    return
  end
  local any=false
  for i=m1,m2 do
    if out[i]~=self.lines[i] then
      self.lines[i]=out[i]
      any=true
    end
  end
  if any then
    self:edited()
  end
end

-- CTRL+B ---------------------------------------------------------------------

function VTerm:open_menu()
  self.menu=self.menu or 1
  -- the scale the track has, if it has one
  local mode=params:get(TP_x.."scale_mode")
  if mode>1 and scales_.names[mode]~=nil then
    scale_mode=mode
    scale_root=params:get(TP_x.."root_note")%12
  end
  self:menu_select(0)
end

function VTerm:menu_select(d)
  self.menu=util.clamp(self.menu+d,1,#MENU)
  if self.menu<self.menu_top then
    self.menu_top=self.menu
  elseif self.menu>self.menu_top+MENU_VISIBLE-1 then
    self.menu_top=self.menu-MENU_VISIBLE+1
  end
end

-- LEFT/RIGHT on a setting's row (big: SHIFT)
function VTerm:menu_change(d,big)
  local r=MENU[self.menu]
  if r.value=="code" then
    ramp_code=util.clamp(ramp_code+d,1,#RAMP_CODES)
  elseif r.value=="from" then
    ramp_from=util.clamp(ramp_from+d*(big and 10 or 1),-999,999)
  elseif r.value=="to" then
    ramp_to=util.clamp(ramp_to+d*(big and 10 or 1),-999,999)
  elseif r.value=="steps" then
    euclid_steps=util.clamp(euclid_steps+d*(big and 4 or 1),2,64)
  elseif r.value=="turn" then
    euclid_turn=util.clamp(euclid_turn+d*(big and 4 or 1),-63,63)
  elseif r.value=="root" then
    scale_root=(scale_root+d)%12
  elseif r.value=="mode" then
    scale_mode=util.clamp(scale_mode+d*(big and 4 or 1),2,#scales_.names)
  end
end

local function menu_value(r)
  if r.value=="code" then
    local c=RAMP_CODES[ramp_code]
    return c..(RAMP_NAMES[c]~=nil and (" "..RAMP_NAMES[c]) or "")
  elseif r.value=="from" then
    return tostring(ramp_from)
  elseif r.value=="to" then
    return tostring(ramp_to)
  elseif r.value=="steps" then
    return string.format("%d (%dp)",euclid_steps,euclid_steps*6)
  elseif r.value=="turn" then
    return tostring(euclid_turn)
  elseif r.value=="root" then
    return ROOTS[scale_root+1]
  elseif r.value=="mode" then
    return scales_.names[scale_mode] or ""
  end
end

-- one of the list's operations, on the cursor's line (the marked lines) or on every line. The text
-- changes as an edit does: nothing is heard until CTRL+S, and CTRL+Z takes it back.
function VTerm:rewrite(op,all)
  local lines=self.lines
  local m1,m2=self:marked()
  local many=all or m2>m1
  if all then
    m1,m2=1,#lines
  end
  local ptn=patterns[self.id]
  local hex=ptn~=nil and ptn:hex() or false
  if ptn~=nil and ptn:instrument_type()==TYPE_CLIP then
    show_message("clip: no notes to rewrite")
    return
  elseif hex and (op=="scale" or op=="arp" or op=="mirror" or op=="fold" or op=="scatter" or op=="chords") then
    show_message(op=="arp" and "no arp for this instrument" or "digits here, not notes")
    return
  end
  local changed,why=0,nil
  local function take(out,err)
    if out==nil then
      why=why or err
      return
    end
    local any=false
    for i,new in pairs(out) do
      if lines[i]~=new then
        lines[i]=new
        any=true
      end
    end
    changed=changed+(any and 1 or 0)
  end
  local ops=patternops_
  if op=="scale" then
    take(ops.quantize(lines,m1,m2,scale_mode,scale_root))
    if changed==0 then
      why=why or "the notes are in the scale"
    end
  else
    for i=m1,m2 do
      if ops.plain(lines[i]) then
        if op=="euclid" then
          take(ops.euclid(lines,i,euclid_steps,euclid_turn))
        elseif op=="arp" or op=="mirror" or op=="fold" or op=="scatter" or op=="chords" then
          take(ops[op](lines,i))
        else
          local new,err
          if op=="invert" then
            new,err=ops.invert(lines[i])
          elseif op=="reverse" then
            new,err=ops.reverse(lines[i])
          elseif op=="rotl" or op=="rotr" then
            new,err=ops.rotate(lines[i],op=="rotr" and 1 or -1)
          elseif op=="shuffle" then
            new,err=ops.shuffle(lines[i])
          elseif op=="strip" then
            new,err=ops.strip(lines[i])
          elseif op=="ramp" then
            new,err=ops.ramp(lines[i],RAMP_CODES[ramp_code],ramp_from,ramp_to)
          end
          take(new~=nil and {[i]=new} or nil,err)
        end
      elseif not many then
        why="not a line of notes"
      end
    end
  end
  if changed>0 then
    self:edited()
    show_message(many and string.format("%d line%s rewritten: CTRL+S",changed,changed==1 and "" or "s")
      or "rewritten: CTRL+S applies")
  else
    show_message(why or "nothing to change")
  end
end

-- a key while the list is open; false: the editor takes it (CTRL+S, CTRL+Z and CTRL+Y work with the
-- list open, so a rewrite can be heard and taken back without closing it)
function VTerm:menu_key(k,v)
  if k=="CTRL+S" or k=="CTRL+Z" or k=="CTRL+Y" or k=="CTRL+SHIFT+Z" then
    return false
  end
  if v==0 then
    return true
  end
  local r=MENU[self.menu]
  if (k=="ESC" or k=="CTRL+B") and v==1 then
    self.menu=nil
  elseif k=="UP" then
    self:menu_select(-1)
  elseif k=="DOWN" then
    self:menu_select(1)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      self:menu_select(k=="PAGEUP" and -PAGE_ROWS or PAGE_ROWS)
    end
  elseif k=="HOME" or k=="END" then
    self:menu_select(k=="HOME" and -#MENU or #MENU)
  elseif (k=="LEFT" or k=="RIGHT" or k=="SHIFT+LEFT" or k=="SHIFT+RIGHT") and r.value~=nil then
    self:menu_change(k:sub(-4)=="LEFT" and -1 or 1,k:sub(1,6)=="SHIFT+")
  elseif (k=="ENTER" or k=="SHIFT+ENTER") and v==1 then
    self:rewrite(r.op,k=="SHIFT+ENTER")
  end
  return true
end

function VTerm:remove()
  self:copy(true)
end

function VTerm:blank()
  self:load_text("")
  -- self.cursor={row=0,col=0}
  -- self:move_cursor(0,0)
  self.history_dirty=true
end

function VTerm:load_text(text)
  self.text=text
  self.lines={}
  for line in text:gmatch("([^\n]*)\n?") do
    table.insert(self.lines,line)
  end
  if next(self.history)==nil then
    self.history={text}
    self.history_pos=1
  end
end

-- CTRL+SHIFT+UP/DOWN: the line's notes a semitone up or down (d=+-1). Notes are written with
-- sharps (c#4); a note without an octave keeps none. Chords (Cmaj7, Am/e;5) move their root and bass,
-- and ;octave when the root passes B-C. hex (drum, oilcan): each digit moves by one; a digit that would
-- leave 0..hex_max leaves the line as it is (returns it and true). Comments and phrase / chain lines are
-- left alone.
local PITCH={c=0,d=2,e=4,f=5,g=7,a=9,b=11}
local SHARP_NAMES={"c","c#","d","d#","e","f","f#","g","g#","a","a#","b"}

-- a note name at the start of s (letter, # s or b), as a pitch class; and its length
local function read_name(s)
  local letter=s:sub(1,1):lower()
  local pc=PITCH[letter]
  if pc==nil then
    return nil
  end
  local acc=s:sub(2,2)
  if acc=="#" or (acc=="s" and letter~="e" and letter~="b") then
    return (pc+1)%12,2,pc+1>11
  elseif acc=="b" then
    -- cb is B and fb is E of the same octave number, as the pattern language reads them
    return (pc-1)%12,2,false
  end
  return pc,1,false
end

-- lowercase notes run together (c4e4g4, c#, eb3)
local function shift_notes(w,d)
  local out=""
  local i=1
  while i<=#w do
    local pc,len,wrapped=read_name(w:sub(i))
    if pc==nil then
      break
    end
    local j=i+len
    local oct=w:sub(j):match("^%-?%d+")
    local name=w:sub(i,j-1)
    if oct~=nil then
      local o=tonumber(oct)
      if wrapped then
        o=o+1 -- b# is the next octave's c
      end
      local m=12*(o+1)+pc+d
      out=out..SHARP_NAMES[m%12+1]..math.floor(m/12-1)
      j=j+#oct
    else
      out=out..SHARP_NAMES[(pc+d)%12+1]
    end
    i=j
  end
  return out..w:sub(i)
end

-- an uppercase chord: its root, a /bass and ;octave
local function shift_chord(w,d)
  local pc,len=read_name(w)
  if pc==nil then
    return w
  end
  local rest=w:sub(len+1)
  local root=SHARP_NAMES[(pc+d)%12+1]:upper()
  local passed=pc+d>11 and 1 or (pc+d<0 and -1 or 0)
  rest=rest:gsub("/([a-gA-G][#sb]?)",function(b)
    local bpc=read_name(b)
    local n=SHARP_NAMES[(bpc+d)%12+1]
    return "/"..(b:sub(1,1):match("%u") and n:upper() or n)
  end,1)
  if passed~=0 then
    rest=rest:gsub(";(%-?%d+)",function(o) return ";"..(tonumber(o)+passed) end,1)
  end
  return root..rest
end

local function shift_hex(w,d,max)
  local out=""
  local i=1
  local edge=false
  while i<=#w do
    local n=tonumber(w:sub(i,i),16)
    if n==nil then
      break
    end
    if n+d<0 or n+d>max then
      edge=true
    end
    out=out..string.format("%x",util.clamp(n+d,0,max))
    i=i+1
  end
  return out..w:sub(i),edge
end

function VTerm.transpose_line(str,d,hex,hex_max)
  local first=str:match("^%s*(%S*)")
  if first:sub(1,1)=="#" or first=="phrase" or first=="chain" then
    return str
  end
  local comment=false
  local edge=false
  local out=str:gsub("(%S+)",function(word)
    if comment or word:sub(1,1)=="#" then
      comment=true
      return word
    end
    local open,body,close=word:match("^(%(*)(.-)(%)*)$")
    local c=body:sub(1,1)
    if hex then
      if c:match("%x") then
        local e
        body,e=shift_hex(body,d,hex_max or 15)
        edge=edge or e
      end
    elseif c:match("[a-g]") then
      body=shift_notes(body,d)
    elseif c:match("[A-G]") then
      body=shift_chord(body,d)
    end
    return open..body..close
  end)
  if edge then
    return str,true
  end
  return out
end

function VTerm:move_cursor(row,col)
  if next(self.lines)==nil then
    do return end
  end
  self.cursor={row=self.cursor.row+row,col=self.cursor.col+col,blink=0}
  if self.cursor.row>#self.lines then
    self.cursor.row=#self.lines
  elseif self.cursor.row<1 then
    self.cursor.row=1
  end

  if self.cursor.col>#self.lines[self.cursor.row] then
    if self.cursor.row<#self.lines and col~=0 then
      self.cursor.row=self.cursor.row+1
      self.cursor.col=0
    else
      self.cursor.col=#self.lines[self.cursor.row]
    end
  elseif self.cursor.col<0 then
    if self.cursor.row>1 then
      self.cursor.row=self.cursor.row-1
      self.cursor.col=#self.lines[self.cursor.row]
    else
      self.cursor.col=0
    end
  end
  local line=self.lines[self.cursor.row]
  line=line:gsub(" ","-")
  self.cursor.x=screen.text_extents(line:sub(self.view.col,self.cursor.col))+2
  while self.cursor.x>120 do
    self.view.col=self.view.col+1
    self.cursor.x=screen.text_extents(line:sub(self.view.col,self.cursor.col))+2
  end
  while self.cursor.col<self.view.col do
    self.view.col=self.view.col-1
  end
  if self.cursor.col==0 then
    self.cursor.x=1
  end
  if self.cursor.row>self.view.row+5 then
    self.view.row=self.cursor.row-6
  end
  if self.cursor.row<self.view.row then
    self.view.row=self.cursor.row
  end
end

-- the keys that leave the marks (SHIFT+UP/DOWN) where they are; any other key that is pressed drops them
local KEEPS_MARK={["SHIFT+UP"]=true,["SHIFT+DOWN"]=true,["ALT+UP"]=true,["ALT+DOWN"]=true,["CTRL+D"]=true,
  ["CTRL+UP"]=true,["CTRL+DOWN"]=true,["CTRL+C"]=true,["CTRL+S"]=true,["CTRL+B"]=true,["CTRL+X"]=true}

function VTerm:keyboard(k,v)
  if self.menu~=nil and self:menu_key(k,v) then
    do return end
  end
  if k=="ESC" then
    if v==1 then
      self.mark=nil -- (nothing else: the screens are left with their own keys)
    end
    do return end
  end
  self:keyboard_inner(k,v)
  if v>0 and not KEEPS_MARK[k] then
    self.mark=nil
  end
end

function VTerm:keyboard_inner(k,v)
  local upper=false
  if k=="CTRL+B" then
    if v==1 then
      self:open_menu()
    end
  elseif k=="SHIFT+UP" or k=="SHIFT+DOWN" then
    if v>0 then
      self.mark=self.mark or self.cursor.row
      self:move_cursor(k=="SHIFT+UP" and -1 or 1,0)
    end
  elseif k=="ALT+UP" or k=="ALT+DOWN" then
    if v>0 then
      self:shift_lines(k=="ALT+UP" and -1 or 1)
    end
  elseif k=="CTRL+D" then
    if v==1 then
      self:duplicate()
    end
  elseif k=="BACKSPACE" then
    if v>0 then
      self:cursor_delete()
    end
  elseif k=="DELETE" then
    if v>0 then
      if self.cursor.col<#self.lines[self.cursor.row] then
        self:move_cursor(0,1)
        self:cursor_delete()
      elseif self.cursor.col==#self.lines[self.cursor.row] and self.cursor.row<#self.lines then
        local first_pos=self.cursor.col
        self:move_cursor(1,-10000)
        self:cursor_delete()
        self:move_cursor(0,-10000)
        self:move_cursor(0,first_pos)
      end
    end
  elseif k=="LEFT" then
    if v>0 then
      self:move_cursor(0,-1)
    end
  elseif k=="CTRL+LEFT" then
    if v==1 then
      -- disable this for now.
      -- params:delta("track",-1)
      -- TP_x = params:get("track")
      do return end
    end
  elseif k=="CTRL+RIGHT" then
    if v==1 then
      -- params:delta("track",1)
      -- TP_x = params:get("track")
      do return end
    end
  elseif k=="CTRL+UP" or k=="CTRL+DOWN" then
    if v>0 then
      self:octave(k=="CTRL+UP" and 1 or -1)
    end
  elseif k=="RIGHT" then
    if v>0 then
      self:move_cursor(0,1)
    end
  elseif k=="DOWN" then
    if v>0 then
      self:move_cursor(1,0)
    end
  elseif k=="UP" then
    if v>0 then
      self:move_cursor(-1,0)
    end
  elseif k=="CTRL+Q" then
    if v==1 then
      self:blank()
    end
  elseif k=="CTRL+Z" then
    if v==1 then
      self:undo()
    end
  elseif k=="CTRL+Y" or k=="CTRL+SHIFT+Z" then
    if v==1 then
      self:redo()
    end
  elseif k=="CTRL+C" then
    if v==1 then
      self:copy()
    end
  elseif k=="CTRL+SHIFT+C" then
    if v==1 then
      self:copy_all()
    end
  elseif k=="CTRL+SHIFT+V" then
    if v==1 then
      self:paste_all()
    end
  elseif k=="CTRL+V" then
    if v==1 then
      self:paste()
    end
  elseif k=="CTRL+X" then
    if v==1 then
      self:copy(true)
    end
  elseif k=="CTRL+S" then
    if v==1 then
      show_message("saved",2)
      self:save()
    end
  elseif k=="HOME" then
    if v==1 then
      self:move_cursor(0,-self.cursor.col)
    end
  elseif k=="END" then
    if v==1 then
      self:move_cursor(0,#self.lines[self.cursor.row]-self.cursor.col)
    end
  elseif k=="PAGEUP" then
    if v==1 then
      self:move_cursor(-PAGE_ROWS,0)
    end
  elseif k=="PAGEDOWN" then
    if v==1 then
      self:move_cursor(PAGE_ROWS,0)
    end
  elseif v==1 then
    local unknown=false
    if k=="SPACE" then
      k=" "
    elseif k=="SEMICOLON" then
      k=";"
    elseif k=="SHIFT+SEMICOLON" then
      k=":"
    elseif k=="APOSTROPHE" then
      k="'"
    elseif k=="SHIFT+APOSTROPHE" then
      k='"'
    elseif k=="SLASH" then
      k="/"
    elseif k=="SHIFT+SLASH" then
      k="?"
    elseif k=="DOT" then
      k="."
    elseif k=="SHIFT+DOT" then
      k=">"
    elseif k=="ENTER" then
      k="\n"
    elseif k=="MINUS" then
      k="-"
    elseif k=="SHIFT+MINUS" then
      k="_"
    elseif k=="COMMA" then
      k=","
    elseif k=="SHIFT+COMMA" then
      k="<"
    elseif k=="EQUAL" then
      k="="
    elseif k=="SHIFT+EQUAL" then
      k="+"
    elseif k=="SHIFT+1" then
      k="!"
    elseif k=="SHIFT+2" then
      k="@"
    elseif k=="SHIFT+3" then
      k="#"
    elseif k=="SHIFT+4" then
      k="$"
    elseif k=="SHIFT+5" then
      k="%"
    elseif k=="SHIFT+6" then
      k="^"
    elseif k=="SHIFT+7" then
      k="&"
    elseif k=="SHIFT+8" then
      k="*"
    elseif k=="SHIFT+9" then
      k="("
    elseif k=="SHIFT+0" then
      k=")"
    elseif string.find(k,"SHIFT") and #k:sub(7)==1 then
      k=k:sub(7)
      upper=true
    elseif #k>1 then
      unknown=true -- (CTRL+ and ALT+ combinations with no use end here too)
      dprint("vterm: unknown character: "..k)
    end
    if not unknown then
      self:cursor_insert(upper and k or string.lower(k))
    end
  end
end

function VTerm:enc(k,d)
  local t=TP_x
  if self.menu~=nil and k~=1 then
    -- the list of CTRL+B: E2 picks a row, E3 changes a setting
    if k==2 then
      self:menu_select(d>0 and 1 or -1)
    else
      self:menu_change(d>0 and 1 or -1,false)
    end
    return
  end
  if k==1 then
    params:delta(t.."db",d)
    debounce_fn["1"]={15,function() return "vol: "..params:string(t.."db") end}
  elseif k==2 or k==3 then
    local knob=k-1
    params:delta(t.."knob"..knob,d)
    debounce_fn[""..k]={15,function() return params:string(t.."knob"..knob) end}
  end
end

function VTerm:key(k,z)
  if k==1 then
    self.k1=z==1
  elseif self.menu~=nil and not self.k1 then
    -- the list of CTRL+B: K3 does the row to the line, K2 closes it
    if z==1 and k==3 then
      self:rewrite(MENU[self.menu].op,false)
    elseif z==1 and k==2 then
      self.menu=nil
    end
  elseif k==2 and z==1 then
    if self.k1 then
      params:set(TP_x.."mute",1-params:get(TP_x.."mute"))
    else
      params:delta("track",-1)
    end
  elseif k==3 and z==1 then
    if self.k1 then
      params:set("play",1-params:get("play"))
    else
      params:delta("track",1)
    end
  end
end

-- the follow summary line, when shown, takes the bottom text row
function VTerm:summary_shown()
  return show_follow_summary and patterns[self.id]~=nil
end

-- where the idx-th note element of a text line is, as TLI reads it: an element starts at the
-- start of the line or after a bracket, or after a space when it begins with a-g, 0-9, "." or "-".
-- Other words after a space are modifiers of the element before them. Returns first,last char.
function VTerm:element_span(line,idx)
  local n=0
  local boundary=true
  local after_space=false
  local i=1
  while i<=#line do
    local c=line:sub(i,i)
    if c=="(" or c==")" then
      boundary=true
      after_space=false
      i=i+1
    elseif c:match("%s") then
      after_space=true
      i=i+1
    else
      local j=i
      while j<#line and not line:sub(j+1,j+1):match("[%s%(%)]") do
        j=j+1
      end
      if boundary or (after_space and c:match("[a-gA-G0-9%.%-\"]")) then
        n=n+1
        if n==idx then
          return i,j
        end
      end
      boundary=false
      after_space=false
      i=j+1
    end
  end
end

-- the notes sounding now, when this pattern is the one playing on the shown track.
-- Returns a table: text line number -> list of element indexes.
function VTerm:playing_elements()
  local t=tracks[TP_x]
  local ptn=patterns[self.id]
  if ptn==nil or ptn.tli==nil or ptn.tli.track==nil or params:get("play")==0 or t.CurrentPtn==nil
    or track_patterns[TP_x][t.CurrentPtn]~=self.id or t.PlayIndex<1 or (ptn.tli.pulses or 0)<1 then
    return nil
  end
  local pos=(t.PlayIndex-1)%ptn.tli.pulses+1
  local found=nil
  for _,d in ipairs(ptn.tli.track) do
    if d.line~=nil and d.idx~=nil and d.start<=pos and pos<d.start+math.max(d.duration or 1,1) then
      found=found or {}
      found[d.line]=found[d.line] or {}
      found[d.line][d.idx]=true
    end
  end
  return found
end

-- the header: the pattern's instrument number and name only, "I--" if it has none
function VTerm:header()
  local ptn=patterns[self.id]
  local n=ptn~=nil and ptn.instrument or 0
  if n==nil or n<=0 then
    return "I--"
  end
  local inst=instruments[n]
  local name=inst~=nil and inst.name or ""
  return string.format("I%02X",n)..(name~="" and " "..name or "")
end

function VTerm:redraw()
  screen.level(look.content)
  local x_offset=7
  local y_offset=6
  local last_row=self:summary_shown() and self.view.row+5 or math.huge
  local playing=self:playing_elements()
  local mk1,mk2=nil,nil
  if self.mark~=nil then
    mk1,mk2=self:marked()
  end
  for i,line in ipairs(self.lines) do
    if i>=self.view.row and i<=last_row then
      if mk1~=nil and i>=mk1 and i<=mk2 then
        -- a marked line (SHIFT+UP/DOWN)
        screen.level(look.row_bg)
        screen.rect(x_offset,8*(i-self.view.row+1)+y_offset-6,128-x_offset,8)
        screen.fill()
      end
      screen.level(look.content)
      screen.move(1+x_offset,8*(i-self.view.row+1)+y_offset)
      -- if i==4 then
      --   print(i,self.view.col,line:sub(self.view.col))
      -- end
      screen.text(line:sub(self.view.col))
      -- "_" under the note that is playing
      if playing~=nil and playing[i]~=nil then
        for idx,_ in pairs(playing[i]) do
          local a,b=self:element_span(line,idx)
          if a~=nil and a>=self.view.col then
            local x1=screen.text_extents(line:sub(self.view.col,b))
            local x0=x1-screen.text_extents(line:sub(a,b))
            screen.level(look.content)
            screen.rect(1+x_offset+x0,8*(i-self.view.row+1)+y_offset+1,math.max(x1-x0,2),1)
            screen.fill()
          end
        end
      end
    end
    if self.cursor.row==i then
      self.cursor.blink=self.cursor.blink+1
      if self.cursor.blink<7 then
        screen.level(5)
        screen.move(self.cursor.x+x_offset,8*(i-self.view.row+1)-6+y_offset)
        screen.line(self.cursor.x+x_offset,8*(i-self.view.row+1)+2+y_offset)
        screen.stroke()
      end
      if self.cursor.blink==10 then
        self.cursor.blink=0
      end
    end
  end

  screen.level(look.bar)
  screen.rect(7,0,128,7)
  screen.fill()
  screen.level(params:get(TP_x.."mute")==1 and look.bar_text_muted or look.bar_text)
  screen.move(8,6)
  if self.menu~=nil then
    screen.text(mk1~=nil and mk2>mk1 and string.format("REWRITE lines %d-%d",mk1,mk2) or "REWRITE line "..self.cursor.row)
  else
    screen.text(self:header())
  end

  if self:summary_shown() then
    screen.level(look.label)
    screen.move(1+x_offset,62)
    screen.text(patterns[self.id]:follow_summary())
  end

  if self.menu~=nil then
    self:draw_menu()
    return
  end

  for i=1,3 do
    local k=""..i
    if debounce_fn[k]~=nil then
      screen.level(debounce_fn[k][1])
      screen.move(128,15+(i-1)*8)
      screen.text_right(debounce_fn[k][2]())
    end
  end

end

-- the list of CTRL+B, over the right of the screen: the start of the line it works on stays in view
function VTerm:draw_menu()
  screen.level(0)
  screen.rect(MENU_X,8,128-MENU_X,56)
  screen.fill()
  screen.level(look.label)
  screen.rect(MENU_X,8,1,56)
  screen.fill()
  for i=self.menu_top,math.min(#MENU,self.menu_top+MENU_VISIBLE-1) do
    local r=MENU[i]
    local y=8*(i-self.menu_top+1)+7
    local selected=i==self.menu
    if selected then
      screen.level(look.row_bg)
      screen.rect(MENU_X+2,y-6,126-MENU_X,8)
      screen.fill()
    end
    screen.level(selected and look.selected or (r.value~=nil and look.label or look.text))
    screen.move(MENU_X+4,y)
    screen.text(r.label)
    local value=menu_value(r)
    if value~=nil then
      -- as much of the value as there is room for after the label (the long scale names)
      local room=127-(MENU_X+4)-screen.text_extents(r.label)-4
      while #value>1 and screen.text_extents(value)>room do
        value=value:sub(1,-2)
      end
      screen.move(127,y)
      screen.text_right(value)
    end
  end
end

return VTerm