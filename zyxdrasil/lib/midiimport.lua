-- the MIDI import page of the Pattern screen (CTRL+O): pick a .mid file, then its track, bars, grid and
-- velocity; ENTER writes it as the pattern's text and parses it. CTRL+Z on the Pattern screen undoes it.
-- The files start in data/zyxdrasil/midi/; the list can go anywhere in dust. The text is made by
-- lib/midifile.lua (one line per beat).
--
--   files:   UP/DOWN, E2 choose; ENTER, RIGHT or K3 open a folder or a file; LEFT, BACKSPACE or K2 go up
--            (K2 in the start folder leaves)
--   options: UP/DOWN, E2 pick a row; LEFT/RIGHT, E3 change it; ENTER or K3 import; BACKSPACE or K2 go back
--            to the files
--   ESC or CTRL+O leaves (CTRL+O is the Pattern screen's)
local MidiImport={}

local VISIBLE_ROWS=6
local ROWS={"track","from bar","bars","grid","velocity"}

function MidiImport:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o.stage="files" -- "files" or "options"
  o.dir=nil
  o.entries={}
  o.row=1
  o.top=1
  o.opt=1
  o.grid=midifile_.DEFAULT_GRID -- kept from import to import
  o.velocity=false
  return o
end

function MidiImport.start_dir()
  return _path.data.."zyxdrasil/midi/"
end

local function root()
  return _path.dust
end

-- open the page: the file list where it was last (or the start folder)
function MidiImport:open()
  util.make_dir(MidiImport.start_dir())
  self.stage="files"
  self:list(self.dir or MidiImport.start_dir(),self.file_name)
end

local function is_midi(name)
  local l=name:lower()
  return l:match("%.mid$")~=nil or l:match("%.midi$")~=nil
end

-- read a folder: its folders, then its .mid files; select the named entry if given
function MidiImport:list(dir,select_name)
  self.dir=dir
  self.entries={}
  for _,f in ipairs(util.scandir(dir) or {}) do
    if f:sub(-1)=="/" then
      table.insert(self.entries,{name=f,folder=true})
    elseif is_midi(f) then
      table.insert(self.entries,{name=f})
    end
  end
  self.row=1
  self.top=1
  for i,e in ipairs(self.entries) do
    if e.name==select_name then
      self.row=i
    end
  end
  self:select(0)
end

function MidiImport:select(d)
  self.row=util.clamp(self.row+d,1,math.max(1,#self.entries))
  if self.row<self.top then
    self.top=self.row
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
end

-- up a folder, never above dust. Returns false when already at the top.
function MidiImport:go_up()
  if self.dir==root() or #self.dir<=#root() then
    return false
  end
  local parent,name=self.dir:match("^(.*/)([^/]+/)$")
  if parent==nil then
    return false
  end
  self:list(parent,name)
  return true
end

-- ENTER on the file list: into a folder, or read the file and show its options
function MidiImport:choose()
  local e=self.entries[self.row]
  if e==nil then
    return
  end
  if e.folder then
    self:list(self.dir..e.name)
    return
  end
  local song,err=midifile_.read(self.dir..e.name)
  if song==nil then
    show_message(err or "can't read file")
    return
  end
  local sources=midifile_.sources(song)
  if #sources==0 then
    show_message("no notes in "..e.name)
    return
  end
  self.song=song
  self.sources=sources
  self.file_name=e.name
  self.src=1
  self.opt=1
  self:reset_bars()
  self.stage="options"
end

-- the whole of the chosen track's notes, up to MAX_BARS
function MidiImport:reset_bars()
  self.bar_count=midifile_.bar_count(self.song,self.sources[self.src])
  self.from_bar=1
  self.bars=math.min(self.bar_count,midifile_.MAX_BARS)
  self:preview()
end

function MidiImport:max_bars()
  return math.max(1,math.min(midifile_.MAX_BARS,self.bar_count-self.from_bar+1))
end

local function notes(n)
  return n..(n==1 and " note" or " notes")
end

-- "drum" or "oilcan" when the pattern reads its text as hex digits, "clip" for clips (no notes)
local function hex_kind(ptn)
  local itype=ptn~=nil and ptn:instrument_type() or nil
  if itype==TYPE_DRUM then
    return "drum"
  elseif itype==TYPE_OILCAN then
    return "oilcan"
  elseif itype==TYPE_CLIP then
    return "clip"
  end
end

function MidiImport:convert(ptn)
  local hex=hex_kind(ptn)
  return midifile_.convert(self.song,{
    source=self.sources[self.src],
    from_bar=self.from_bar,
    bars=self.bars,
    grid=self.grid,
    velocity=self.velocity,
    hex=(hex=="drum" or hex=="oilcan") and hex or nil,
    filename=self.file_name,
  })
end

-- the note count shown under the options
function MidiImport:preview(ptn)
  local ok,_,info=pcall(function()
    return self:convert(ptn)
  end)
  self.info=ok and info or nil
end

function MidiImport:change(d)
  local row=ROWS[self.opt]
  if row=="track" then
    local n=util.clamp(self.src+d,1,#self.sources)
    if n~=self.src then
      self.src=n
      self:reset_bars()
    end
  elseif row=="from bar" then
    self.from_bar=util.clamp(self.from_bar+d,1,self.bar_count)
    self.bars=util.clamp(self.bars,1,self:max_bars())
  elseif row=="bars" then
    self.bars=util.clamp(self.bars+d,1,self:max_bars())
  elseif row=="grid" then
    self.grid=util.clamp(self.grid+d,1,#midifile_.GRIDS)
  elseif row=="velocity" then
    self.velocity=d>0
  end
end

-- write the text into the pattern and parse it. The text it had stays in the history: CTRL+Z gets it
-- back (CTRL+S then plays it again). Returns true when done.
function MidiImport:import(ptn)
  if ptn==nil then
    show_message("no pattern here")
    return false
  end
  if hex_kind(ptn)=="clip" then
    show_message("clip patterns take no notes")
    return false
  end
  local text,info=self:convert(ptn)
  if info.notes==0 then
    show_message(info.dropped>0 and "no notes in the slices' range" or "no notes in these bars")
    return false
  end
  local vt=ptn.states[STATE_VTERM]
  local current=vt:get_text()
  if #vt.history==0 then
    vt.history={current}
    vt.history_pos=1
  elseif vt.history[vt.history_pos]~=current then
    -- edits not yet saved: keep them as a step to undo to
    for i=#vt.history,vt.history_pos+1,-1 do
      vt.history[i]=nil
    end
    table.insert(vt.history,current)
    vt.history_pos=#vt.history
  end
  vt.history_dirty=false
  vt:load_text(text)
  vt.view={row=1,col=1}
  vt.cursor={row=1,col=0,x=0,blink=0}
  vt:move_cursor(0,0)
  vt:save() -- parses it and adds it to the history
  local msg=string.format("P%02X: %s",ptn.id,notes(info.notes))
  if info.dropped>0 then
    msg=msg..", "..info.dropped.." left out"
  end
  show_message(msg,3)
  return true
end

-- keys: returns true when the page should close
function MidiImport:keyboard(k,v,ptn)
  if v==0 then
    return false
  end
  if k=="ESC" then
    return v==1
  end
  if self.stage=="files" then
    if k=="UP" or k=="DOWN" then
      self:select(k=="UP" and -1 or 1)
    elseif (k=="PAGEUP" or k=="PAGEDOWN") and v==1 then
      self:select((k=="PAGEUP" and -1 or 1)*PAGE_ROWS)
    elseif (k=="ENTER" or k=="RIGHT") and v==1 then
      self:choose()
      self:preview(ptn)
    elseif (k=="LEFT" or k=="BACKSPACE") and v==1 then
      self:go_up()
    end
  else
    if k=="UP" or k=="DOWN" then
      self.opt=util.clamp(self.opt+(k=="UP" and -1 or 1),1,#ROWS)
    elseif k=="LEFT" or k=="RIGHT" or k=="SHIFT+LEFT" or k=="SHIFT+RIGHT" then
      local d=(k:match("LEFT") and -1 or 1)*(k:match("SHIFT") and 4 or 1)
      self:change(d)
      self:preview(ptn)
    elseif k=="ENTER" and v==1 then
      return self:import(ptn)
    elseif k=="BACKSPACE" and v==1 then
      self.stage="files"
    end
  end
  return false
end

function MidiImport:enc(k,d,ptn)
  if d==0 then
    return
  end
  local s=d>0 and 1 or -1
  if self.stage=="files" then
    if k==2 or k==3 then
      self:select(s)
    end
  elseif k==2 then
    self.opt=util.clamp(self.opt+s,1,#ROWS)
  elseif k==3 then
    self:change(s)
    self:preview(ptn)
  end
end

-- returns true when the page should close
function MidiImport:key(k,z,ptn)
  if z~=1 then
    return false
  end
  if k==3 then
    if self.stage=="files" then
      self:choose()
      self:preview(ptn)
    else
      return self:import(ptn)
    end
  elseif k==2 then
    if self.stage=="options" then
      self.stage="files"
    elseif self.dir==MidiImport.start_dir() or not self:go_up() then
      return true
    end
  end
  return false
end

-- the folder, shown from dust: "data/zyxdrasil/midi/"
local function short_dir(dir)
  local d=dir:sub(1,#root())==root() and dir:sub(#root()+1) or dir
  return d=="" and "dust/" or d
end

-- text cut from the left to fit width w
local function fit_left(s,w)
  while #s>1 and screen.text_extents(s)>w do
    s=s:sub(2)
  end
  return s
end

local function fit_right(s,w)
  while #s>1 and screen.text_extents(s)>w do
    s=s:sub(1,-2)
  end
  return s
end

function MidiImport:value(row)
  if row=="track" then
    return midifile_.source_label(self.sources[self.src])
  elseif row=="from bar" then
    return self.from_bar.." of "..self.bar_count
  elseif row=="bars" then
    return ""..self.bars
  elseif row=="grid" then
    return midifile_.GRIDS[self.grid].name
  elseif row=="velocity" then
    return self.velocity and "on" or "off"
  end
end

-- drawn right of the Pattern screen's side strip (x 7-127)
function MidiImport:redraw(ptn)
  screen.level(look.bar)
  screen.rect(7,0,121,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(8,6)
  screen.text("MIDI")
  if self.stage=="files" then
    screen.move(127,6)
    screen.text_right(fit_left(short_dir(self.dir or ""),96))
    for i=self.top,math.min(#self.entries,self.top+VISIBLE_ROWS-1) do
      local y=8*(i-self.top+1)+7
      local e=self.entries[i]
      if i==self.row then
        screen.level(look.row_bg)
        screen.rect(7,y-6,121,8)
        screen.fill()
      end
      screen.level(i==self.row and look.selected or (e.folder and look.label or look.text))
      screen.move(9,y)
      screen.text(fit_right(e.name,116))
    end
    if #self.entries==0 then
      screen.level(look.label)
      screen.move(9,23)
      screen.text("no .mid files here: copy")
      screen.move(9,31)
      screen.text("them to data/zyxdrasil/midi")
    end
    return
  end
  screen.move(127,6)
  screen.text_right(fit_right(self.file_name or "",96))
  for i,row in ipairs(ROWS) do
    local y=8*i+7
    local selected=i==self.opt
    if selected then
      screen.level(look.row_bg)
      screen.rect(7,y-6,121,8)
      screen.fill()
    end
    screen.level(selected and look.selected or look.label)
    screen.move(9,y)
    screen.text(row)
    screen.level(selected and look.selected or look.text)
    screen.move(127,y)
    screen.text_right(fit_right(self:value(row),76))
  end
  -- what ENTER does
  screen.level(look.label)
  screen.move(9,62)
  local kind=hex_kind(ptn)
  if kind=="clip" then
    screen.text("clip patterns take no notes")
  elseif self.info~=nil then
    local s="ENTER: "..notes(self.info.notes)
    if self.info.dropped>0 then
      s=s..string.format(", %d out of %s",self.info.dropped,kind=="drum" and "0-f" or "0-6")
    end
    screen.text(fit_right(s,116))
  end
end

return MidiImport
