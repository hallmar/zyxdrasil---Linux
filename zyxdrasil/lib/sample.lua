local Sample={}

-- keys (the same on the record page's trim): CTRL+LEFT/RIGHT which cursor, LEFT/RIGHT move it
-- one pixel of the current zoom, SHIFT+LEFT/RIGHT ten; UP/DOWN zoom. A clip's markers move on a
-- 1/16 grid at its bpm instead (SHIFT: a beat).

-- drum samples: cursors are slice starts, kept in time order, 1 to CURSOR_MAX of them.
-- Note 01 plays the first slice from the left. Melodic samples have 4 fixed points instead.
local CURSOR_MAX=16
-- melodic samples have 4 markers: where the note starts, the two ends of the back-and-forth loop,
-- and the end. Named in the header, lettered at the foot of each line.
local MARKER_NAMES={"start","ping","pong","end"}
local MARKER_LETTERS={"s","p","P","e"}
-- clip samples have 2: the loop's start and end
local CLIP_NAMES={"start","end"}
local CLIP_LETTERS={"s","e"}
local CLIP_MIN=0.01 -- the shortest loop, in seconds
local CLIP_GRID_EPS=0.00002 -- seconds (about a sample): a loop this close to whole 1/16s is on the grid

function Sample:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function Sample:init()
  if not util.file_exists(_path.data.."zyxdrasil/dats/") then
    os.execute("mkdir -p ".._path.data.."zyxdrasil/dats/")
    os.execute("mkdir -p ".._path.data.."zyxdrasil/cursors/")
    os.execute("mkdir -p ".._path.data.."zyxdrasil/pngs/")
  end
  self.path_to_pngs=_path.data.."zyxdrasil/pngs/"

  -- initialize debouncer
  self.debounce_fn={}
  self.blink=0

  self.tosave={"ci","cursors","view","kick","norm_db","stereo_file"}
end

-- undo (CTRL+Z, CTRL+Y or CTRL+SHIFT+Z on the Sample screen): the cursors, the kick under each and
-- the normalize gain, as they were before a key, an encoder, a row of CTRL+B's list or a detection
-- changed them. A held key, or a run of one key within a second, is one step. Picking another
-- cursor, the zoom, and mono (which makes another file) are no steps. Not kept with the project.
local UNDO_MAX=32
local UNDO_RUN=1.0

function Sample:undo_state()
  local c,k={},{}
  for i,x in ipairs(self.cursors or {}) do
    c[i]=x
  end
  for i,x in ipairs(self.kick or {}) do
    k[i]=x
  end
  return {cursors=c,kick=k,norm_db=self.norm_db}
end

local function state_text(st)
  return table.concat(st.cursors,",").."|"..table.concat(st.kick,",").."|"..tostring(st.norm_db)
end

-- before: the state before something that may have changed it; key: what did it, for the run
function Sample:undo_note(before,key)
  if self.cursors==nil or state_text(before)==state_text(self:undo_state()) then
    return
  end
  self.undo_past=self.undo_past or {}
  local t=util.time()
  if not (key~=nil and self.undo_key==key and t-(self.undo_time or 0)<UNDO_RUN) then
    table.insert(self.undo_past,before)
    if #self.undo_past>UNDO_MAX then
      table.remove(self.undo_past,1)
    end
  end
  self.undo_future={}
  self.undo_key,self.undo_time=key,t
end

-- d -1: undo, 1: redo
function Sample:undo_step(d)
  local from=(d<0 and self.undo_past or self.undo_future) or {}
  if #from==0 or self.cursors==nil then
    show_message(d<0 and "nothing to undo" or "nothing to redo")
    return false
  end
  local st=table.remove(from)
  local to=d<0 and "undo_future" or "undo_past"
  self[to]=self[to] or {}
  table.insert(self[to],self:undo_state())
  self:edited() -- a detection still on its way must not replace it
  self.cursors,self.kick,self.norm_db=st.cursors,st.kick,st.norm_db
  self.ci=util.clamp(self.ci or 1,1,math.max(#self.cursors,1))
  self:update_durations()
  if self.is_clip then
    self:clip_moved()
  end
  self.undo_key=nil
  show_message(string.format("%s: %d to undo, %d to redo",d<0 and "undo" or "redo",#(self.undo_past or {}),#(self.undo_future or {})))
  return true
end

-- a path or any other text as one word for the shell
function Sample.quote(s)
  return "'"..tostring(s):gsub("'","'\\''").."'"
end

-- run sox in the background, so the song keeps its time: "sox <inputs> <out> <effects>". It writes to
-- a file beside out and moves it there when it is whole. done(true) when out is there, done(false)
-- when sox failed or two minutes went by.
function Sample.sox(inputs,out,effects,done)
  local q=Sample.quote
  local part=out:gsub("%.wav$","")..".part.wav"
  local fail=out..".fail"
  os.remove(fail)
  os.execute(string.format("(sox %s %s %s && mv %s %s || touch %s) >/dev/null 2>&1 &",inputs,q(part),effects or "",q(part),q(out),q(fail)))
  clock.run(function()
    for _=1,1200 do
      clock.sleep(0.1)
      if util.file_exists(fail) then
        os.remove(fail)
        os.remove(part)
        done(false)
        return
      end
      if util.file_exists(out) then
        done(true)
        return
      end
    end
    done(false)
  end)
end

function Sample.mono_folder()
  return _path.audio.."zyxdrasil/mono/"
end

-- where this file's mono copy is: its name and a number made of its whole path, so two files of one
-- name in different folders do not share a copy
function Sample:mono_path()
  local sum=0
  for i=1,#self.path do
    sum=(sum*31+self.path:byte(i))%0x1000000
  end
  local name=self.filename:gsub("%.[^%.]*$","")
  return Sample.mono_folder()..name.."-"..string.format("%06x",sum)..".wav"
end

-- "mono" in the list of CTRL+B: a stereo sample becomes mono (a mono voice takes about half the CPU of a stereo one). The
-- copy is the left and right sides' average, in the audio folder's zyxdrasil/mono; the file itself is
-- not changed. The cursors and the rest stay. Done on the copy: back to the stereo file.
function Sample:toggle_mono()
  if not self.loaded or self.inst==nil or self.converting then
    return
  end
  local inst=self.inst
  local swap=function(path,stereo,text)
    local renorm=self.norm_db~=nil
    self.stereo_file=stereo
    local state=self:dumps()
    instrument_.load_sample(inst,path,state)
    if renorm then
      -- the average has another peak than the two sides: measured again
      self.norm_db=nil
      engine.sample_peak(self.id or 0,path)
    end
    show_message(text)
  end
  if (self.ch or 1)<2 then
    if self.stereo_file==nil then
      show_message("already mono")
    elseif not util.file_exists(self.stereo_file) then
      show_message("stereo file not found")
    else
      swap(self.stereo_file,nil,"stereo")
    end
    return
  end
  local from,out=self.path,self:mono_path()
  if util.file_exists(out) then
    swap(out,from,"mono")
    return
  end
  os.execute("mkdir -p "..Sample.quote(Sample.mono_folder()))
  self.converting=true
  show_message("making mono")
  Sample.sox(Sample.quote(from),out,"remix -",function(ok)
    self.converting=false
    if not ok then
      show_message("could not make mono")
    elseif self.path==from then -- still the sample it was asked for
      swap(out,from,"mono")
    end
  end)
end

-- kind: "drum", "melodic" or "clip" (Schema.sample_kind). ask: a sample loaded by hand (file picker,
-- recording, type change). A drum sample then asks whether to find the cursors automatically or to
-- place them by hand (see Sample:choose); a clip guesses its bpm.
-- restoring: saved cursors come right after (Sample:loads), so a drum needs no onset detection
function Sample:load_sample(path,kind,slices,ask,restoring)
  dprint("sample: load_sample "..path,slices)
  self.is_clip=kind=="clip"
  local is_melodic=kind=="melodic"
  self.path=path
  self.norm_db=nil -- a new file starts at its own level (a saved one comes back with Sample:loads)
  self.stereo_file=nil -- a mono copy's stereo file (Sample:toggle_mono), also back with Sample:loads
  self.menu=nil -- the list of CTRL+B closes
  self.undo_past,self.undo_future,self.undo_key={},{},nil -- the steps were of the file before
  -- load sample
  dprint("sample: init "..self.path)
  self.pathname,self.filename,self.ext=string.match(self.path,"(.-)([^\\/]-%.?([^%.\\/]*))$")
  self.ch,self.samples,self.sample_rate=audio.file_info(self.path)
  if self.samples<10 or self.samples==nil then
    print("ERROR PROCESSING FILE: "..path)
    do return end
  end
  self.duration=self.samples/self.sample_rate
  self.ci=1
  self.view={0,self.duration}
  self.height=56
  self.width=120
  self.debounce_zoom=0

  self.is_melodic=is_melodic
  -- drum: how many slices onset detection looks for (the instrument's "slices")
  self.slice_num=self.is_melodic and 4 or (slices or CURSOR_MAX)
  self.kick_change=0
  self.choosing=nil
  if self.is_clip then
    -- the whole file loops until the markers move
    self.cursors={0,self.duration}
    self.kick={-48,-48}
  elseif self.is_melodic then
    self.cursors={0,0,0,0}
    self.kick={-48,-48,-48,-48}
  else
    -- one cursor at the start until cursors are found or placed
    self.cursors={0}
    self.kick={-48}
  end
  self.cursor_durations={}

  -- create dat file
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

  self.is_melodic=is_melodic
  if self.is_clip then
    -- no cursors to find
  elseif is_melodic then
    self.cursors[2]=self.duration*0.6
    self.cursors[3]=self.duration*0.8
    self.cursors[4]=self.duration-0.1
  elseif ask then
    -- ask: automatic (onset detection) or manual
    self.choosing="auto"
  elseif not restoring then
    self:get_onsets()
  end
  self:update_durations()
  engine.load_buffer(self.path)

  if self.is_clip then
    -- a clip's bpm is guessed only when loaded by hand: a saved instrument keeps its own
    if ask and self.inst~=nil then
      instrument_.set_value(self.inst,"bpm",Sample.clip_bpm(self.path,self.duration,clock.get_tempo()))
    end
  elseif not self.is_melodic and ask then
    -- a drum's bpm is found when the sample is loaded by hand; a saved instrument keeps its own
    local bpm=nil
    for word in string.gmatch(self.path,'([^_]+)') do
      if string.find(word,"bpm") then
        bpm=tonumber(word:match("%d+"))
      end
    end
    if bpm==nil then
      bpm=self:guess_bpm(self.path)
    end
    if bpm==nil then
      bpm=clock.get_tempo()
    end
    -- the sample belongs to an instrument: its bpm is an instrument field
    if self.inst~=nil then
      instrument_.set_value(self.inst,"bpm",bpm)
    end
  end
  self.loaded=true
end

-- the bpm guess for a clip: a tempo in the file name ("break_120bpm.wav"), else the tempo at which
-- the loop (here: the whole file) is the power of two beats nearest its length at the song tempo
-- (1, 2, 4, 8... beats), so it plays at about the speed it was recorded
function Sample.clip_bpm(path,duration,tempo)
  for word in string.gmatch(path or "","([^_/]+)") do
    if string.find(string.lower(word),"bpm") then
      local bpm=tonumber(word:match("%d+%.?%d*"))
      if bpm~=nil and bpm>=10 and bpm<=600 then
        return bpm
      end
    end
  end
  if duration==nil or duration<=0 then
    return tempo
  end
  local beats=duration*tempo/60
  local best=1
  for e=0,8 do
    local b=2^e
    if math.abs(math.log(beats/b))<math.abs(math.log(beats/best)) then
      best=b
    end
  end
  return util.clamp(best*60/duration,10,600)
end

-- clip: the loop's start and end, in seconds
function Sample:clip_loop()
  local s=self.cursors[1] or 0
  local e=self.cursors[2] or self.duration or 0
  return s,e
end

-- clip: its bpm (the instrument's), or the one given (a track's live value)
function Sample:clip_bpm_now(bpm)
  bpm=bpm or (self.inst~=nil and instrument_.value(self.inst,"bpm")) or clock.get_tempo()
  return bpm>0 and bpm or clock.get_tempo()
end

-- clip: the loop's length in beats at its bpm (or at bpm)
function Sample:clip_beats(bpm)
  local s,e=self:clip_loop()
  return (e-s)*self:clip_bpm_now(bpm)/60
end

-- clip: a 1/16 in seconds of the file at its bpm (or at bpm)
function Sample:clip_step(bpm)
  return 15/self:clip_bpm_now(bpm)
end

-- clip: is the loop whole 1/16s long at its bpm (or at bpm)? Then an empty pattern is exactly as
-- long and the loop runs free with it (track:clip_resync).
function Sample:clip_on_grid(bpm)
  local g=self:clip_step(bpm)
  local s,e=self:clip_loop()
  local n=(e-s)/g
  return n>=0.5 and math.abs(n-math.floor(n+0.5))*g<=CLIP_GRID_EPS
end

-- clip: move the selected marker d 1/16s (|d| 10, SHIFT: a beat) on the grid from the file's start,
-- at the clip's bpm. The end can also sit on the file's end when that isn't on the grid. The loop
-- stays at least a 1/16 long. An off-grid marker (an older save, a bpm change) snaps as it moves.
function Sample:clip_move(d)
  local steps=math.abs(d)>=10 and (d>0 and 4 or -4) or d
  local g=self:clip_step()
  local s,e=self:clip_loop()
  local dur=self.duration
  local last=math.floor(dur/g+1e-6) -- the last grid point in the file
  local tail=dur-last*g>CLIP_GRID_EPS -- the file's end is a point of its own
  local top=tail and last+1 or last
  local function at(k)
    return k>last and dur or k*g
  end
  if self.ci==1 then
    local kmax=math.floor((e-g)/g+1e-6)
    if kmax<0 then
      return
    end
    local k=util.clamp(math.floor(s/g+0.5)+steps,0,kmax)
    self.cursors[1]=at(k)
  else
    local kmin=math.ceil((s+g)/g-1e-6)
    if kmin>top then
      return
    end
    local k=(e>=dur-CLIP_GRID_EPS) and top or math.floor(e/g+0.5)
    k=util.clamp(k+steps,kmin,top)
    self.cursors[2]=at(k)
  end
end

-- clip: the markers moved. Tracks playing the clip and the listen loop jump to the new loop.
function Sample:clip_moved()
  local s,e=self:clip_loop()
  if self.auditioning then
    engine.clip_loop("audition",s,e)
  end
  for _,t in ipairs(tracks or {}) do
    if t.clip_on and t:sample()==self then
      engine.clip_loop(t.id,s,e)
    end
  end
end

-- how the sample was loaded: "drum", "melodic" or "clip"
function Sample:kind()
  return self.is_clip and "clip" or (self.is_melodic and "melodic" or "drum")
end

-- markers in a fixed set (melodic, clip), not drum slices
function Sample:fixed()
  return self.is_melodic or self.is_clip
end

function Sample:guess_bpm(fname)
  local ch,samples,samplerate=audio.file_info(fname)
  if samples==nil or samples<10 then
    print("ERROR PROCESSING FILE: "..self.path)
    do return end
  end
  local duration=samples/samplerate
  local closest={1,1000000}
  for bpm=90,179 do
    local beats=duration/(60/bpm)
    local beats_round=util.round(beats)
    -- only consider even numbers of beats
    if beats_round%4==0 then
      local dif=math.abs(beats-beats_round)/beats
      if dif<closest[2] then
        closest={bpm,dif,beats}
      end
    end
  end
  dprint("bpm guessing for",fname)
  if DEBUG then
    tab.print(closest)
  end
end

function Sample:dumps()
  local data={}
  for _,k in ipairs(self.tosave) do
    data[k]=self[k]
  end
  return json.encode(data)
end

function Sample:loads(s)
  -- print("sample: loads",s)
  local data=json.decode(s)
  if data==nil then
    do return end
  end
  for k,v in pairs(data) do
    if k~="cursor_deleted" and k~="cursor_durations" then
      self[k]=v
    end
  end
  if data.cursors~=nil then
    -- saved cursors win over an onset result still on its way
    self.onset_request=(self.onset_request or 0)+1
    if self.is_clip then
      -- a clip has a start and an end, in order
      local s=tonumber(data.cursors[1]) or 0
      local e=tonumber(data.cursors[2]) or self.duration
      s=util.clamp(s,0,math.max(self.duration-CLIP_MIN,0))
      e=util.clamp(e,s+CLIP_MIN,self.duration)
      self.cursors={s,e}
      self.kick={-48,-48}
      self.ci=util.clamp(tonumber(self.ci) or 1,1,2)
    elseif not self.is_melodic then
      -- older saves: drop disabled cursors, then put them in time order
      local keep={}
      for i,c in ipairs(data.cursors) do
        if not (type(data.cursor_deleted)=="table" and data.cursor_deleted[i]) then
          table.insert(keep,{c=c,kick=(data.kick or {})[i]})
        end
      end
      self:set_cursors(keep)
    end
  end
  self.choosing=nil
  self:update_durations()
end

-- the onset cache file for this sample and slice count
function Sample:cursor_cache_path()
  if not self:fixed() and self.inst~=nil then
    self.slice_num=util.clamp(math.floor(instrument_.value(self.inst,"slices") or CURSOR_MAX),2,CURSOR_MAX)
  end
  -- a sample that came with a project from a bundle keeps its .cursors files next to it
  if self.path~=nil and projectfile_~=nil and projectfile_.in_projects(self.path) then
    return self.path.."_"..self.slice_num..".cursors"
  end
  return _path.data.."zyxdrasil/cursors/"..self.filename.."_"..self.slice_num..".cursors"
end

-- find the cursors: from the cache file if this sample was analysed before, else with aubiogo
function Sample:get_onsets()
  if self:fixed() then
    return
  end
  show_message("determining onsets",4)
  show_progress(0)
  self.path_to_cursors=self:cursor_cache_path()
  -- a new request: a result still on its way from an earlier one won't move the cursors
  self.onset_request=(self.onset_request or 0)+1
  self.onset_cache_paths=self.onset_cache_paths or {}
  self.onset_cache_paths[self.onset_request]=self.path_to_cursors
  -- try to load the cached cursors
  if util.file_exists(self.path_to_cursors) then
    dprint("sample: loading existing cursors")
    local f=io.open(self.path_to_cursors,"rb")
    local content=f:read("*all")
    f:close()
    if content~=nil then
      local data=json.decode(content)
      if data~=nil and type(data.cursors)=="table" and #data.cursors>0 then
        self:set_cursors(data.cursors)
        show_message(string.format("[%d] loaded",self.id),2)
        do return end
      end
    end
  end

  -- gather the onsets
  dprint("executing")
  
  -- the id comes back with the result: the instrument number, plus 1000 times the request number
  local request_id=self.id+1000*self.onset_request
  os.execute(_path.code.."zyxdrasil/lib/aubiogo/aubiogo --id "..request_id.." --filename '"..self.path.."' --num "..self.slice_num.." &")
  dprint("executed")
end

-- the onset result from aubiogo (see osc_received in zyxdrasil.lua). It is always written to
-- the cursor cache of the file it was asked for, so the next load of that file uses it. It
-- moves the cursors only when it answers the latest request and no saved cursors were
-- restored since.
function Sample:got_onsets(data_s,request)
  local data=json.decode(data_s)
  if data==nil then
    print("error getting onset data!")
    do return end
  end
  if data.error~=nil then
    print("error getting onset data: "..data.error)
    do return end
  end
  if data.result==nil then
    print("no onset results")
    do return end
  end
  local cache_path=(self.onset_cache_paths or {})[request] or (request==nil and self.path_to_cursors) or nil
  if cache_path~=nil then
    dprint("writing cursor file",cache_path)
    local file=io.open(cache_path,"w+")
    if file~=nil then
      file:write(json.encode({cursors=data.result}))
      file:close()
    end
  end
  if request~=nil and request~=self.onset_request then
    print("sample: onsets of an older request, cursors kept")
    return
  end
  if #data.result==0 then
    print("no onsets found")
    return
  end
  local before=self:undo_state()
  self:set_cursors(data.result)
  self:undo_note(before)
  show_message(string.format("[%d] %d cursors",self.id,#self.cursors),2)
end

-- the values to play with: the track's live values (d.v) when a track plays it, otherwise the
-- normalize (the list of CTRL+B): a gain that brings the sample's peak to 0 dB. The engine measures the peak
-- (Sample:got_peak); the file isn't changed. Pressed again: back to the sample's own level.
function Sample:normalize()
  if not self.loaded then
    return
  end
  if self.norm_db~=nil then
    self.norm_db=nil
    show_message("normalize off")
    return
  end
  show_message("measuring peak")
  engine.sample_peak(self.id or 0,self.path)
end

function Sample:got_peak(peak)
  if peak<0.0001 then
    show_message("silent: not normalized")
    return
  end
  local before=self:undo_state()
  self.norm_db=util.clamp(-20*math.log(peak,10),-24,60)
  self:undo_note(before)
  show_message(string.format("normalized %+.1f dB",self.norm_db))
end

-- instrument's own values (audition on the sample screen)
function Sample:values()
  if self.inst~=nil then
    return instrument_.full_values(self.inst)
  end
  return {}
end

function Sample:play(d)
  local filename=self.path
  local v=d.v or self:values()
  local V=function(field)
    if v[field]~=nil then
      return v[field]
    end
    local f=schema.field(field)
    return f~=nil and schema.default(f) or 0
  end
  d.on=d.on or false
  d.id=d.id or "audition"
  d.db=(d.db or 0)+(self.norm_db or 0) -- normalize
  d.main_db=d.main_db or V("volume")
  d.pan=d.pan or V("pan")
  d.pitch=d.pitch or 0
  d.watch=d.watch or 0
  d.rate=d.rate or V("rate")
  d.ci=d.ci or self.ci
  d.retrig=d.retrig or 0
  d.gate=d.gate or 1.0
  d.compressing=d.compressing or V("compressing")
  d.compressible=d.compressible or V("compressible")
  d.filter=util.clamp(V("djfilter") or 0,-100,100)/100 -- the DJ filter, -1..1 (instrument_schema djfilter)
  d.decimate=d.decimate or V("decimate")
  d.attack=d.attack or V("attack")/1000
  d.release=d.release or V("release")/1000
  d.reverb=d.reverb or V("send_reverb")
  d.delay=d.delay or V("send_delay")
  d.flanger=d.flanger or V("send_flanger")
  d.drive=d.drive or V("drive")
  d.compression=d.compression or V("compression")
  d.stretch=d.stretch or V("stretch")
  d.monophonic_release=d.monophonic_release or V("monophonic_release")/1000
  d.vol=d.vol or 1 -- a track sends its live volume here (main_db is then 0)
  d.locked=d.locked or "-" -- engine args a shortcode set for this note only
  local play_through=V("play_through")
  if self.is_clip then
    -- listen on the sample screen: the loop plays round until stopped
    if d.on then
      local s,e=self:clip_loop()
      self.auditioning=true
      engine.clip_on("audition",tostring(TP_x or 1),filename,d.main_db+d.db,clock.get_tempo()/V("bpm"),s,e,0,
        d.attack,d.release,d.filter,d.decimate,d.pan,d.compressible,d.compressing,
        d.reverb,d.delay,d.flanger,1,0,"-",self.id or 0)
    else
      self.auditioning=false
      engine.clip_off("audition")
    end
  elseif self.is_melodic then
    if d.on then
      local sampleStart=self.cursors[1]
      local sampleIn=self.cursors[2]
      local sampleOut=self.cursors[3]
      local sampleEnd=self.cursors[4]
      engine.melodic_on(
        d.id,
        filename,
        d.main_db,
        d.db,
        d.pan,
        d.pitch,
        sampleStart,
        sampleIn,
        sampleOut,
        sampleEnd,
        d.duration or 1,
        d.filter,
        d.gate,
        d.retrig,
        d.compressible,
        d.compressing,
        d.reverb,
      d.watch,d.attack,d.release,d.monophonic_release,d.drive,d.flanger,d.delay,d.vol,d.locked,
      -- mode (wavetable, granular) and its rows: position, cycle length in frames, grain size in
      -- seconds, grains a second, spray, pitch spread in semitones
      V("mel_mode"),V("mel_position"),256<<(util.clamp(math.floor(V("mel_cycle")),1,4)-1),
      V("grain_size")/1000,V("grain_density"),V("grain_spray"),V("grain_pitch"))
    end
  else
    if d.on and self.cursors~=nil and #self.cursors>0 then
      d.ci=(d.ci-1)%#self.cursors+1
      -- a rate below 0 (u-100) plays the slice backwards: from its end, which is the next slice's
      -- start, or for the last slice its own end (before: the sample's first slice). Its length
      -- and its kick stay the slice's own (before: the next slice's)
      local pos=self.cursors[d.ci]
      if d.rate<0 then
        if d.ci<#self.cursors then
          pos=self.cursors[d.ci+1]
        else
          pos=math.max(pos+(self.cursor_durations[d.ci] or 0)-0.001,0)
        end
      end
      d.duration_slice=d.duration or self.cursor_durations[d.ci]
      d.duration_total=d.duration_slice
      if play_through==2 and d.duration_slice>self.cursor_durations[d.ci] then
        d.duration_slice=self.cursor_durations[d.ci]
      end
      if d.duration_total/d.retrig<d.duration_slice then
        d.duration_slice=d.duration_total
      end
      if d.duration_slice<0.01 then
        do return end
      end
      -- print("duration",d.duration,"gate",d.gate,"retrig",d.retrig,"rate",d.rate,"pitch",d.pitch)
      local send_pos=1
      engine.slice_on(
        d.id,
        filename,
        d.main_db,
        d.db,
        d.pan,
        d.rate,
        d.pitch,
        pos,
        d.duration_slice,
        d.duration_total,
        d.retrig,
        d.gate,
        d.filter,
        d.decimate,
        d.compressible,
        d.compressing,
        d.reverb,d.drive,d.compression,
      d.watch,d.attack,d.release,d.stretch,d.flanger,d.delay,d.vol,d.locked)
      if (self.kick[d.ci] or -48)>-48 then
        engine.kick(
          musicutil.note_num_to_freq(params:get("kick_basenote")),
          params:get("kick_ratio"),
          params:get("kick_sweeptime")/1000,
          params:get("kick_preamp"),
          params:get("kick_db")+self.kick[d.ci],
          params:get("kick_decay1")/1000,
          params:get("kick_decay1L")/1000,
          params:get("kick_decay2")/1000,
          params:get("kick_clicky")/1000,
          params:get("kick_compressing"),
          params:get("kick_compressible"),
          d.reverb,d.flanger,d.delay
        )
      end
    elseif not d.on then
      engine.slice_off(d.id)
    end
  end
end

function Sample:audition(on)
  if self.is_clip and on==nil then
    on=not self.auditioning -- a clip's listen key starts and stops the loop
  end
  local id="audition"
  self:play({
    on=on,
    id="audition",
    watch=self.id or 1,
  })
end

-- the watch arg for a voice playing this sample: its instrument number while it's on screen, so
-- the engine reports where it plays (Sample:set_position); 0 otherwise
function Sample:watch_id()
  return (shown_sample==self) and (self.id or 0) or 0
end

function Sample:dump()
  local data={}
  data.seq=json.encode(seq)
  return json.enode(data)
end

function Sample:load_dump(s)
  local data=json.decode(s)
  if data==nil then
    do return end
  end
  self.seq=json.decode(data.seq)
end

function Sample:debounce()
  for k,v in pairs(self.debounce_fn) do
    if v~=nil and v[1]~=nil and v[1]>0 then
      v[1]=v[1]-1
      if v[1]~=nil and v[1]==0 then
        if v[2]~=nil then
          local status,err=pcall(v[2])
          if err~=nil then
            print(status,err)
          end
        end
        self.debounce_fn[k]=nil
      else
        self.debounce_fn[k]=v
      end
    end
  end
end

function Sample:do_zoom(d)
  -- zoom
  if d>0 then
    self.debounce_fn["zoom"]={1,function() self:zoom(true) end}
  else
    self.debounce_fn["zoom"]={1,function() self:zoom(false) end}
  end
end

-- move the selected cursor. Drum cursors stay in time order, so moving one past its
-- neighbour renumbers them; the selection (and its kick level) moves with it.
function Sample:do_move(d)
  if self.duration==nil or self.cursors[self.ci]==nil then
    do return end
  end
  if d~=0 then
    self:edited()
  end
  if self.is_clip then
    -- on the 1/16 grid; the start stays before the end
    if d~=0 then
      self:clip_move(d)
      self:clip_moved()
    end
  else
    self.cursors[self.ci]=util.clamp(self.cursors[self.ci]+d*((self.view[2]-self.view[1])/128),0,self.duration)
  end
  if not self.is_clip and not self.is_melodic then
    local moved=self.cursors[self.ci]
    local pairs_={}
    for i,c in ipairs(self.cursors) do
      table.insert(pairs_,{c=c,kick=self.kick[i],sel=(i==self.ci)})
    end
    table.sort(pairs_,function(a,b) return a.c<b.c end)
    for i,p in ipairs(pairs_) do
      self.cursors[i]=p.c
      self.kick[i]=p.kick or -48
      if p.sel then
        self.ci=i
      end
    end
  end
  self:update_durations()
  if d~=0 then
    self:sel_cursor(self.ci)
  end
end

-- each cursor's slice length: up to the next cursor, or the end of the sample
function Sample:update_durations()
  self.cursor_durations={}
  if self.duration==nil then
    return
  end
  for i,c in ipairs(self.cursors) do
    local nxt=self.cursors[i+1]
    if self:fixed() or nxt==nil then
      nxt=self.duration
    end
    self.cursor_durations[i]=math.max(nxt-c,0)
  end
end

-- replace the drum cursors: a list of times, or of {c=time,kick=dB}. Sorted, duplicates
-- dropped, at most CURSOR_MAX, at least one.
function Sample:set_cursors(list)
  local items={}
  for _,x in ipairs(list) do
    local c=type(x)=="table" and x.c or x
    if type(c)=="number" then
      table.insert(items,{c=util.clamp(c,0,self.duration or c),kick=type(x)=="table" and x.kick or -48})
    end
  end
  table.sort(items,function(a,b) return a.c<b.c end)
  self.cursors={}
  self.kick={}
  for _,it in ipairs(items) do
    if #self.cursors<CURSOR_MAX and (#self.cursors==0 or it.c-self.cursors[#self.cursors]>0.001) then
      table.insert(self.cursors,it.c)
      table.insert(self.kick,it.kick or -48)
    end
  end
  if #self.cursors==0 then
    self.cursors={0}
    self.kick={-48}
  end
  self.ci=util.clamp(self.ci or 1,1,#self.cursors)
  self:update_durations()
end

-- a cursor was placed by hand: an onset result still on its way must not replace it
function Sample:edited()
  self.onset_request=(self.onset_request or 0)+1
end

-- ENTER: split the selected slice in two. The new cursor is selected, ready to move.
function Sample:add_cursor()
  if self:fixed() or self.duration==nil then
    return
  end
  if #self.cursors>=CURSOR_MAX then
    show_message(CURSOR_MAX.." cursors is the most")
    return
  end
  local a=self.cursors[self.ci]
  local b=self.cursors[self.ci+1] or self.duration
  if b-a<0.02 then
    show_message("slice too short to split")
    return
  end
  self:edited()
  table.insert(self.cursors,self.ci+1,(a+b)/2)
  table.insert(self.kick,self.ci+1,-48)
  self.ci=self.ci+1
  self:update_durations()
  self:sel_cursor(self.ci)
end

-- BACKSPACE: delete the selected cursor (one always stays)
function Sample:delete_cursor()
  if self:fixed() then
    return
  end
  if #self.cursors<=1 then
    show_message("the last cursor stays")
    return
  end
  self:edited()
  table.remove(self.cursors,self.ci)
  table.remove(self.kick,self.ci)
  self.ci=util.clamp(self.ci,1,#self.cursors)
  self:update_durations()
  self:sel_cursor(self.ci)
end

-- "grid of slices" in the list of CTRL+B: replace the cursors with n equal slices (the instrument's "slices", 2-16)
function Sample:grid()
  if self:fixed() or self.duration==nil then
    return
  end
  local n=util.clamp(math.floor(self.inst~=nil and instrument_.value(self.inst,"slices") or self.slice_num or CURSOR_MAX),2,CURSOR_MAX)
  self:edited()
  local list={}
  for i=1,n do
    list[i]=(i-1)*self.duration/n
  end
  self.ci=1
  self:set_cursors(list)
  self:sel_cursor(1)
  show_message(string.format("grid: %d slices",n))
end

-- the question after loading a drum sample: "auto" finds the cursors, "manual" keeps the one
-- at the start for you to add to
function Sample:choose(answer)
  self.choosing=nil
  if answer=="auto" then
    self:get_onsets()
  else
    show_message("manual: ENTER adds a cursor")
  end
end

function Sample:adjust_kick(i,d)
  if self:fixed() then
    do return end
  end
  self.kick[i]=self.kick[i]+d
  if self.kick[i]<-48 then
    self.kick[i]=-48
  elseif self.kick[i]>12 then
    self.kick[i]=12
  end
  self.kick_change=16
end

-- CTRL+B: the list of what can be done to the sample. value: what a row shows on the right;
-- op: what ENTER does (the list then closes)
function Sample:menu_rows()
  local rows={
    {label="normalize",op=function() self:normalize() end,
      value=function() return self.norm_db~=nil and string.format("%+.1f dB",self.norm_db) or "off" end},
    {label="mono",op=function() self:toggle_mono() end,
      value=function()
        if (self.ch or 1)>1 then
          return "off"
        end
        return self.stereo_file~=nil and "on" or "mono file"
      end},
  }
  if not self:fixed() then
    table.insert(rows,{label="detect onsets",op=function() self:get_onsets() end})
    table.insert(rows,{label="grid of slices",op=function() self:grid() end})
    table.insert(rows,{label="save cursors",op=function() self:save_cursors() end})
  end
  return rows
end

function Sample:menu_select(d)
  self.menu=util.clamp(self.menu+d,1,#self:menu_rows())
end

function Sample:menu_do()
  local r=self:menu_rows()[self.menu]
  self.menu=nil
  if r~=nil then
    r.op()
  end
end

-- the list, over the right of the screen
function Sample:draw_menu()
  local left=52
  local rows=self:menu_rows()
  screen.level(0)
  screen.rect(left,8,128-left,56)
  screen.fill()
  screen.level(look.label)
  screen.rect(left,8,1,56)
  screen.fill()
  for i,r in ipairs(rows) do
    local y=8*i+7
    local selected=i==self.menu
    if selected then
      screen.level(look.row_bg)
      screen.rect(left+2,y-6,126-left,8)
      screen.fill()
    end
    screen.level(selected and look.selected or look.text)
    screen.move(left+4,y)
    screen.text(r.label)
    if r.value~=nil then
      screen.level(selected and look.selected or look.label)
      screen.move(127,y)
      screen.text_right(look.value(left+4,r.label,r.value()))
    end
  end
end

function Sample:keyboard(k,v)
  if k=="CTRL+Z" or k=="CTRL+Y" or k=="CTRL+SHIFT+Z" then
    if v>0 and self.menu==nil and self.choosing==nil then
      self:undo_step(k=="CTRL+Z" and -1 or 1)
    end
    return
  end
  local before=self.cursors~=nil and self:undo_state() or nil
  self:keyboard_inner(k,v)
  if before~=nil then
    self:undo_note(before,k)
  end
end

function Sample:keyboard_inner(k,v)
  if self.menu~=nil then
    if v==0 then
      return
    end
    if (k=="ESC" or k=="CTRL+B") and v==1 then
      self.menu=nil
    elseif k=="UP" then
      self:menu_select(-1)
    elseif k=="DOWN" then
      self:menu_select(1)
    elseif k=="ENTER" and v==1 then
      self:menu_do()
    end
    return
  end
  if self.choosing~=nil then
    -- the auto / manual question after loading
    if v==1 then
      if k=="LEFT" or k=="RIGHT" or k=="UP" or k=="DOWN" or k=="SPACE" then
        self.choosing=self.choosing=="auto" and "manual" or "auto"
      elseif k=="ENTER" then
        self:choose(self.choosing)
      elseif k=="A" then
        self:choose("auto")
      elseif k=="M" then
        self:choose("manual")
      end
    end
    return
  end
  if k=="EQUAL" and v==1 then
    self:do_zoom(1)
  elseif k=="MINUS" and v==1 then
    self:do_zoom(-1)
  elseif k=="UP" and v>0 then
    self:do_zoom(1)
  elseif k=="DOWN" and v>0 then
    self:do_zoom(-1)
  elseif k=="CTRL+LEFT" and v==1 then
    self:delta_cursor(-1) -- which cursor
  elseif k=="CTRL+RIGHT" and v==1 then
    self:delta_cursor(1)
  elseif k=="SHIFT+LEFT" and v>0 then
    self:do_move(-10) -- big steps: ten pixels
  elseif k=="SHIFT+RIGHT" and v>0 then
    self:do_move(10)
  elseif k=="CTRL+B" and v==1 then
    self.menu=1
  elseif k=="LEFT" and v>0 then
    self:do_move(-1)
  elseif k=="RIGHT" and v>0 then
    self:do_move(1)
  elseif k=="ENTER" and v==1 then
    if self.is_clip then
      self:audition()
    elseif self.is_melodic then
      self:audition(true)
    else
      self:add_cursor()
    end
  elseif k=="BACKSPACE" and v==1 then
    self:delete_cursor()
  elseif k=="SPACE" and v==1 then
    if self.is_clip then
      self:audition() -- starts or stops the loop
    else
      self:audition(true)
    end
  end
end

function Sample:enc(k,d)
  local before=self.cursors~=nil and self:undo_state() or nil
  self:enc_inner(k,d)
  if before~=nil then
    self:undo_note(before,"E"..k)
  end
end

function Sample:enc_inner(k,d)
  if self.menu~=nil then
    -- the list of CTRL+B: E2 picks a row
    if k==2 and d~=0 then
      self:menu_select(d>0 and 1 or -1)
    end
    return
  end
  if self.choosing~=nil then
    if (k==2 or k==3) and d~=0 then
      self.choosing=self.choosing=="auto" and "manual" or "auto"
    end
    return
  end
  if k==1 then
    self:adjust_kick(self.ci,d)
  elseif k==2 then
    self:do_move(d)
  elseif k==3 and d~=0 then
    self:do_zoom(d)
  end
end

function Sample:key(k,z)
  local before=self.cursors~=nil and self:undo_state() or nil
  self:key_inner(k,z)
  if before~=nil then
    self:undo_note(before)
  end
end

function Sample:key_inner(k,z)
  if self.menu~=nil then
    -- the list of CTRL+B: K3 does the row, K2 closes it
    if z==1 and k==3 then
      self:menu_do()
    elseif z==1 and k==2 then
      self.menu=nil
    end
    return
  end
  if self.choosing~=nil then
    if k==3 and z==1 then
      self:choose(self.choosing)
    end
    return
  end
  if k==1 then
    self.k1=z==1
  elseif k==2 and z==1 then
    self:sel_cursor(self.ci+1)
  elseif k==3 then
    if self.k1 then
      if z==1 then
        -- calculate offsets
        self:get_onsets()
      end
    elseif self.is_clip then
      if z==1 then
        self:audition()
      end
    else
      self:audition(z==1)
    end
  end
end

-- the playhead (from the engine, about 10 a second while a voice plays it): shown for 3 frames
-- (at 15 a second), so it stays up between reports and goes soon after the voice ends
function Sample:set_position(pos)
  self.show=3
  self.show_pos=pos
end

function Sample:delta_cursor(d)
  self:sel_cursor(self.ci+d)
end

function Sample:sel_cursor(ci)
  if self.duration==nil then
    do return end
  end
  local n=#self.cursors
  if n==0 then
    return
  end
  self.ci=(ci-1)%n+1
  local view_duration=(self.view[2]-self.view[1])
  local cursor=self.cursors[self.ci]
  if view_duration~=self.duration and (cursor<self.view[1] or cursor>self.view[2]) then
    local prev_view=cursor-view_duration/2
    local next_view=cursor+view_duration/2
    self.view={util.clamp(prev_view,0,self.duration),util.clamp(next_view,0,self.duration)}
  end
end

function Sample:zoom(zoom_in,zoom_amount)
  if self.duration==nil then
    do return end
  end

  zoom_amount=zoom_amount or 1.5
  local view_duration=(self.view[2]-self.view[1])
  local view_duration_new=zoom_in and view_duration/zoom_amount or view_duration*zoom_amount
  local cursor=self.cursors[self.ci]
  local cursor_frac=(cursor-self.view[1])/view_duration
  local view_new={0,0}
  view_new[1]=util.clamp(cursor-view_duration_new*cursor_frac,0,self.duration)
  view_new[2]=util.clamp(view_new[1]+view_duration_new,0,self.duration)
  if (view_new[2]-view_new[1])<0.005 then
    do return end
  end
  self.view={view_new[1],view_new[2]}
end

function Sample:get_render()
  local rendered=string.format("%s%s_%3.3f_%3.3f_%d_%d.png",self.path_to_pngs,self.filename,self.view[1],self.view[2],self.width,self.height)
  if not util.file_exists(rendered) then
    if self.view[1]>self.view[2] then
      self.view[1],self.view[2]=self.view[2],self.view[1]
    end
    local cmd=string.format("%s -q -i '%s' -o '%s' -s %2.4f -e %2.4f -w %2.0f -h %2.0f --background-color 000000 --waveform-color 757575 --no-axis-labels --compression 0 &",audiowaveform,self.path_to_dat,rendered,self.view[1],self.view[2],self.width,self.height)
    dprint(cmd)
    os.execute(cmd)
  end
  return rendered
end

-- "save cursors" in the list of CTRL+B: keep these cursors as the ones "auto" finds for this file from now on
function Sample:save_cursors()
  if self:fixed() then
    return
  end
  self.path_to_cursors=self:cursor_cache_path()
  dprint("writing cursor file",self.path_to_cursors)
  local file=io.open(self.path_to_cursors,"w+")
  if file~=nil then
    file:write(json.encode({cursors=self.cursors}))
    file:close()
    show_message("cursors saved!")
  end
end

-- a wavetable's cycle length in seconds, and how many whole cycles the file holds
function Sample:cycles()
  local idx=self.inst~=nil and instrument_.value(self.inst,"mel_cycle") or 4
  local len=(256<<(util.clamp(math.floor(idx or 4),1,4)-1))/self.sample_rate
  return len,math.max(1,math.floor(self.duration/len))
end

-- melodic in wavetable (2) or granular (3) mode: the mode and where its position is in the file, in
-- seconds (the middle of the wavetable's cycle; in grains between the start and end markers). nil in
-- sample mode and for the other kinds.
function Sample:melodic_position()
  if not self.is_melodic or self.inst==nil then
    return nil
  end
  local mode=math.floor(instrument_.value(self.inst,"mel_mode") or 1)
  local at=util.clamp(instrument_.value(self.inst,"mel_position") or 0,0,1)
  if mode==2 then
    local len,cycles=self:cycles()
    return mode,(at*(cycles-1)+0.5)*len
  elseif mode==3 then
    local s,e=self.cursors[1] or 0,self.cursors[4] or self.duration
    return mode,s+at*(e-s)
  end
  return nil
end

function Sample:redraw()
  if not self.loaded then
    do return end
  end
  self.blink=self.blink-1
  if self.blink<0 then
    self.blink=8
  end
  local sel_level=self.blink>4 and 15 or 1
  local x=7
  local y=8
  if show_cursor==nil then
    show_cursor=true
  end
  self:debounce()
  local png_file=self:get_render()
  if util.file_exists(png_file) then
    screen.aa(1)
    screen.display_png(self:get_render(),x,y)
    screen.aa(0)
  end

  for i,cursor in ipairs(self.cursors) do
    if cursor>=self.view[1] and cursor<=self.view[2] then
      local pos=util.linlin(self.view[1],self.view[2],1,self.width,cursor)
      local level=i==self.ci and sel_level or look.text
      screen.level(level)
      screen.move(pos+x,64-self.height)
      screen.line(pos+x,64)
      screen.stroke()
    end
  end
  -- melodic and clip: each marker's letter at the foot of its line, on black so the waveform doesn't
  -- hide it (left of the line near the right edge). The selected one last, on top.
  -- melodic as a wavetable or in grains: a dotted line where the position is, and a wavetable's cycles
  -- as marks along the top once they are wide enough
  local mode,at_pos=self:melodic_position()
  if mode~=nil then
    local to_x=function(t) return util.linlin(self.view[1],self.view[2],1,self.width,t)+x end
    if mode==2 then
      local len,cycles=self:cycles()
      if len*self.width/(self.view[2]-self.view[1])>=4 then
        screen.level(look.text)
        for k=math.max(0,math.ceil(self.view[1]/len)),math.min(cycles,math.floor(self.view[2]/len)) do
          screen.rect(math.floor(to_x(k*len)),64-self.height,1,2)
          screen.fill()
        end
      end
    end
    if at_pos>=self.view[1] and at_pos<=self.view[2] then
      screen.level(15)
      local px=math.floor(to_x(at_pos))
      for py=64-self.height,63,2 do
        screen.pixel(px,py)
      end
      screen.fill()
    end
  end

  if self:fixed() then
    local letters=self.is_clip and CLIP_LETTERS or MARKER_LETTERS
    local order={}
    for i=1,#self.cursors do
      if i~=self.ci then
        table.insert(order,i)
      end
    end
    table.insert(order,self.ci)
    for _,i in ipairs(order) do
      local cursor=self.cursors[i]
      local letter=letters[i]
      if letter~=nil and cursor>=self.view[1] and cursor<=self.view[2] then
        local lx=util.linlin(self.view[1],self.view[2],1,self.width,cursor)+x
        local w=screen.text_extents(letter)
        local left=lx+w+3>128
        local bx=left and lx-w-2 or lx+1
        screen.level(0)
        screen.rect(bx,57,w+2,7)
        screen.fill()
        screen.level(i==self.ci and look.selected or look.text)
        screen.move(bx+1,63)
        screen.text(letter)
      end
    end
  end

  if self.show~=nil and self.show>0 then
    self.show=self.show-1
    self.is_playing=true
    screen.level(15)
    local cursor=self.show_pos
    if cursor>=self.view[1] and cursor<=self.view[2] then
      local pos=util.linlin(self.view[1],self.view[2],1,self.width,cursor)
      screen.aa(1)
      screen.level(15)
      screen.move(pos+x,64-self.height)
      screen.line(pos+x,64)
      screen.stroke()
      screen.aa(0)
    end
  else
    self.is_playing=false
  end

  -- header: (drum) the digit that plays the selected slice in a pattern (0 = first, F = 16th),
  -- the file name, and (drum) how many cursors there are or (melodic) the selected marker's name
  local title=(self.norm_db~=nil and "n" or "").."/"..self.filename -- n: normalized
  local max=self.is_clip and 12 or 18 -- a clip's header also shows the loop's length in beats
  if #title>max then
    title=title:sub(1,max-1).."~"
  end
  screen.level(look.bar)
  screen.rect(7,0,128,7)
  screen.fill()
  screen.level(params:get(TP_x.."mute")==1 and look.bar_text_muted or look.bar_text)
  screen.move(8+x,6)
  screen.text(title)
  if self.is_clip then
    -- the selected marker's name, and the loop's length in beats at the clip's bpm; ~ when it isn't
    -- whole 1/16s (the loop then restarts with its pattern)
    screen.move(127,6)
    screen.text_right(string.format("%s %.2fb%s",CLIP_NAMES[self.ci] or "",self:clip_beats(),
      self:clip_on_grid() and "" or "~"))
  elseif self.is_melodic then
    -- the selected marker's name
    screen.move(127,6)
    screen.text_right(MARKER_NAMES[self.ci] or "")
  else
    screen.move(6+x,6)
    screen.text_right(string.format("%X",self.ci-1))
    screen.move(127,6)
    screen.text_right(#self.cursors.." cursors")
  end

  if self.kick_change>0 then
    self.kick_change=self.kick_change-1
    screen.move(128,15)
    screen.level(self.kick_change)
    screen.text_right((self.kick[self.ci] or -48).." dB")
  end

  if self.choosing~=nil then
    -- the auto / manual question
    screen.level(0)
    screen.rect(24,20,90,30)
    screen.fill()
    screen.level(15)
    screen.rect(24.5,20.5,89,29)
    screen.stroke()
    screen.move(69,30)
    screen.text_center("find cursors?")
    for i,a in ipairs({"auto","manual"}) do
      local cx=i==1 and 50 or 88
      if self.choosing==a then
        screen.level(look.selected)
        screen.rect(cx-17,36,34,9)
        screen.fill()
        screen.level(0)
      else
        screen.level(look.text)
      end
      screen.move(cx,43)
      screen.text_center(a)
    end
  elseif self.menu~=nil then
    self:draw_menu()
  end
end

return Sample
