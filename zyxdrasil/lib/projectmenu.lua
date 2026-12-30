-- the Project settings page: CTRL+U from any screen; again does nothing (CTRL+K etc. leave it).
-- CTRL+S on the Project screen quick-saves (the first time, this page asks for a name).
--   UP/DOWN, E2      pick a row (PAGE UP/DOWN: PAGE_ROWS at a time, in the lists too)
--   ENTER, K3        do it (RIGHT too, on the rows and in the lists)
--   LEFT/RIGHT, E3   change a setting (tempo, launch quantize, swing, MIDI feedback)
--   SHIFT+LEFT/RIGHT  a bigger step, where a row has one (tempo: 10 BPM)
--   ESC, K2          back from the name or the list
-- Rows: quick save (the current project; the first time it asks for a name), save as, load,
-- make bundle (saves, then zips the project with its samples) and load bundle, merge (another
-- project or a zxcvbn PSET, placed on the Project screen: lib/merge.lua), new project and template
-- (the saved project a new one starts as; BACKSPACE on the row: none); save all
-- instruments (to the instrument library: lib/instlib.lua) and clean up (deletes the patterns in no
-- slot and the instruments nothing uses: Project.cleanup), each ENTER twice, with what they'd do
-- shown as the row's value; then the
-- playback settings, the record page's metronome (lib/recorder.lua) and MIDI feedback (lib/midifb.lua):
-- params saved with the project. Launch quantize, swing, the metronome and MIDI feedback are kept out
-- of the PARAMS menu; tempo is the norns clock's
-- own (PARAMS > CLOCK has it too).
-- Saving and loading are in lib/projectfile.lua, bundles in lib/bundle.lua.
local projectmenu={}

-- id: an action (ENTER); param: a setting (LEFT/RIGHT); heading: drawn, never selected
-- big: the SHIFT+LEFT/RIGHT step (none: SHIFT steps 1); unit: drawn after the value
local ROWS={
  {id="quick",label="quick save"},
  {id="save_as",label="save as"},
  {id="load",label="load"},
  {id="make_bundle",label="make bundle"},
  {id="load_bundle",label="load bundle"},
  {id="merge",label="merge"},
  {id="new",label="new project"},
  {id="template",label="template"},
  {id="save_insts",label="save all instruments"},
  {id="cleanup",label="clean up"},
  {id="recover",label="recover unsaved work"},
  {param="autosave",label="autosave"},
  {param="load_default",label="load last at start"},
  {id="update",label="update zyxdrasil"},
  {heading="playback"},
  {param="clock_tempo",label="tempo",big=10,unit=" bpm"},
  {param="launch_quant",label="launch quantize"},
  {param="swing",label="swing"},
  {param="lap_timer",label="lap timer"},
  {heading="recording"},
  {param="metronome",label="metronome"},
  {param="metronome_level",label="metronome level",big=6},
  {heading="controllers"},
  {param="midi_feedback",label="MIDI feedback"},
  {param="midi_program_base",label="MIDI programs from"},
  -- a Launchpad Pro (lib/launchpad.lua): this norns', not saved with the project
  {param="launchpad_velocity",label="LP note velocity"},
  {param="launchpad_throw_velocity",label="LP throw velocity"},
  {param="launchpad_dj",label="LP dj filter"},
  {param="launchpad_port",label="launchpad port"},
}
projectmenu.ROWS=ROWS
local VISIBLE=6
local CONFIRM_SECONDS=2

function projectmenu:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function projectmenu:init()
  self.top=1 -- first row shown
  self.mode="menu" -- menu, name (typing a name for save as) or list (picking a project or bundle)
  self.list_kind="projects" -- what the list shows: "projects", "bundles", "merge" (projects, then zxcvbn PSETs) or "template"
  self.after_save=nil -- "bundle": the name typed is saved, then bundled
  self.row=1
  self.text=""
  self.names={}
  self.pick=1
  self.confirm=nil -- {what=, name=, until_time=}: ENTER again to go ahead
end

function projectmenu:open()
  self.mode="menu"
  self.confirm=nil
  self.after_save=nil
end

-- CTRL+S on the Project screen: save under the current name; the first time, this page asks one
function projectmenu:quick_save()
  self:open()
  if projectfile_.current~=nil then
    self:save(projectfile_.current)
  else
    self.mode="name"
    self.text=""
    goto_screen(9)
  end
end

-- UP/DOWN: the next row that isn't a heading; the selected row (and its heading) kept on screen
function projectmenu:select_row(d)
  local n=self.row
  repeat
    n=n+d
  until n<1 or n>#ROWS or ROWS[n].heading==nil
  if n>=1 and n<=#ROWS then
    self.row=n
  end
  local first=self.row
  if first>1 and ROWS[first-1].heading~=nil then
    first=first-1
  end
  if first<self.top then
    self.top=first
  elseif self.row>self.top+VISIBLE-1 then
    self.top=self.row-VISIBLE+1
  end
end

-- a setting row: one step
function projectmenu:change(r,d)
  if r~=nil and r.param~=nil then
    params:delta(r.param,d)
  end
end

-- the key's character for a name: letters (SHIFT: capitals), digits, - and _ (SPACE types _)
local function typed_char(k)
  if k=="SPACE" or k=="SHIFT+MINUS" then
    return "_"
  elseif k=="MINUS" then
    return "-"
  elseif #k==1 and k:match("[%w]") then
    return k:lower()
  elseif k:sub(1,6)=="SHIFT+" and #k==7 and k:sub(7):match("%a") then
    return k:sub(7)
  end
end

local function back_to_project()
  goto_screen(2)
end

-- ENTER twice for things that throw work away
function projectmenu:confirmed(what,name,message)
  local c=self.confirm
  if c~=nil and c.what==what and c.name==name and util.time()<=c.until_time then
    self.confirm=nil
    return true
  end
  self.confirm={what=what,name=name,until_time=util.time()+CONFIRM_SECONDS}
  show_message(message)
  return false
end

function projectmenu:save(name)
  local ok,why=projectfile_.save(name)
  if not ok then
    show_message(why)
    return
  end
  if self.after_save=="bundle" then
    self.after_save=nil
    self:bundle()
    return
  end
  show_message("saved "..projectfile_.current)
  back_to_project()
end

-- the saved project, zipped with its samples (in the background)
function projectmenu:bundle()
  local ok,why=bundle_.make(projectfile_.current)
  if ok then
    show_message("bundling "..projectfile_.current.."...",3)
    back_to_project()
  else
    show_message(why)
  end
end

-- the merge list: the saved projects, then the zxcvbn PSETs. Entries are {label=, value=, project=}
-- or {label=, value=, pset=<path>}.
local function merge_items()
  local items={}
  for _,name in ipairs(projectfile_.list()) do
    table.insert(items,{label=name,value=name==projectfile_.current and "current" or nil,project=name})
  end
  for _,p in ipairs(merge_.zxcvbn_list()) do
    table.insert(items,{label=string.format("%02d %s",p.number,p.name),value="zxcvbn",pset=p.file})
  end
  return items
end

function projectmenu:open_list(kind)
  self.list_kind=kind
  if kind=="merge" then
    self.items=merge_items()
    self.names={}
    for i,item in ipairs(self.items) do
      self.names[i]=item.label
    end
  else
    self.names=kind=="bundles" and bundle_.list() or projectfile_.list(kind=="projects") -- to load: the newest first
  end
  if #self.names==0 then
    show_message(kind=="bundles" and "no bundles in data/zyxdrasil/bundles"
      or kind=="merge" and "no projects or zxcvbn PSETs" or "no projects yet")
    return
  end
  self.mode="list"
  self.pick=1
  local template=kind=="template" and projectfile_.template() or nil
  for i,n in ipairs(self.names) do
    if (kind=="projects" and n==projectfile_.current) or (template~=nil and n==template) then
      self.pick=i
    end
  end
  self.confirm=nil
end

function projectmenu:do_row()
  local r=ROWS[self.row]
  if bundle_.busy() and r.id~="quick" and r.id~="save_as" then
    show_message("busy: "..bundle_.status())
  elseif r.id=="make_bundle" then
    if projectfile_.current~=nil then
      local ok,why=projectfile_.save(projectfile_.current)
      if ok then
        self:bundle()
      else
        show_message(why)
      end
    else
      -- not saved yet: a name first
      self.mode="name"
      self.text=""
      self.after_save="bundle"
    end
  elseif r.id=="load_bundle" then
    self:open_list("bundles")
  elseif r.id=="quick" then
    if projectfile_.current~=nil then
      self:save(projectfile_.current)
    else
      self.mode="name"
      self.text=""
    end
  elseif r.id=="save_as" then
    self.mode="name"
    self.text=projectfile_.current or ""
    self.confirm=nil
    self.after_save=nil
  elseif r.id=="recover" then
    -- the recovery copy the autosave keeps (zyxdrasil.lua autosave_tick)
    local info=projectfile_.recovery_info()
    if info==nil then
      show_message("nothing to recover")
    elseif self:confirmed("recover","",string.format("ENTER again: %s, %s",info.of~="" and info.of or "no name",info.saved:sub(6,16))) then
      local ok,why=projectfile_.recovery_load()
      if ok then
        show_message(why~=nil and ("recovered: "..why) or "recovered: save to keep it",4)
        back_to_project()
      else
        show_message(why)
      end
    end
  elseif r.id=="update" then
    script_update() -- Maiden's update of the script (zyxdrasil.lua)
  elseif r.id=="load" then
    self:open_list("projects")
  elseif r.id=="merge" then
    self:open_list("merge")
  elseif r.id=="new" then
    if self:confirmed("new","",project_unsaved() and "unsaved work! ENTER: new project" or "ENTER again: new project") then
      projectfile_.recovery_clear()
      local template,why=projectfile_.new_project()
      autosave_saved() -- what it starts as counts as saved
      if template~=nil then
        show_message("new from "..template..(why~=nil and (": "..why) or ""),why~=nil and 4 or nil)
      else
        show_message("new project")
      end
      back_to_project()
    end
  elseif r.id=="template" then
    self:open_list("template")
  elseif r.id=="save_insts" then
    local plan=instlib_.save_all_plan()
    if #plan==0 then
      show_message("no instruments to save")
      return
    end
    local replaces=0
    for _,e in ipairs(plan) do
      if e.replaces then
        replaces=replaces+1
      end
    end
    local msg=replaces>0 and string.format("ENTER again: replaces %d",replaces)
      or string.format("ENTER again: save %d",#plan)
    if self:confirmed("save_insts","",msg) then
      local saved,failed=instlib_.save_all(plan)
      show_message(failed>0 and string.format("saved %d, %d failed",saved,failed)
        or string.format("saved %d to the library",saved))
    end
  elseif r.id=="cleanup" then
    local plan=project_.cleanup_plan()
    if #plan.patterns==0 and plan.counted==0 then
      project_.cleanup(plan) -- untouched instruments only, if any
      show_message("nothing to clean up")
      return
    end
    if self:confirmed("cleanup","","ENTER again: delete them") then
      project_.cleanup(plan)
      self.cleanup_cache=nil
      show_message(string.format("deleted %d pat, %d inst",#plan.patterns,plan.counted),3)
    end
  end
end

-- the clean up row's value: what it would delete (worked out at most twice a second)
function projectmenu:cleanup_value()
  local now=util.time()
  local c=self.cleanup_cache
  if c==nil or now-c.time>0.5 then
    local plan=project_.cleanup_plan()
    local v="none"
    if #plan.patterns>0 or plan.counted>0 then
      v=string.format("%d pat %d inst",#plan.patterns,plan.counted)
    end
    c={time=now,value=v}
    self.cleanup_cache=c
  end
  return c.value
end

-- the save all row's value: how many instruments it would write
local function save_all_count()
  local n=0
  for _,inst in pairs(instruments) do
    if instrument_.should_save(inst) then
      n=n+1
    end
  end
  return n
end

-- a project or zxcvbn PSET from the merge list: read it, check there are numbers for it, then
-- place it on the Project screen
function projectmenu:merge(item)
  local block,why
  if item.pset~=nil then
    block,why=merge_.from_zxcvbn(item.pset)
  else
    block,why=merge_.from_project(item.project)
  end
  if block==nil then
    show_message(why)
    return
  end
  local plan
  plan,why=merge_.plan(block)
  if plan==nil then
    show_message(why)
    return
  end
  local row=merge_.first_fit(block,TP_y)
  if row==nil then
    show_message(string.format("no room: %d rows and a gap",block.height))
    return
  end
  self.mode="menu"
  back_to_project()
  screens[2]:start_placing(block,plan,row)
end

function projectmenu:keyboard(k,v)
  if v==0 then
    return
  end
  if self.mode=="name" then
    local name=projectfile_.clean_name(self.text)
    if k=="ENTER" and v==1 then
      if name=="" then
        show_message("type a name")
      elseif name==projectfile_.current or not projectfile_.exists(name)
        or self:confirmed("replace",name,"ENTER again: replace "..name) then
        self:save(name)
      end
    elseif k=="ESC" and v==1 then
      self.mode="menu"
      self.after_save=nil
    elseif k=="BACKSPACE" then
      self.text=self.text:sub(1,-2)
      self.confirm=nil
    elseif v==1 then
      local c=typed_char(k)
      if c~=nil and #self.text<projectfile_.NAME_MAX then
        self.text=self.text..c
        self.confirm=nil
      end
    end
  elseif self.mode=="list" then
    if k=="PAGEUP" or k=="PAGEDOWN" then
      if v==1 then
        self.pick=util.clamp(self.pick+(k=="PAGEUP" and -PAGE_ROWS or PAGE_ROWS),1,#self.names)
        self.confirm=nil
      end
    elseif k=="UP" then
      self.pick=util.clamp(self.pick-1,1,#self.names)
      self.confirm=nil
    elseif k=="DOWN" then
      self.pick=util.clamp(self.pick+1,1,#self.names)
      self.confirm=nil
    elseif (k=="ENTER" or k=="RIGHT") and v==1 and self.list_kind=="merge" then
      local item=self.items[self.pick]
      if item~=nil then
        self:merge(item)
      end
    elseif (k=="ENTER" or k=="RIGHT") and v==1 and self.list_kind=="template" then
      local name=self.names[self.pick]
      if name~=nil then
        projectfile_.set_template(name)
        show_message("new project: a copy of "..name)
        self.mode="menu"
      end
    elseif (k=="ENTER" or k=="RIGHT") and v==1 then
      local name=self.names[self.pick]
      if name~=nil and self:confirmed("load",name,(project_unsaved() and "unsaved work! ENTER: load " or "ENTER again: load ")..name) then
        if self.list_kind=="bundles" then
          local ok,why=bundle_.open(name)
          if ok then
            show_message("opening "..name.."...",3)
            self.mode="menu"
          else
            show_message(why)
          end
        else
          local ok,why=projectfile_.load(name)
          if ok then
            projectfile_.recovery_clear() -- the work before it was left behind
            autosave_saved()
            -- or the name and a note (unreadable files, missing samples): one line has room for that
            show_message(why~=nil and (name..": "..why) or ("loaded "..name),why~=nil and 4 or nil)
            back_to_project()
          else
            show_message(why)
          end
        end
      end
    elseif (k=="ESC" or k=="BACKSPACE") and v==1 then
      self.mode="menu"
    end
  else
    local r=ROWS[self.row]
    if k=="UP" then
      self:select_row(-1)
    elseif k=="DOWN" then
      self:select_row(1)
    elseif k=="PAGEUP" or k=="PAGEDOWN" then
      if v==1 then
        for i=1,PAGE_ROWS do self:select_row(k=="PAGEUP" and -1 or 1) end
      end
    elseif r.param~=nil and (k=="LEFT" or k=="RIGHT") then
      self:change(r,k=="RIGHT" and 1 or -1)
    elseif r.param~=nil and (k=="SHIFT+LEFT" or k=="SHIFT+RIGHT") then
      self:change(r,(k=="SHIFT+RIGHT" and 1 or -1)*(r.big or 1))
    elseif r.id=="template" and k=="BACKSPACE" and v==1 then
      projectfile_.set_template(nil)
      show_message("no template: new is empty")
    elseif r.id~=nil and (k=="ENTER" or k=="RIGHT") and v==1 then
      self:do_row()
    end
  end
end

function projectmenu:enc(k,d)
  if k==2 and d~=0 then
    self:keyboard(d>0 and "DOWN" or "UP",1)
  elseif k==3 and d~=0 and self.mode=="menu" then
    self:change(ROWS[self.row],d>0 and 1 or -1)
  end
end

function projectmenu:key(k,z)
  if z~=1 then
    return
  end
  if k==3 then
    self:keyboard("ENTER",1)
  elseif k==2 then
    if self.mode~="menu" then
      self.mode="menu"
    end
  end
end

function projectmenu:help_rows()
  return help_.project_menu_rows(),"HELP project settings"
end

local function draw_row(i,y,label,value,selected,dim)
  if selected then
    screen.level(look.row_bg)
    screen.rect(0,y-6,128,8)
    screen.fill()
  end
  screen.level(dim and (selected and look.off_selected or look.off) or (selected and look.selected or look.text))
  screen.move(4,y)
  screen.text(label)
  if value~=nil then
    screen.move(127,y)
    screen.text_right(look.value(4,label,value))
  end
end

function projectmenu:redraw()
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  local title="PROJECT"
  if self.mode=="name" then
    title=self.after_save=="bundle" and "BUNDLE: NAME" or "SAVE AS"
  elseif self.mode=="list" then
    title=self.list_kind=="bundles" and "LOAD BUNDLE" or self.list_kind=="merge" and "MERGE"
      or self.list_kind=="template" and "TEMPLATE" or "LOAD"
  end
  screen.text(title)
  screen.move(127,6)
  screen.text_right(bundle_.status() or projectfile_.current or "not saved")

  if self.mode=="name" then
    screen.level(look.text)
    screen.move(4,20)
    screen.text("name")
    screen.level(look.selected)
    screen.move(4,32)
    local blink=math.floor(util.time()*2)%2==0
    screen.text(self.text..(blink and "_" or ""))
    screen.level(look.text)
    screen.move(64,50)
    screen.text_center("letters, 0-9, - and _")
    screen.move(64,60)
    screen.text_center("ENTER: save  ESC: back")
  elseif self.mode=="list" then
    local top=util.clamp(self.pick-math.floor(VISIBLE/2),1,math.max(1,#self.names-VISIBLE+1))
    for i=top,math.min(#self.names,top+VISIBLE-1) do
      local name=self.names[i]
      local label=self.list_kind=="bundles" and name:gsub("%.zip$","") or name
      local value=self.list_kind=="projects" and name==projectfile_.current and "current" or nil
      if self.list_kind=="template" and name==projectfile_.template() then
        value="template"
      end
      if self.list_kind=="merge" then
        value=self.items[i].value
      end
      draw_row(i,8*(i-top+1)+8,label,value,i==self.pick,false)
    end
  else
    for i=self.top,math.min(#ROWS,self.top+VISIBLE-1) do
      local r=ROWS[i]
      local y=8*(i-self.top+1)+8
      if r.heading~=nil then
        screen.level(look.label)
        screen.move(1,y)
        screen.text(r.heading)
        local x=screen.text_extents(r.heading)+4
        screen.rect(x,y-3,127-x,1)
        screen.fill()
      else
        local value=nil
        if r.id=="quick" then
          value=projectfile_.current or "asks a name"
          if projectfile_.current~=nil and project_unsaved() then
            value=value.."*" -- there is work it does not have
          end
        elseif r.id=="make_bundle" and bundle_.busy() then
          value=bundle_.status()
        elseif r.id=="save_insts" and self.row==i then
          value=""..save_all_count()
        elseif r.id=="cleanup" and self.row==i then
          value=self:cleanup_value()
        elseif r.id=="template" then
          value=projectfile_.template() or "none"
        elseif r.param=="lap_timer" and lap_.on() then
          value="total "..lap_.text(lap_.total) -- (only stop all, CTRL+SHIFT+ENTER, sets it to zero)
        elseif r.param~=nil then
          value=params:string(r.param)..(r.unit or "")
        end
        draw_row(i,y,r.label,value,i==self.row,bundle_.busy() and (r.id=="make_bundle" or r.id=="load_bundle" or r.id=="load" or r.id=="merge" or r.id=="new"))
      end
    end
  end
end

return projectmenu
