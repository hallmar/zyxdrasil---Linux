-- bundles: a project in one zip, with its samples and their .cursors files, to take to another
-- norns. Made and opened from the project menu (CTRL+S on the Project screen).
-- They live in data/zyxdrasil/bundles/<project>.zip; copy them between norns by hand (SMB, maiden).
--
-- In the zip:
--   bundle.json                       what it is: app, format, project name, an id
--   <project>/project.json, patterns/, instruments/   the saved project
--   <project>/samples/...             every file the project points to, in the folders it came
--                                     from (audio/drums/kick.wav -> samples/drums/kick.wav;
--                                     outside dust: samples/external/...), each sample with its
--                                     .cursors files next to it. The project points to these.
-- Opening one unpacks it into data/zyxdrasil/projects/<project>/ and points the instruments at the
-- samples there. Nothing outside that folder is written. A project of that name that came from
-- this same bundle and wasn't saved since is just opened; any other takes the name <project>-2.
--
-- Which files go in is found, not listed: any text in the saved project that is the full path of
-- a file. So a new kind of file field is bundled without changing this.
-- Zipping and unzipping run in the background (tick() waits for them), so the screen and the
-- sequencer carry on.
local Bundle={}

Bundle.FORMAT=1
Bundle.TIMEOUT=900 -- seconds
Bundle.job=nil -- the zip or unzip that runs: {kind="make"|"open", ...}
-- shell commands; tests swap it
Bundle.sh=function(cmd) return os.execute(cmd) end

local q=projectfile_.q

function Bundle.folder()
  return _path.data.."zyxdrasil/bundles/"
end

function Bundle.busy()
  return Bundle.job~=nil
end

-- what runs, for the menu header
function Bundle.status()
  if Bundle.job==nil then
    return nil
  end
  return Bundle.job.kind=="make" and "bundling..." or "opening..."
end

-- the bundles here, by name ("song.zip"), sorted
function Bundle.list()
  local list={}
  for _,entry in ipairs(util.scandir(Bundle.folder()) or {}) do
    if entry:match("%.zip$") and entry:sub(1,1)~="." then
      table.insert(list,entry)
    end
  end
  table.sort(list,function(a,b) return a:lower()<b:lower() end)
  return list
end

local function dust()
  return _path.dust or "/home/we/dust/"
end

-- a file (not a folder) that can be read
local function is_file(path)
  local f=io.open(path,"rb")
  if f==nil then
    return false
  end
  local ok,err=f:read(0)
  f:close()
  return ok~=nil or err==nil -- a folder opens, but reading it fails
end

local function file_size(path)
  local f=io.open(path,"rb")
  if f==nil then
    return 0
  end
  local size=f:seek("end") or 0
  f:close()
  return size
end

local function read_text(path)
  local f=io.open(path,"rb")
  if f==nil then
    return nil
  end
  local s=f:read("*a")
  f:close()
  return s
end

local function dirname(path)
  return path:match("^(.*/)") or ""
end

local function basename(path)
  return path:match("([^/]*)$")
end

-- where a file goes in the bundle, relative to the project folder
local function bundled_path(abs,proj)
  if abs:sub(1,#proj+8)==proj.."samples/" then
    return abs:sub(#proj+1) -- already the project's own sample: same place again
  end
  local d=dust()
  if abs:sub(1,#d)==d then
    local rel=abs:sub(#d+1)
    if rel:sub(1,6)=="audio/" then
      rel=rel:sub(7)
    end
    return "samples/"..rel
  end
  return "samples/external/"..abs:gsub("^/+","")
end

-- a sample's .cursors files: next to it in a project folder, otherwise in data/zyxdrasil/cursors/.
-- Returns {path, the part after the sample's name ("_16.cursors")}
local function cursor_files(abs)
  local dir=projectfile_.in_projects(abs) and dirname(abs) or _path.data.."zyxdrasil/cursors/"
  local prefix=basename(abs).."_"
  local found={}
  for _,entry in ipairs(util.scandir(dir) or {}) do
    if entry:sub(1,#prefix)==prefix and entry:sub(#prefix+1):match("^%d+%.cursors$") then
      table.insert(found,{dir..entry,"_"..entry:sub(#prefix+1)})
    end
  end
  return found
end

-- replace every string in t (and the tables in it) that fn maps to something else
local function walk(t,fn)
  for k,v in pairs(t) do
    if type(v)=="table" then
      walk(v,fn)
    elseif type(v)=="string" then
      local w=fn(v)
      if w~=nil then
        t[k]=w
      end
    end
  end
end

local function copy_file(from,to)
  local s=read_text(from)
  if s==nil then
    return false
  end
  local f=io.open(to,"wb")
  if f==nil then
    return false
  end
  f:write(s)
  f:close()
  return true
end

local function done_file(kind)
  return Bundle.folder().."."..kind..".done"
end

local function start_script(kind,lines)
  local script=Bundle.folder().."."..kind..".sh"
  local f=io.open(script,"w")
  if f==nil then
    return false
  end
  f:write(table.concat(lines,"\n").."\n")
  f:close()
  os.remove(done_file(kind))
  Bundle.sh("sh "..q(script).." >/dev/null 2>&1 &")
  return true
end

-- make <project>.zip from the saved project (save it first). Returns true, or false and why.
function Bundle.make(name)
  if Bundle.job~=nil then
    return false,"busy"
  end
  local proj=projectfile_.dir(name)
  if not util.file_exists(proj.."project.json") then
    return false,"save it first"
  end
  util.make_dir(Bundle.folder())
  local root=Bundle.folder()..".making/"
  local stage=root..name.."/"
  Bundle.sh("rm -rf "..q(root))
  util.make_dir(stage.."patterns")
  util.make_dir(stage.."instruments")
  util.make_dir(stage.."samples")

  -- the files the project points to: each gets a place in samples/
  local place={} -- full path -> place in the bundle
  local taken={} -- place -> full path
  local links={} -- {full path, place}
  local missing=0
  local function add(abs)
    if place[abs]~=nil then
      return place[abs]
    end
    local rel=bundled_path(abs,proj)
    local n=1
    while taken[rel]~=nil do
      n=n+1
      rel=bundled_path(abs,proj):gsub("(%.?[^%./]*)$","-"..n.."%1",1)
    end
    place[abs]=rel
    taken[rel]=abs
    table.insert(links,{abs,rel})
    for _,c in ipairs(cursor_files(abs)) do
      table.insert(links,{c[1],rel..c[2]})
    end
    return rel
  end
  local function map(s)
    if s:sub(1,1)~="/" or s:find("\n") then
      return nil
    end
    if is_file(s) then
      return add(s)
    end
    if s:match("%.%w+$") then
      missing=missing+1 -- looks like a file that isn't there any more
    end
  end

  local id=string.format("%s-%d-%06d",name,os.time(),math.random(0,999999))
  local doc=projectfile_.read_json(proj.."project.json")
  if doc==nil then
    return false,"could not read "..name
  end
  walk(doc,map)
  doc.bundle_id=id
  projectfile_.write_json(stage.."project.json",doc)
  for _,entry in ipairs(util.scandir(proj.."instruments/") or {}) do
    if entry:match("^%x%x%.json$") then
      local d=projectfile_.read_json(proj.."instruments/"..entry)
      if d~=nil then
        walk(d,map)
        projectfile_.write_json(stage.."instruments/"..entry,d)
      end
    end
  end
  for _,entry in ipairs(util.scandir(proj.."patterns/") or {}) do
    if entry:match("^%x%x%.json$") then
      copy_file(proj.."patterns/"..entry,stage.."patterns/"..entry)
    end
  end
  projectfile_.write_json(root.."bundle.json",{
    app="zyxdrasil",kind="bundle",format=Bundle.FORMAT,project=name,id=id,
    made=os.date("%Y-%m-%d %H:%M:%S"),files=#links,
  })

  -- the samples are linked in (zip stores what a link points to), then everything is zipped
  local zip=Bundle.folder()..name..".zip"
  local lines={"cd "..q(root).." || { echo 1 > "..q(done_file("make")).."; exit; }"}
  for _,l in ipairs(links) do
    table.insert(lines,"mkdir -p "..q(dirname(stage..l[2])).." && ln -sf "..q(l[1]).." "..q(stage..l[2]))
  end
  table.insert(lines,"rm -f "..q(zip..".part"))
  -- -0: audio hardly shrinks, and squeezing it would keep the norns busy for long
  table.insert(lines,"zip -q -r -0 "..q(zip..".part").." bundle.json "..q(name).." && mv -f "..q(zip..".part").." "..q(zip))
  table.insert(lines,"echo $? > "..q(done_file("make")))
  if not start_script("make",lines) then
    return false,"could not start"
  end
  Bundle.job={kind="make",name=name,zip=zip,files=#links,missing=missing,started=util.time()}
  return true
end

-- open a bundle ("song.zip" in the bundles folder): unzip it in the background, then install()
function Bundle.open(file)
  if Bundle.job~=nil then
    return false,"busy"
  end
  local zip=Bundle.folder()..file
  if not util.file_exists(zip) then
    return false,"no bundle "..file
  end
  local root=Bundle.folder()..".opening/"
  local lines={
    "rm -rf "..q(root),
    "mkdir -p "..q(root),
    "cd "..q(root).." || { echo 1 > "..q(done_file("open")).."; exit; }",
    "unzip -q -o "..q(zip),
    "s=$?",
    "find . -type l -delete", -- links could point anywhere: a bundle only brings files
    "echo $s > "..q(done_file("open")),
  }
  if not start_script("open",lines) then
    return false,"could not start"
  end
  Bundle.job={kind="open",file=file,started=util.time()}
  return true
end

-- the project names a bundle may use: song, song-2, song-3 ...
local function candidate(name,n)
  if n==1 then
    return name
  end
  local suffix="-"..n
  return name:sub(1,projectfile_.NAME_MAX-#suffix)..suffix
end

-- the unzipped bundle becomes a project and is loaded. Returns true and a message, or false and why.
function Bundle.install()
  local root=Bundle.folder()..".opening/"
  local function fail(why)
    Bundle.sh("rm -rf "..q(root))
    return false,why
  end
  local man=projectfile_.read_json(root.."bundle.json")
  if man==nil or man.app~="zyxdrasil" or man.kind~="bundle" then
    return fail("not a zyxdrasil bundle")
  end
  if type(man.format)~="number" or man.format>Bundle.FORMAT then
    return fail("made by a newer zyxdrasil")
  end
  local name=projectfile_.clean_name(man.project)
  if name=="" or name~=man.project then
    return fail("not a zyxdrasil bundle")
  end
  -- only bundle.json and the project's folder: anything else is refused
  for _,entry in ipairs(util.scandir(root) or {}) do
    if entry~="bundle.json" and entry~=name.."/" then
      return fail("not a zyxdrasil bundle")
    end
  end
  local src=root..name.."/"
  local doc=projectfile_.read_json(src.."project.json")
  if doc==nil then
    return fail("not a zyxdrasil bundle")
  end
  -- the same bundle, not saved since: open it. Otherwise the first free name.
  local target,fresh
  for n=1,99 do
    local c=candidate(name,n)
    local d=projectfile_.dir(c)
    if not util.file_exists(d) then
      target,fresh=c,true
      break
    end
    local there=projectfile_.read_json(d.."project.json")
    if there~=nil and there.bundle_id~=nil and there.bundle_id==man.id then
      target,fresh=c,false
      break
    end
  end
  if target==nil then
    return fail("no free name for "..name)
  end
  if fresh then
    -- the project points to its own samples folder
    local dir=projectfile_.dir(target)
    local function map(s)
      if s:sub(1,8)=="samples/" and is_file(src..s) then
        return dir..s
      end
    end
    walk(doc,map)
    projectfile_.write_json(src.."project.json",doc)
    for _,entry in ipairs(util.scandir(src.."instruments/") or {}) do
      if entry:match("^%x%x%.json$") then
        local d=projectfile_.read_json(src.."instruments/"..entry)
        if d~=nil then
          walk(d,map)
          projectfile_.write_json(src.."instruments/"..entry,d)
        end
      end
    end
    util.make_dir(src.."samples")
    util.make_dir(projectfile_.folder())
    local ok,err=os.rename(src:gsub("/$",""),(dir:gsub("/$","")))
    if not ok then
      print("bundle: "..tostring(err))
      return fail("could not unpack")
    end
  end
  Bundle.sh("rm -rf "..q(root))
  local ok,why=projectfile_.load(target)
  if not ok then
    return false,why
  end
  projectfile_.recovery_clear() -- the work before it was left behind
  if autosave_saved~=nil then
    autosave_saved()
  end
  local msg=fresh and ("loaded "..target.." from bundle") or ("opened "..target..", already here")
  return true,why~=nil and (target..": "..why) or msg
end

local function megabytes(bytes)
  return string.format("%.1f MB",bytes/1048576)
end

-- 15 times a second (the startup clock): has the zip or unzip finished?
function Bundle.tick()
  local job=Bundle.job
  if job==nil then
    return
  end
  local status=read_text(done_file(job.kind))
  if status==nil then
    if util.time()-job.started>Bundle.TIMEOUT then
      Bundle.job=nil
      show_message(job.kind=="make" and "bundle timed out" or "opening timed out")
    end
    return
  end
  status=tonumber(status:match("%d+"))
  Bundle.job=nil
  os.remove(done_file(job.kind))
  os.remove(Bundle.folder().."."..job.kind..".sh")
  if job.kind=="make" then
    Bundle.sh("rm -rf "..q(Bundle.folder()..".making/"))
    if status~=0 then
      show_message("could not make the bundle")
      return
    end
    local msg=string.format("made %s.zip: %d files, %s",job.name,job.files,megabytes(file_size(job.zip)))
    if job.missing>0 then
      msg=msg..string.format(", %d missing",job.missing)
    end
    show_message(msg,4)
  else
    if status==nil or status>1 then -- 1: unzip warned (it drops ../ from names) but went on
      Bundle.sh("rm -rf "..q(Bundle.folder()..".opening/"))
      show_message("could not unzip "..job.file)
      return
    end
    local ok,msg=Bundle.install()
    show_message(msg,4)
  end
end

return Bundle
