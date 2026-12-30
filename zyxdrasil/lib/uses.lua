-- where it is used (CTRL+F; from Zyxi's lua/ui/uses.lua): on the Project and Pattern screens the
-- slots that hold the pattern under the cursor; on the Instrument screen the patterns that play the
-- instrument shown, each with its slots.
--   UP/DOWN, E2      pick one (PAGE UP/DOWN: PAGE_ROWS at a time)
--   ENTER, K3        to that slot on the Project screen
--   ESC, CTRL+F, K2  back to where it was asked
local uses={}

local VISIBLE=6

local function hex(n)
  return string.format("%02X",n)
end

function uses:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o.title=""
  o.items={} -- {pattern=,row=,track=}; row nil: the pattern is in no slot
  o.sel=1
  o.back=2
  return o
end

local function add_slots(items,n)
  local any=false
  for r=1,255 do
    for t=1,8 do
      if track_patterns[t][r]==n then
        table.insert(items,{pattern=n,row=r,track=t})
        any=true
      end
    end
  end
  return any
end

-- how many slots hold pattern n
function uses.slots(n)
  local items={}
  add_slots(items,n)
  return #items
end

-- what the list is of, before it is shown: "pattern" or "instrument" and its number; from: the
-- screen to go back to
function uses:ask(kind,n,from)
  self.items={}
  self.sel=1
  self.back=from or 2
  if kind=="pattern" then
    add_slots(self.items,n)
    self.title=string.format("P%s in %d slot%s",hex(n),#self.items,#self.items==1 and "" or "s")
  else
    local pats={}
    for pn,p in pairs(patterns) do
      if p.instrument==n then
        table.insert(pats,pn)
      end
    end
    table.sort(pats)
    for _,pn in ipairs(pats) do
      if not add_slots(self.items,pn) then
        table.insert(self.items,{pattern=pn})
      end
    end
    self.title=string.format("I%s in %d pattern%s",hex(n),#pats,#pats==1 and "" or "s")
  end
end

function uses:go()
  local it=self.items[self.sel]
  if it==nil then
    return
  elseif it.row==nil then
    show_message("P"..hex(it.pattern).." is in no slot")
  else
    screens[2]:goto_slot(it.track,it.row)
    goto_screen(2)
  end
end

function uses:keyboard(k,v)
  if v==0 then
    return
  end
  if (k=="ESC" or k=="BACKSPACE") and v==1 then
    goto_screen(self.back)
    return
  elseif k=="UP" then
    self.sel=self.sel-1
  elseif k=="DOWN" then
    self.sel=self.sel+1
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      self.sel=self.sel+(k=="PAGEUP" and -PAGE_ROWS or PAGE_ROWS)
    end
  elseif k=="HOME" then
    self.sel=1
  elseif k=="END" then
    self.sel=#self.items
  elseif (k=="ENTER" or k=="RIGHT") and v==1 then
    self:go()
    return
  end
  self.sel=util.clamp(self.sel,1,math.max(1,#self.items))
end

function uses:enc(k,d)
  if k==2 and d~=0 then
    self:keyboard(d>0 and "DOWN" or "UP",1)
  end
end

function uses:key(k,z)
  if z~=1 then
    return
  end
  if k==3 then
    self:go()
  elseif k==2 then
    goto_screen(self.back)
  end
end

function uses:help_rows()
  return help_.uses_rows(),"HELP where used"
end

function uses:redraw()
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text(self.title)
  if #self.items>VISIBLE then
    screen.move(127,6)
    screen.text_right(self.sel.."/"..#self.items)
  end
  if #self.items==0 then
    screen.level(look.text)
    screen.move(4,16)
    screen.text("nowhere")
    return
  end
  local top=util.clamp(self.sel-math.floor(VISIBLE/2),1,math.max(1,#self.items-VISIBLE+1))
  for i=top,math.min(#self.items,top+VISIBLE-1) do
    local it=self.items[i]
    local y=8*(i-top+1)+8
    local selected=i==self.sel
    if selected then
      screen.level(look.row_bg)
      screen.rect(0,y-6,128,8)
      screen.fill()
    end
    screen.level(selected and look.selected or look.text)
    screen.move(4,y)
    if it.row==nil then
      screen.text("P"..hex(it.pattern).."  in no slot")
    else
      -- the pattern, its row and the row's name, its track; "plays" while that slot plays
      local name=row_names[it.row]
      local t=tracks[it.track]
      local state=(params:get("play")==1 and t.CurrentPtn==it.row) and "plays" or (t.queuedRow==it.row and "waits" or nil)
      screen.text(look.left(4,"P"..hex(it.pattern).."  "..hex(it.row)..(name~=nil and (" "..name) or "").."  "..project_.track_label(it.track),state))
      if params:get("play")==1 and t.CurrentPtn==it.row then
        screen.move(127,y)
        screen.text_right("plays")
      elseif t.queuedRow==it.row then
        screen.move(127,y)
        screen.text_right("waits")
      end
    end
  end
end

return uses
