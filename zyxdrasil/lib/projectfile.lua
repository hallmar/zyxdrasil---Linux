-- projects: saved and loaded from the project menu (CTRL+S on the Project screen).
-- A project is a folder, data/zyxdrasil/projects/<name>/:
--   project.json        params (by id, option params also by their text), slots, tracks, settings
--   patterns/NN.json    one file per pattern (NN: its number in hex, as on screen)
--   instruments/NN.json one file per saved instrument
--   samples/            empty, except in a project that came from a bundle (lib/bundle.lua): then
--                       its samples, each with its .cursors files next to it
-- Samples elsewhere stay where they are: instruments keep the sample's full path.
-- A save writes everything into <name>/.saving/ first, project.json last, then swaps the new
-- files in. A save cut short is finished on the next save or load (finish_swap).
--
-- Made to keep working as the script grows:
--   a new param       is saved by itself. Not wanted in projects: params:set_save(id,false), or NOT_SAVED.
--                     An older project without it gets the param's default; ids no longer in the
--                     script are skipped.
--   a new instrument field or type: nothing to do (missing fields get their schema defaults).
--   new kinds of data: add them to the save and load below (and data_dump / data_apply for PSETs).
--   a change in what saved data means: raise FORMAT and add a step to upgrade().
local Projectfile={}

Projectfile.FORMAT=2 -- 1: everything in project.json; 2: patterns/ and instruments/ folders
Projectfile.NAME_MAX=20
-- params that belong to this norns or to the moment, not to a project
Projectfile.NOT_SAVED={
  play=true,track=true,mixer_param=true,load_default=true,
}
Projectfile.current=nil -- the name of the project that was last saved or loaded
-- shell commands (rm -rf of the project's own folders); tests swap it
Projectfile.sh=function(cmd) return os.execute(cmd) end

-- a path in single quotes for the shell
function Projectfile.q(s)
  return "'"..(tostring(s):gsub("'","'\\''")).."'"
end
local q=Projectfile.q

local function hex(n)
  return string.format("%02X",n)
end

function Projectfile.folder()
  return _path.data.."zyxdrasil/projects/"
end

function Projectfile.dir(name)
  return Projectfile.folder()..name.."/"
end

function Projectfile.path(name)
  return Projectfile.dir(name).."project.json"
end

-- where a project keeps samples that came with it from a bundle
function Projectfile.samples_dir(name)
  return Projectfile.dir(name).."samples/"
end

-- is this file inside a project folder (a sample that came from a bundle)?
function Projectfile.in_projects(path)
  local f=Projectfile.folder()
  return type(path)=="string" and path:sub(1,#f)==f
end

-- the file that remembers the last project, for "load default on startup"
local function last_file()
  return _path.data.."zyxdrasil/meta/last_project"
end

-- letters, digits, - and _ only (folder names that need no quoting), at most NAME_MAX
function Projectfile.clean_name(s)
  s=tostring(s or ""):gsub("[^%w%-_]","")
  return s:sub(1,Projectfile.NAME_MAX)
end

function Projectfile.exists(name)
  return name~=nil and name~="" and (util.file_exists(Projectfile.path(name))
    or util.file_exists(Projectfile.dir(name)..".saving/project.json"))
end

-- the saved projects, sorted by name
function Projectfile.list()
  local names={}
  for _,entry in ipairs(util.scandir(Projectfile.folder()) or {}) do
    local name=entry:gsub("/$","")
    if name==Projectfile.clean_name(name) and Projectfile.exists(name) then
      table.insert(names,name)
    end
  end
  table.sort(names,function(a,b) return a:lower()<b:lower() end)
  return names
end

-- params -------------------------------------------------------------------

local function saveable(p)
  if p.id==nil or p.save==false or Projectfile.NOT_SAVED[p.id] then
    return false
  end
  if p.t~=nil and (p.t==params.tSEPARATOR or p.t==params.tTRIGGER or p.t==params.tGROUP) then
    return false
  end
  -- buttons, not settings
  if p.behavior=="trigger" or p.behavior=="momentary" then
    return false
  end
  return true
end

function Projectfile.params_dump()
  local values,names={},{}
  for _,p in ipairs(params.params) do
    if saveable(p) then
      local v=params:get(p.id)
      if type(v)=="number" then
        -- json has no infinity or nan
        if v~=v then
          v=nil
        elseif v==math.huge then
          v="inf"
        elseif v==-math.huge then
          v="-inf"
        end
      end
      if v~=nil then
        values[p.id]=v
        if type(p.options)=="table" and type(v)=="number" and p.options[v]~=nil then
          names[p.id]=tostring(p.options[v])
        end
      end
    end
  end
  return values,names
end

function Projectfile.params_apply(values,names)
  values=type(values)=="table" and values or {}
  names=type(names)=="table" and names or {}
  for _,p in ipairs(params.params) do
    if saveable(p) then
      local v=values[p.id]
      if type(names[p.id])=="string" and type(p.options)=="table" then
        for i,o in ipairs(p.options) do
          if tostring(o)==names[p.id] then
            v=i
            break
          end
        end
      end
      if v=="inf" then
        v=math.huge
      elseif v=="-inf" then
        v=-math.huge
      end
      -- one bad value must not stop the rest from loading
      if v~=nil then
        local ok,err=pcall(function() params:set(p.id,v) end)
        if not ok then
          print("project: could not set "..p.id..": "..tostring(err))
        end
      elseif p.set_default~=nil then
        pcall(function() p:set_default() end)
      end
    end
  end
end

-- patterns, slots, instruments, tracks ---------------------------------------

function Projectfile.data_dump()
  local data={tracks={},track_patterns=track_patterns,patterns={},instruments={},
    row_names=project_.row_names_dump(),settings={show_follow_summary=show_follow_summary}}
  for i,track in ipairs(tracks) do
    data.tracks[i]=track:dumps()
  end
  -- patterns and instruments are sparse (keyed by number), so save them as lists
  for n,ptn in pairs(patterns) do
    table.insert(data.patterns,{
      id=n,
      vterm=ptn.states[STATE_VTERM]:dumps(),
      instrument=ptn.instrument or 0,
      follow=ptn.follow,
      midi_pc=ptn.midi_pc,
      tempo=ptn.tempo or 0,
    })
  end
  -- only instruments that were edited, named or assigned
  for _,inst in pairs(instruments) do
    if instrument_.should_save(inst) then
      table.insert(data.instruments,instrument_.dumps(inst))
    end
  end
  return data
end

-- one saved pattern (as pattern_dump writes it) into patterns[p.id]. Its instrument and its slots
-- must be in place first: the text is parsed as it loads (drum and oilcan read hex).
function Projectfile.pattern_load(p)
  local follow=pattern_.default_follow()
  for k,v in pairs(p.follow or {}) do
    follow[k]=v
  end
  local tempo=tonumber(p.tempo) or 0
  if tempo~=0 then
    tempo=util.clamp(math.floor(tempo+0.5),PATTERN_TEMPO_MIN,PATTERN_TEMPO_MAX)
  end
  -- MIDI program change: saved from here on; older saves have none (off)
  local midi_pc=pattern_.default_midi_pc()
  for k,v in pairs(type(p.midi_pc)=="table" and p.midi_pc or {}) do
    if midi_pc[k]~=nil and tonumber(v)~=nil then
      midi_pc[k]=tonumber(v)
    end
  end
  local ptn=pattern_:new{id=p.id,instrument=p.instrument or 0,follow=follow,midi_pc=midi_pc,tempo=tempo}
  patterns[p.id]=ptn
  ptn.states[STATE_VTERM]:loads(p.vterm)
  return ptn
end

function Projectfile.data_apply(data)
  -- a MIDI instrument's external input stops with the old project; the new one's starts at the end
  -- (track:ext_prepare: the highlighted slots), or at the next pattern start
  for _,t in ipairs(tracks or {}) do
    t:ext_stop()
  end
  -- instruments first: patterns need their types to parse (drum and oilcan read hex)
  instruments={}
  for _,d in ipairs(data.instruments or {}) do
    instrument_.loads(d)
  end
  if data.track_patterns~=nil then
    for i=1,track_count do
      for j=1,256 do
        track_patterns[i][j]=(data.track_patterns[i] and data.track_patterns[i][j]) or 0
      end
    end
  end
  project_.row_names_load(data.row_names) -- every load: an older project has none
  if data.patterns~=nil then
    patterns={}
    for _,p in ipairs(data.patterns) do
      Projectfile.pattern_load(p)
    end
  end
  for i,s in ipairs(data.tracks or {}) do
    if tracks[i]~=nil then
      tracks[i]:loads(s)
    end
  end
  -- load the instruments' samples now, not at their first note
  for _,inst in pairs(instruments) do
    instrument_.sample(inst)
  end
  if data.settings~=nil and data.settings.show_follow_summary~=nil then
    show_follow_summary=data.settings.show_follow_summary
  end
  for _,t in ipairs(tracks or {}) do
    t:ext_prepare()
  end
end

-- save and load --------------------------------------------------------------

local function remember(name)
  Projectfile.current=name
  util.make_dir(_path.data.."zyxdrasil/meta")
  local f=io.open(last_file(),"w")
  if f~=nil then
    f:write(name)
    f:close()
  end
end

-- the project that was last saved or loaded on this norns (nil if none, or it's gone)
function Projectfile.last()
  local f=io.open(last_file(),"rb")
  if f==nil then
    return nil
  end
  local name=Projectfile.clean_name(f:read("*a"))
  f:close()
  if Projectfile.exists(name) then
    return name
  end
end

-- older projects are brought up to FORMAT here, one step per format change
function Projectfile.upgrade(doc)
  if type(doc.format)~="number" then
    return nil,"not a project"
  end
  if doc.format>Projectfile.FORMAT then
    return nil,"made by a newer zyxdrasil"
  end
  return doc
end

function Projectfile.read_json(path)
  local f=io.open(path,"rb")
  if f==nil then
    return nil
  end
  local content=f:read("*a")
  f:close()
  local ok,data=pcall(json.decode,content or "")
  if ok and type(data)=="table" then
    return data
  end
end

function Projectfile.write_json(path,data)
  local ok,s=pcall(json.encode,data)
  if not ok then
    print("project: could not encode "..path..": "..tostring(s))
    return false
  end
  local f=io.open(path,"w")
  if f==nil then
    return false
  end
  f:write(s)
  f:close()
  return true
end

-- a save whose files are all written (.saving/project.json is the last one) is swapped in;
-- one cut short before that is thrown away by the next save
local function finish_swap(name)
  local dir=Projectfile.dir(name)
  local new=dir..".saving/"
  if not util.file_exists(new.."project.json") then
    return
  end
  for _,sub in ipairs({"patterns","instruments"}) do
    if util.file_exists(new..sub) then
      Projectfile.sh("rm -rf "..q(dir..sub))
      os.rename(new..sub,dir..sub)
    end
  end
  os.rename(new.."project.json",dir.."project.json")
  Projectfile.sh("rm -rf "..q(new))
end

function Projectfile.pattern_dump(n,ptn)
  return {
    id=n,
    vterm=ptn.states[STATE_VTERM]:dumps(),
    instrument=ptn.instrument or 0,
    follow=ptn.follow,
    midi_pc=ptn.midi_pc,
    tempo=ptn.tempo or 0,
  }
end

-- returns true, or false and why
function Projectfile.save(name)
  name=Projectfile.clean_name(name)
  if name=="" then
    return false,"no name"
  end
  local dir=Projectfile.dir(name)
  local new=dir..".saving/"
  finish_swap(name)
  Projectfile.sh("rm -rf "..q(new))
  util.make_dir(new.."patterns")
  util.make_dir(new.."instruments")
  util.make_dir(dir.."samples")
  local function fail(why)
    Projectfile.sh("rm -rf "..q(new))
    return false,why
  end
  for n,ptn in pairs(patterns) do
    if not Projectfile.write_json(new.."patterns/"..hex(n)..".json",Projectfile.pattern_dump(n,ptn)) then
      return fail("could not save P"..hex(n))
    end
  end
  -- only instruments that were edited, named or assigned
  for _,inst in pairs(instruments) do
    if instrument_.should_save(inst) then
      if not Projectfile.write_json(new.."instruments/"..hex(inst.id)..".json",instrument_.dumps(inst)) then
        return fail("could not save I"..hex(inst.id))
      end
    end
  end
  local values,names=Projectfile.params_dump()
  local data={tracks={},track_patterns=track_patterns,row_names=project_.row_names_dump(),
    settings={show_follow_summary=show_follow_summary}}
  for i,track in ipairs(tracks) do
    data.tracks[i]=track:dumps()
  end
  local doc={
    format=Projectfile.FORMAT,
    app="zyxdrasil",
    name=name,
    saved=os.date("%Y-%m-%d %H:%M:%S"),
    params=values,
    param_options=names,
    data=data,
  }
  -- last: from here on the new files count as complete
  if not Projectfile.write_json(new.."project.json",doc) then
    return fail("could not save")
  end
  finish_swap(name)
  remember(name)
  return true
end

-- the NN.json files of a folder, decoded. Unreadable ones are skipped and named in bad.
function Projectfile.read_folder(dir,letter,bad)
  local list={}
  for _,entry in ipairs(util.scandir(dir) or {}) do
    local h=entry:match("^(%x%x)%.json$")
    if h~=nil then
      local d=Projectfile.read_json(dir..entry)
      if d~=nil then
        d.id=tonumber(d.id) or tonumber(h,16)
        table.insert(list,d)
      else
        table.insert(bad,letter..h:upper())
      end
    end
  end
  return list
end

-- a saved project's document, with its patterns and instruments read in (doc.data.patterns and
-- doc.data.instruments, lists of what pattern_dump and Instrument.dumps write). Returns the
-- document and the files it skipped (a list), or nil and why. Loads nothing (lib/merge.lua uses it too).
function Projectfile.read(name)
  name=Projectfile.clean_name(name)
  if not Projectfile.exists(name) then
    return nil,"no project "..name
  end
  finish_swap(name)
  local doc=Projectfile.read_json(Projectfile.path(name))
  if doc==nil or type(doc.data)~="table" then
    return nil,"could not read "..name
  end
  local why
  doc,why=Projectfile.upgrade(doc)
  if doc==nil then
    return nil,why
  end
  local bad={}
  if doc.format>=2 then
    doc.data.patterns=Projectfile.read_folder(Projectfile.dir(name).."patterns/","P",bad)
    doc.data.instruments=Projectfile.read_folder(Projectfile.dir(name).."instruments/","I",bad)
  end
  return doc,bad
end

-- returns true (and a note about files it skipped or samples it misses), or false and why.
-- Nothing changes when project.json can't be read.
function Projectfile.load(name)
  name=Projectfile.clean_name(name)
  local doc,bad=Projectfile.read(name)
  if doc==nil then
    return false,bad
  end
  local data=doc.data
  if params:get("play")==1 then
    stop()
  end
  Projectfile.params_apply(doc.params,doc.param_options)
  Projectfile.data_apply(data)
  remember(name)
  -- samples that aren't where the project says (a project from another norns, moved files): looked
  -- for by name (instrument.find_missing)
  local missing=instrument_.samples_text(instrument_.find_missing())
  if #bad>0 then
    return true,"unreadable: "..table.concat(bad," ")..(missing~=nil and ", "..missing or "")
  end
  return true,missing
end

-- Project settings > new project: no patterns, instruments, slots or row names, and no name yet
-- (the first save asks one). Settings (params) and track settings stay as they are.
function Projectfile.new_project()
  if params:get("play")==1 then
    stop()
  end
  queue_marks={}
  Projectfile.data_apply({track_patterns={},patterns={},instruments={},row_names={}})
  Projectfile.current=nil
end

return Projectfile
