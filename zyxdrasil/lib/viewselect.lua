local ViewSelect={}

function ViewSelect:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  -- local osc_event=osc.event
  -- osc.event=function(path,args,from)
  --   osc_event(path,args,from)
  --   o.show_pos=args[2]
  --   o.show=1
  -- end
  o:init()
  return o
end

function ViewSelect:init()

  self.string_split=function(input_string,split_character)
    local s=split_character~=nil and split_character or "%s"
    local t={}
    if split_character=="" then
      for str in string.gmatch(input_string,".") do
        table.insert(t,str)
      end
    else
      for str in string.gmatch(input_string,"([^"..s.."]+)") do
        table.insert(t,str)
      end
    end
    return t
  end

  self.normalize_path=function(s)
    local path_split=self.string_split(s,"/")
    local t={}
    for _,v in ipairs(path_split) do
      if v==".." then
        if next(t)~=nil then
          table.remove(t,#t)
        end
      elseif v=="." then
      else
        table.insert(t,v)
      end
    end
    return (string.sub(s,1,1)=="/" and "/" or "")..table.concat(t,"/")
  end

  self.cache={}
  self.attempting_render={}
  self.attempting_render2={}
  self.is_playing=false
  self.k3_held=0
  self.k3_hold_time=20
  self.k3_hold_min=5
  self.debounce_regen=0
  self.path_to_pngs=_path.data.."zyxdrasil/pngs/"
  self.marks={} -- the files marked for a chain (M), in the order marked
  self:regen(_path.audio)
end

function ViewSelect.chain_folder()
  return _path.audio.."zyxdrasil/chains/"
end

-- which mark a file has (1: the chain's first), nil without one
function ViewSelect:mark_of(path)
  for i,p in ipairs(self.marks) do
    if p==path then
      return i
    end
  end
  return nil
end

-- M: mark the selected file for a chain, or take its mark away
function ViewSelect:toggle_mark()
  local e=self:entry()
  if e==nil or string.sub(e[1],-1)=="/" then
    return
  end
  local i=self:mark_of(e[1])
  if i~=nil then
    table.remove(self.marks,i)
  else
    table.insert(self.marks,e[1])
  end
  show_message(#self.marks==0 and "no files marked" or (#self.marks.." marked"))
end

-- CTRL+A: mark every file in the folder shown that has no mark yet, in the list's order
function ViewSelect:mark_all()
  for _,e in ipairs(self.ls or {}) do
    if string.sub(e[1],-1)~="/" and self:mark_of(e[1])==nil then
      table.insert(self.marks,e[1])
    end
  end
  show_message(#self.marks.." marked")
end

-- the marked files one after the other as one file in the audio folder's zyxdrasil/chains, at 48 kHz
-- (the norns' own rate), in stereo when one of them is. done(path, starts): the file and where each
-- part starts in it, in seconds; not called when it could not be made (a message says why).
function ViewSelect:make_chain(done)
  local q=sample_.quote
  local paths={}
  for i,p in ipairs(self.marks) do
    paths[i]=p
  end
  local starts,seconds,channels={},0,1
  for i,p in ipairs(paths) do
    local ch,samples,rate=audio.file_info(p)
    if samples==nil or rate==nil or samples<10 or rate<=0 then
      show_message((p:match("([^/]+)$") or p)..": can't read")
      return
    end
    starts[i]=seconds
    seconds=seconds+samples/rate
    if ch>1 then
      channels=2
    end
  end
  if seconds>60*30 then
    show_message("longer than 30 minutes")
    return
  end
  local inputs={}
  for i,p in ipairs(paths) do
    -- each part through a sox of its own, which brings it to the chain's rate and channels
    inputs[i]=q(string.format("|sox %s -r 48000 -c %d -p",q(p),channels))
  end
  local first=(paths[1]:match("([^/]+)$") or "chain"):gsub("%.[^%.]*$","")
  local out=ViewSelect.chain_folder()..string.format("%s+%d-%s.wav",first,#paths-1,os.date("%H%M%S"))
  os.execute("mkdir -p "..q(ViewSelect.chain_folder()))
  show_message("writing a chain of "..#paths,4)
  sample_.sox(table.concat(inputs," ").." -b 24",out,"",function(ok)
    if not ok then
      show_message("could not write the chain")
      return
    end
    self.marks={}
    self.cache[self.normalize_path(ViewSelect.chain_folder())]=nil -- its list is one file longer now
    done(out,starts)
  end)
end

-- the picker never leaves the dust folder: its top
function ViewSelect:root()
  return self.normalize_path(_path.dust or "/home/we/dust/")
end

-- path (normalized) is the dust folder or inside it (whole folder names: not ".../dustbin")
function ViewSelect:inside_root(path)
  local root=self:root()
  return path==root or path:sub(1,#root+1)==root.."/"
end

function ViewSelect:regen(path)
  path=self.normalize_path(path)
  if not self:inside_root(path) then
    path=self:root()
  end
  if self.current_folder~=nil then
    self.cache[self.current_folder]={}
    self.cache[self.current_folder].current_folder=self.current_folder
    self.cache[self.current_folder].ls=json.decode(json.encode(self.ls))
    self.cache[self.current_folder].view=json.decode(json.encode(self.view))
    self.cache[self.current_folder].current=json.decode(json.encode(self.current))
    if DEBUG then tab.print(self.cache[self.current_folder]) end
  end
  if self.cache[path]~=nil then
    dprint("[viewselect] getting list from cache")
    if DEBUG then tab.print(self.cache[path]) end
    self.current_folder=self.cache[path].current_folder
    self.ls=self.cache[path].ls
    self.view=self.cache[path].view
    self.current=self.cache[path].current
  else
    self.current_folder=path
    self.ls=self:list_all(self.current_folder)
    self.view={1,6}
    self.current=1
  end
  self:project_entry()
  self.debounce_regen=2
end

-- a project that came from a bundle keeps its samples in its own folder: "project samples/"
-- at the top of the audio folder opens it
function ViewSelect:project_entry()
  for i=#self.ls,1,-1 do
    if self.ls[i][3]=="project" then
      table.remove(self.ls,i)
    end
  end
  local name=projectfile_~=nil and projectfile_.current or nil
  if name==nil or self.normalize_path(self.current_folder)~=self.normalize_path(_path.audio) then
    return
  end
  local dir=projectfile_.samples_dir(name)
  if #(util.scandir(dir) or {})==0 then
    return
  end
  table.insert(self.ls,1,{dir,"project samples/","project"})
end

-- up one folder; from the top of the project's samples, back to the audio folder. Not above dust.
function ViewSelect:go_up()
  if self.normalize_path(self.current_folder)==self:root() then
    show_message("top folder")
    do return end
  end
  local name=projectfile_~=nil and projectfile_.current or nil
  if name~=nil and self.normalize_path(self.current_folder)==self.normalize_path(projectfile_.samples_dir(name)) then
    self:regen(_path.audio)
  else
    self:regen(self.current_folder.."/../")
  end
end

function ViewSelect:split_path(path)
  local pathname,filename,ext=string.match(path,"(.-)([^\\/]-%.?([^%.\\/]*))$")
  return pathname,filename,ext
end

function ViewSelect:split(inputstr,sep)
  if sep==nil then
    sep="%s"
  end
  local t={}
  for str in string.gmatch(inputstr,"([^"..sep.."]+)") do
    table.insert(t,str)
  end
  return t
end

function ViewSelect:list_folders(path)
  local folder_string=util.os_capture("find ".."\""..path.."\"".." -maxdepth 1 -not -empty -type d | tail -n +2 | sort",true)
  local cur_path=self:split(path,"/")
  local folders={}
  for s in folder_string:gmatch('[^\r\n]+') do
    -- trim string
    local s2=(s:gsub("^%s*(.-)%s*$","%1"))
    if s2~="" then
      _,foldername,_=self:split_path(s2)
      s2=s2.."/"
      table.insert(folders,{s2,foldername.."/"})
    end
  end
  return folders
end

function ViewSelect:list_files(path)
  local folder_string=util.os_capture("find ".."\""..path.."\"".." -maxdepth 1 -type f -name '*.wav' -o -name '*.flac' -o -name '*.aif' | sort",true)
  local files={}
  for s in folder_string:gmatch('[^\r\n]+') do
    -- trim string
    local s2=(s:gsub("^%s*(.-)%s*$","%1"))
    if s2~="" then
      _,filename,_=self:split_path(s2)
      table.insert(files,{s,filename})
    end
  end
  return files
end

function ViewSelect:list_all(path)
      --print("[viewselect] generating list for "..path)
  local files=self:list_folders(path)
  for _,v in ipairs(self:list_files(path)) do
    table.insert(files,v)
  end
  return files
end

-- the selected entry {path, name[, kind]}, or nil when the folder lists nothing (no audio files
-- and no folders with anything in them)
function ViewSelect:entry()
  return self.ls~=nil and self.ls[self.current] or nil
end

local function is_folder(e)
  return e~=nil and string.sub(e[1],-1)=="/"
end

function ViewSelect:keyboard(code,value)
  dprint(code,value)
  if code=="DOWN" and value>0 then
    self:enc(2,1)
  elseif code=="UP" and value>0 then
    self:enc(2,-1)
  elseif (code=="PAGEUP" or code=="PAGEDOWN") and value==1 then
    -- PAGE_ROWS at a time, stopping at the first and last entry (UP/DOWN wrap around)
    local n=code=="PAGEUP" and math.min(PAGE_ROWS,self.current-1) or math.min(PAGE_ROWS,#self.ls-self.current)
    for i=1,n do
      self:enc(2,code=="PAGEUP" and -1 or 1)
    end
  elseif code=="LEFT" and value==1 then
    self:go_up()
  elseif code=="RIGHT" and value==1 then
    local e=self:entry()
    if is_folder(e) then
      self:regen(e[1])
    elseif e~=nil then
      self:audition(not self.is_playing)
    end
  elseif code=="ENTER" then
    if self.doing_load~=nil then
      if value==0 then
        self.doing_load=nil
      end
      do return end
    end
    if self.k3_held==0 and value>0 then
      self:key(3,1)
    elseif self.k3_held>0 and value==0 then
      self:key(3,0)
    end
  elseif code=="BACKSPACE" and value==1 then
    self:key(2,1)
  elseif code=="M" and value==1 then
    self:toggle_mark()
  elseif code=="CTRL+A" and value==1 then
    self:mark_all()
  elseif code=="ESC" and value==1 then
    if #self.marks>0 then
      self.marks={}
      show_message("no files marked")
    end
  end
end

function ViewSelect:enc(k,d)
  if k==2 then
    if d==0 or #self.ls==0 then
      do return end
    end
    local current=self.current+(d>0 and 1 or-1)
    if current>#self.ls then
      current=1
    elseif current<1 then
      current=#self.ls
    end
    self.current=current
    if self.current>self.view[2] then
      self.view[2]=self.current
      self.view[1]=self.view[2]-5
    elseif self.current<self.view[1] then
      self.view[1]=self.current
      self.view[2]=self.view[1]+5
    end
    self.debounce_regen=2
  end
end

function ViewSelect:key(k,z)
  if k==3 then
    if z==1 then
      self.k3_held=1
    else
      if self.k3_held<self.k3_hold_min then
        local e=self:entry()
        if self.is_playing then
          self:audition(false) -- a press while it plays stops it, whatever is selected
        elseif is_folder(e) then
          dprint(e[1])
          self:regen(e[1])
        elseif e~=nil then
          self:audition(true)
        end
      end
      self.k3_held=0
    end
  elseif k==2 and z==1 then
    self:go_up()
  end
end

function ViewSelect:audition(on)
  dprint("audition",on)
  if on then
    dprint(self.path,0,self.duration)
    if self.path~=nil then
      engine.audition_on(self.path)
    end
  else
    engine.audition_off()
  end
  self.is_playing=on
end

function ViewSelect:get_render()
  if self.path_to_render==nil then
    do return end
  end
  local path=self.path_to_render
  self.path=path
  -- back on a file whose waveform data is still being made, or never got made (audiowaveform
  -- couldn't read it, e.g. an .aif without sox): find its data file again
  if self.path_to_dat==nil and self.attempting_render[path]==true then
    self.pathname,self.filename,self.ext=self:split_path(path)
    self.path_to_dat=_path.data.."zyxdrasil/dats/"..self.filename..".dat"
  end
  if (self.path_to_dat==nil or not util.file_exists(self.path_to_dat)) and
    self.attempting_render[self.path]==nil then
    dprint("attemping render")
    self.attempting_render[self.path]=true
    self.attempting_render2[self.path]=nil
    self.pathname,self.filename,self.ext=string.match(self.path,"(.-)([^\\/]-%.?([^%.\\/]*))$")
    self.path_to_dat=_path.data.."zyxdrasil/dats/"..self.filename..".dat"
    if not util.file_exists(self.path_to_dat) then
	    local delete_temp=false
	    local filename=self.path
	    if self.ext=="aif" then 
		    dprint(util.os_capture(string.format("sox '%s' '%s'",filename,filename..".wav")))
		    filename=filename..".wav"
		    delete_temp=true
	    end
      local cmd=string.format("%s -q -i '%s' -o '%s' -z %d -b 8 &",audiowaveform,filename,self.path_to_dat,2)
      dprint(cmd)
      os.execute(cmd)
      if delete_temp then 
	      debounce_fn["rm_"..filename]={45,function() os.execute("rm "..filename) end}
      end
    end
  elseif self.attempting_render[self.path]==true and self.path_to_dat~=nil and util.file_exists(self.path_to_dat) and self.attempting_render2[self.path]==nil then
    self.attempting_render[self.path]=nil
    self.attempting_render2[self.path]=true

    self.width=120
    self.height=16
    local path_to_rendered=string.format("%s%s_%d_%d.png",self.path_to_pngs,self.filename,self.width,self.height)

    self.ch,self.samples,self.sample_rate=audio.file_info(self.path)
    if self.samples<10 or self.samples==nil then
      print("ERROR PROCESSING FILE: "..path)
      do return end
    end
    self.duration=self.samples/self.sample_rate
    if not util.file_exists(path_to_rendered) then
      local view={0,self.duration}
      local cmd=string.format("%s -q -i '%s' -o '%s' -s %2.4f -e %2.4f -w %2.0f -h %2.0f --background-color 000000 --waveform-color aaaaaa --no-axis-labels --compression 0 &",audiowaveform,self.path_to_dat,path_to_rendered,view[1],view[2],self.width,self.height)
      dprint(cmd)
      os.execute(cmd)
    end
    self.path_to_render_ready=path_to_rendered
  elseif self.path_to_render_ready~=nil and util.file_exists(self.path_to_render_ready) then
    self.path_to_rendered=self.path_to_render_ready
  end
  return self.path_to_rendered
end

-- the preview's position (seconds), from the engine while it plays ("audition" OSC, about 15 a
-- second): the playhead. When they stop coming (the sample ended), the preview is over.
function ViewSelect:set_pos(x)
  if not self.is_playing then
    return -- one still on its way after a stop
  end
  self.show_pos=x
  self.show=7
end

function ViewSelect:redraw()
  if self.ls==nil then
    do return end
  end
  if self.k3_held>0 then
    self.k3_held=self.k3_held+1
    if self.k3_held==self.k3_hold_min then
      show_message(#self.marks>=2 and ("chain of "..#self.marks) or "loading",2)
    elseif self.k3_held>self.k3_hold_min then
      show_progress((self.k3_held-self.k3_hold_min)/(self.k3_hold_time-self.k3_hold_min)*100)
    end
    local e=self:entry()
    if self.k3_held==self.k3_hold_time and #self.marks>=2 then
      -- two or more files marked: they become one file, a chain, and that is loaded
      self.k3_held=0
      self.doing_load=true
      self:make_chain(function(path,starts)
        if self.on_load~=nil then
          self.on_load(path,starts)
        end
      end)
    elseif self.k3_held==self.k3_hold_time then
      if e~=nil and not is_folder(e) then
        dprint(e[1])
        self.k3_held=0
        self.doing_load=true
        -- whoever opened the picker decides where the file goes (the Instrument screen loads it
        -- into the shown instrument): the file selected now, even if the cursor moves meanwhile
        local path=e[1]
        clock.run(function()
          show_message("loading...",2)
          show_progress(100)
          clock.sleep(1)
          if self.on_load~=nil then
            self.on_load(path)
          end
        end)
      end
    end
  end
  if self.debounce_regen>0 then
    self.debounce_regen=self.debounce_regen-1
    if self.debounce_regen==0 then
      if self.is_playing then
        -- the cursor moved or the folder changed: the preview stops (it played on before, unstoppable)
        self:audition(false)
      end
      dprint(json.encode(self.ls))
      local e=self:entry()
      if e==nil then
        -- nothing here: no waveform of the last file, nothing to audition
        self.path_to_render=nil
        self.path=nil
        self.path_to_dat=nil
      elseif not is_folder(e) then
        self.path_to_render=e[1]
        self.path_to_dat=nil
      end
    end
  end
  for i=self.view[1],self.view[2] do
    local j=i-self.view[1]+1
    screen.level(self.current==i and look.selected or look.text)
    screen.move(1+7,j*7+7)
    if self.ls[i]~=nil and self.ls[i][2]~=nil then
      local name=self.ls[i][2]
      local mark=self:mark_of(self.ls[i][1])
      if self.current==i then
        -- the selected name, when it's too long for its row: it waits a second, slides to its end,
        -- waits, and starts over (redraw runs 15 times a second)
        if self.scroll_name~=name then
          self.scroll_name=name
          self.scroll_t=0
        end
        local room=120-(mark~=nil and screen.text_extents(tostring(mark))+5 or 0)
        local over=screen.text_extents(name)-room
        if over>0 then
          local slide=math.ceil(over/2) -- 2 pixels a frame
          local t=self.scroll_t%(slide+30)
          self.scroll_t=self.scroll_t+1
          screen.move(8-util.clamp((t-15)*2,0,over),j*7+7)
          screen.text(name)
          screen.level(0) -- the margin stays clear
          screen.rect(0,j*7+1,8,8)
          screen.fill()
        else
          screen.text(name)
        end
      else
        screen.text(name)
      end
      -- a file marked for a chain: its place in the chain, on the right
      if mark~=nil then
        local w=screen.text_extents(tostring(mark))
        screen.level(0)
        screen.rect(125-w,j*7+1,w+3,7)
        screen.fill()
        screen.level(15)
        screen.move(127,j*7+7)
        screen.text_right(tostring(mark))
      end
    end
  end
  if #self.ls==0 then
    screen.level(look.text)
    screen.move(8,21)
    screen.text("no audio files here")
  end
  local render_f=self:get_render()
  if render_f~=nil then
    screen.display_png(render_f,7,50)
  end
  if self.show~=nil and self.show>0 then
    self.show=self.show-1
    if self.show==0 then
      self.is_playing=false
    end
    if self.show_pos~=nil and self.duration~=nil then
      local pos=util.linlin(0,self.duration,7,128,self.show_pos)
      screen.aa(1)
      screen.level(self.show*2+1)
      screen.move(pos,64-self.height+1)
      screen.line(pos,64)
      screen.stroke()
      screen.aa(0)
    end
  end

  screen.level(look.bar)
  screen.move(8,6)
  screen.text("load sample")
  screen.blend_mode(1) -- XOR: the title's letters come out black on the bar
  screen.level(look.bar)
  screen.rect(7,0,128,7)
  screen.fill()
  screen.blend_mode(0)

  local dust=_path.dust or "/home/we/dust/"
  if self.current_folder:sub(1,#dust)==dust then
    return self.current_folder:sub(#dust+1)
  end
  return self.current_folder
end

return ViewSelect
