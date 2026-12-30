-- the oilcan kit list of the Instrument screen (CTRL+O on an oilcan instrument).
-- Lists the .oilkit files in data/zyxdrasil/oilcan/. ENTER loads a kit into the instrument's 7 timbres
-- and stays in the list; the first row saves the current timbres as a new kit; CTRL+S twice
-- overwrites the selected kit. CTRL+O, TAB or K2 goes back (handled by the Instrument screen).
local Kitlist={}

local VISIBLE_ROWS=7
local CONFIRM_SECONDS=3

function Kitlist:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o.kits={}
  o.row=1
  o.top=1
  o.marked=nil -- the kit last loaded or saved: marked "current"
  o.confirm=nil -- {name,time}: CTRL+S was pressed once on this kit
  return o
end

function Kitlist.dir()
  return _path.data.."zyxdrasil/oilcan/"
end

-- read the folder again; keep the selection on the named kit if given
function Kitlist:refresh(select_name)
  self.kits={}
  for _,f in ipairs(util.scandir(Kitlist.dir()) or {}) do
    local name=f:match("^(.+)%.oilkit$")
    if name~=nil then
      table.insert(self.kits,name)
    end
  end
  table.sort(self.kits)
  if select_name~=nil then
    for i,name in ipairs(self.kits) do
      if name==select_name then
        self.row=i+1
      end
    end
  end
  self:select(0)
end

-- rows: 1 is "save as new kit", 2.. are the kits
function Kitlist:count()
  return #self.kits+1
end

function Kitlist:kit()
  return self.kits[self.row-1]
end

function Kitlist:select(d)
  self.row=util.clamp(self.row+d,1,self:count())
  if self.row<self.top then
    self.top=self.row
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
  self.confirm=nil
end

-- a file name from the instrument name: lower case, letters, digits, - and _
local function file_name(inst)
  local base=(inst.name or ""):lower():gsub("[^%w%-_]+","-"):gsub("^%-+",""):gsub("%-+$","")
  if base=="" then
    base="kit"
  end
  local name=base
  local n=1
  while util.file_exists(Kitlist.dir()..name..".oilkit") do
    n=n+1
    name=base.."-"..n
  end
  return name
end

function Kitlist:load(inst)
  local name=self:kit()
  if name==nil then
    return
  end
  if instrument_.import_oilkit(inst,Kitlist.dir()..name..".oilkit") then
    self.marked=name
    show_message("loaded "..name)
  end
end

function Kitlist:save_new(inst)
  util.make_dir(Kitlist.dir())
  local name=file_name(inst)
  instrument_.save_oilkit(inst,Kitlist.dir()..name..".oilkit")
  self.marked=name
  self:refresh(name)
  show_message("saved "..name)
end

function Kitlist:overwrite(inst)
  local name=self:kit()
  if name==nil then
    show_message("ENTER saves a new kit")
    return
  end
  local now=util.time()
  if self.confirm~=nil and self.confirm[1]==name and now-self.confirm[2]<=CONFIRM_SECONDS then
    instrument_.save_oilkit(inst,Kitlist.dir()..name..".oilkit")
    self.confirm=nil
    self.marked=name
    show_message("saved "..name)
  else
    self.confirm={name,now}
    show_message("CTRL+S again to overwrite",CONFIRM_SECONDS)
  end
end

-- ENTER / K3
function Kitlist:choose(inst)
  if self.row==1 then
    self:save_new(inst)
  else
    self:load(inst)
  end
end

function Kitlist:keyboard(inst,k,v)
  if v==0 then
    return
  end
  if k=="UP" then
    self:select(-1)
  elseif k=="DOWN" then
    self:select(1)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      for i=1,PAGE_ROWS do self:select(k=="PAGEUP" and -1 or 1) end
    end
  elseif k=="ENTER" and v==1 then
    self:choose(inst)
  elseif k=="CTRL+S" and v==1 then
    self:overwrite(inst)
  end
end

function Kitlist:enc(inst,k,d)
  if k==2 and d~=0 then
    self:select(d>0 and 1 or -1)
  end
end

function Kitlist:key(inst,k,z)
  if k==3 and z==1 then
    self:choose(inst)
  end
end

function Kitlist:redraw(inst)
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text("KITS")
  screen.move(127,6)
  screen.text_right(look.value(1,"KITS","I"..instrument_.hex(inst.id)..(inst.name~="" and " "..inst.name or "")))

  for i=self.top,math.min(self:count(),self.top+VISIBLE_ROWS-1) do
    local y=8*(i-self.top+1)+7
    local selected=i==self.row
    if selected then
      screen.level(look.row_bg)
      screen.rect(0,y-6,128,8)
      screen.fill()
    end
    screen.move(2,y)
    if i==1 then
      screen.level(selected and look.selected or look.text)
      screen.text("+ save as new kit")
    else
      local name=self.kits[i-1]
      screen.level(selected and look.selected or look.text)
      screen.text(look.left(2,name,name==self.marked and "current" or nil))
      if name==self.marked then
        screen.move(127,y)
        screen.level(selected and look.selected or look.label)
        screen.text_right("current")
      end
    end
  end
  if #self.kits==0 then
    screen.level(look.label)
    screen.move(2,31)
    screen.text("no kits in zyxdrasil/oilcan")
  end
end

return Kitlist
