local VTerm={}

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

function VTerm:copy()
  -- copy the current line
  vterm_clipboard = ""..self.lines[self.cursor.row]
  show_message("copied")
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
  if vterm_clipboard_all==nil then
    do return end
  end
  self.lines = vterm_clipboard_all
  self.history_dirty=true
  show_message("pasted all")
end
function VTerm:paste()
  -- paste the line after the current
  if vterm_clipboard==nil then
    do return end
  end
  local lines={}
  for i,v in ipairs(self.lines) do
    if i==self.cursor.row then
      table.insert(lines,vterm_clipboard)
    end
    table.insert(lines,v)
  end
  self:load_text(table.concat(lines,"\n"))
  self.history_dirty=true
  show_message("pasted")
end

function VTerm:remove()
  local lines={}
  for i,v in ipairs(self.lines) do
    if i~=self.cursor.row then
      table.insert(lines,v)
    end
  end
  self:load_text(table.concat(lines,"\n"))
  self.history_dirty=true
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

function VTerm:change_octave_in_line(str,octave_change)
  for i=2,#str do
    local c1=str:sub(i,i)
    local c0=str:sub(i-1,i-1)
    local c1neg=str:sub(i-2,i-2)
    if tonumber(c1)~=nil and 
      (c0==";" or  (string.byte(c0)>=string.byte("a") and string.byte(c0)<=string.byte("g")) or c0=="#") then
      str=str:sub(1,i-1)..math.floor(tonumber(c1)+octave_change)..str:sub(i+1)
    elseif tonumber(c1)~=nil and c0=="-" and (c1neg==";" or  (string.byte(c1neg)>=string.byte("a") and string.byte(c1neg)<=string.byte("g")) or c1neg=="#")  then 
        str=str:sub(1,i-2)..math.floor(tonumber(c0..c1)+octave_change)..str:sub(i+1)
    end
  end
  return str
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

function VTerm:keyboard(k,v)
  local upper=false
  if k=="BACKSPACE" then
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
  elseif k=="CTRL+UP" then
    self.lines[self.cursor.row]=self:change_octave_in_line(self.lines[self.cursor.row],v)
  elseif k=="CTRL+DOWN" then
    self.lines[self.cursor.row]=self:change_octave_in_line(self.lines[self.cursor.row],-1*v)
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
  elseif k=="CTRL+Y" then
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
      self:remove()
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
      unknown=true
      dprint("vterm: unknown character: "..k)
    end
    if not unknown then
      self:cursor_insert(upper and k or string.lower(k))
    end
  end
end

function VTerm:enc(k,d)
  local t=TP_x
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
      if boundary or (after_space and c:match("[a-gA-G0-9%.%-]")) then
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
  for i,line in ipairs(self.lines) do
    if i>=self.view.row and i<=last_row then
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
  screen.text(self:header())

  if self:summary_shown() then
    screen.level(look.label)
    screen.move(1+x_offset,62)
    screen.text(patterns[self.id]:follow_summary())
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

return VTerm