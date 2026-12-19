-- the instrument library: instruments saved on their own, to load into any project. The Instrument
-- screen's top row has two fields, save and load (lib/clade.lua).
--   save   writes the shown instrument to data/zyxdrasil/instruments/<name>.json, under its name
--          (no name: name it first); a name already saved needs ENTER again within CONFIRM_SECONDS
--   load   this list: UP/DOWN (E2) pick, ENTER (K3) loads into the shown instrument's number, ESC (K2)
--          back. The number stays, so every pattern using it plays the loaded sound; one in use or
--          edited needs ENTER again.
-- A saved instrument is what a project keeps of it (Instrument.dumps): type, settings, knobs, LFOs,
-- the sample's path and its cursors, oilcan timbres. A sample that isn't there is looked for as after a
-- project load (Instrument.find_missing).
local Instlib={}

local VISIBLE_ROWS=6
local CONFIRM_SECONDS=2

function Instlib:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o.list={} -- {file=, name=, type=}
  o.row=1
  o.top=1
  o.confirm=nil -- {what="save"|"load", key=, time=}: ENTER again to go ahead
  return o
end

function Instlib.dir()
  return _path.data.."zyxdrasil/instruments/"
end

-- the file for a name: lower case, letters, digits, - and _
function Instlib.file_for(name)
  local base=(name or ""):lower():gsub("[^%w%-_]+","-"):gsub("^%-+",""):gsub("%-+$","")
  if base=="" then
    return nil
  end
  return Instlib.dir()..base..".json"
end

-- asked again within CONFIRM_SECONDS for the same thing?
function Instlib:confirmed(what,key)
  local now=util.time()
  local c=self.confirm
  if c~=nil and c.what==what and c.key==key and now-c.time<=CONFIRM_SECONDS then
    self.confirm=nil
    return true
  end
  self.confirm={what=what,key=key,time=now}
  return false
end

-- "again?" on the save field while a replace waits for its second ENTER
function Instlib:save_waiting(inst)
  local c=self.confirm
  return c~=nil and c.what=="save" and c.key==inst.id and util.time()-c.time<=CONFIRM_SECONDS
end

-- save the instrument; returns "name" when it has no name yet (the screen moves to the name row)
function Instlib:save(inst)
  local path=Instlib.file_for(inst.name)
  if path==nil then
    show_message("name it first")
    return "name"
  end
  if util.file_exists(path) and not self:confirmed("save",inst.id) then
    show_message("ENTER again: replace "..inst.name,CONFIRM_SECONDS)
    return
  end
  util.make_dir(Instlib.dir())
  local data=instrument_.dumps(inst)
  data.id=nil -- it takes the number it is loaded into
  if projectfile_.write_json(path,data) then
    show_message("saved "..inst.name)
  else
    show_message("could not save "..inst.name)
  end
end

-- read the folder again
function Instlib:refresh()
  self.list={}
  for _,f in ipairs(util.scandir(Instlib.dir()) or {}) do
    if f:match("%.json$") then
      local data=projectfile_.read_json(Instlib.dir()..f)
      if data~=nil and schema.types[data.type]~=nil then
        table.insert(self.list,{file=Instlib.dir()..f,name=(data.name or "")~="" and data.name or f:gsub("%.json$",""),
          type=data.type})
      end
    end
  end
  table.sort(self.list,function(a,b) return a.name:lower()<b.name:lower() end)
  self.confirm=nil
  self:select(0)
end

function Instlib:select(d)
  self.row=util.clamp(self.row+d,1,math.max(#self.list,1))
  if self.row<self.top then
    self.top=self.row
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
  if d~=0 then
    self.confirm=nil
  end
end

-- load the selected one into inst's number; returns true when it did (the screen goes back)
function Instlib:load(inst)
  local e=self.list[self.row]
  if e==nil then
    return false
  end
  if (inst.dirty or instrument_.users(inst.id)>0) and not self:confirmed("load",e.file) then
    return false -- the list's bottom line asks for ENTER again
  end
  local data=projectfile_.read_json(e.file)
  if data==nil then
    show_message("could not read "..e.name)
    return false
  end
  data.id=inst.id
  local new=instrument_.loads(data)
  if new==nil then
    show_message("could not load "..e.name)
    return false
  end
  -- tracks playing the number get the new sound; patterns using it read hex or notes by its type
  for _,t in ipairs(tracks or {}) do
    if t.loaded_inst==new.id then
      t:instrument_reloaded(true)
    end
  end
  for _,ptn in pairs(patterns) do
    if ptn.instrument==new.id then
      ptn:parse_tli()
    end
  end
  local missing=instrument_.samples_text(instrument_.find_missing({new}))
  instrument_.sample(new)
  show_message("loaded "..e.name.." into I"..instrument_.hex(new.id)..(missing~=nil and ", "..missing or ""))
  return true
end

function Instlib:keyboard(inst,k,v)
  if v==0 then
    return false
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
    return self:load(inst)
  end
  return false
end

function Instlib:enc(inst,k,d)
  if k==2 and d~=0 then
    self:select(d>0 and 1 or -1)
  end
end

function Instlib:redraw(inst)
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text("LOAD INTO I"..instrument_.hex(inst.id))
  screen.move(127,6)
  if #self.list>0 then
    screen.text_right(self.row.." / "..#self.list)
  end
  for i=self.top,math.min(#self.list,self.top+VISIBLE_ROWS-1) do
    local e=self.list[i]
    local y=8*(i-self.top+1)+7
    local selected=i==self.row
    if selected then
      screen.level(look.row_bg)
      screen.rect(0,y-6,128,8)
      screen.fill()
    end
    screen.level(selected and look.selected or look.text)
    screen.move(2,y)
    screen.text(e.name)
    screen.move(127,y)
    screen.level(selected and look.selected or look.label)
    screen.text_right(schema.type_name(e.type))
  end
  screen.level(look.label)
  if #self.list==0 then
    screen.move(2,31)
    screen.text("none saved yet")
  end
  screen.move(2,63)
  local c=self.confirm
  if c~=nil and c.what=="load" and util.time()-c.time<=CONFIRM_SECONDS then
    screen.text("ENTER again: replace I"..instrument_.hex(inst.id))
  else
    screen.text("ENTER load   ESC back")
  end
end

return Instlib
