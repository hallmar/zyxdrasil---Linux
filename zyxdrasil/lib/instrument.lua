-- instruments: plain tables numbered 1-255 (shown 01-FF), created on demand, edited only on the
-- Instrument screen. A track copies an instrument's values into track.v when a pattern starts.

local Instrument={}

INSTRUMENT_MAX=255
instruments={}

local function copy(t)
  if type(t)~="table" then
    return t
  end
  local c={}
  for k,v in pairs(t) do
    c[k]=copy(v)
  end
  return c
end
Instrument.copy=copy

function Instrument.new_table(n)
  local inst={
    id=n,
    name="",
    type=TYPE_MXSYNTHS,
    values=schema.defaults(TYPE_MXSYNTHS),
    knobs=schema.default_knobs(TYPE_MXSYNTHS),
    lfos=lfo_.sanitize(nil,TYPE_MXSYNTHS), -- 4 LFOs (lib/lfo.lua), edited on the LFO page (CTRL+I twice)
    sample=nil, -- {file=path, state=json} once a sample is loaded
    dirty=false,
  }
  return inst
end

-- returns instruments[n], creating it on first use (type mx.synths, schema defaults)
function get_instrument(n)
  n=tonumber(n)
  if n==nil or n<1 or n>INSTRUMENT_MAX then
    return nil
  end
  n=math.floor(n)
  if instruments[n]==nil then
    instruments[n]=Instrument.new_table(n)
  end
  return instruments[n]
end

function Instrument.hex(n)
  if n==nil or n==0 then
    return "--"
  end
  return string.format("%02X",n)
end

-- schema defaults for the type, with the instrument's own values on top
function Instrument.full_values(inst)
  local v=schema.defaults(inst.type)
  for k,x in pairs(inst.values) do
    if v[k]~=nil then
      v[k]=x
    end
  end
  return v
end

function Instrument.value(inst,field)
  local v=inst.values[field]
  if v==nil then
    local f=schema.field(field)
    if f~=nil then
      v=schema.default(f)
    end
  end
  return v
end

-- number of patterns that use instrument n
function Instrument.users(n)
  local count=0
  for _,ptn in pairs(patterns) do
    if ptn.instrument==n then
      count=count+1
    end
  end
  return count
end

-- tracks that have this instrument loaded right now
local function loaded_tracks(inst)
  local list={}
  if tracks==nil then
    return list
  end
  for _,t in ipairs(tracks) do
    if t.loaded_inst==inst.id then
      table.insert(list,t)
    end
  end
  return list
end

-- a stopped track whose highlighted (or armed) slot has this instrument loads it, when it hasn't
-- (track:live_prepare): so turning a MIDI instrument's audio on starts its external input, and the
-- Mixer's in strip goes, without playing first
local function load_on_stopped(inst)
  for _,t in ipairs(tracks or {}) do
    if t.loaded_inst~=inst.id and t:live_inst()==inst.id then
      t:live_prepare()
    end
  end
end

function Instrument.set_value(inst,field,value)
  local f=schema.field(field)
  value=schema.clamp(f,value)
  inst.values[field]=value
  inst.dirty=true
  for _,t in ipairs(loaded_tracks(inst)) do
    t:instrument_edited(field)
  end
  if field=="midi_audio" then
    load_on_stopped(inst)
  end
  -- annad's and bilun's kit row: with it on the patterns are digits, off they are notes: read again
  local ty=schema.types[inst.type]
  if ty~=nil and ty.kit==field and patterns~=nil then
    for _,ptn in pairs(patterns) do
      if ptn.instrument==inst.id then
        ptn:parse_tli()
      end
    end
  end
end

-- one of the 4 LFOs changed: tracks playing the instrument hear it right away
function Instrument.set_lfo(inst,i,l)
  inst.lfos[i]=l
  inst.dirty=true
  for _,t in ipairs(loaded_tracks(inst)) do
    t:apply_lfos(inst)
  end
end

function Instrument.set_knob(inst,k,knob)
  inst.knobs[k]=knob
  inst.dirty=true
  for _,t in ipairs(loaded_tracks(inst)) do
    t:instrument_reloaded()
  end
end

-- changing the type: the instrument remembers its values, knobs and LFOs under the type it leaves
-- (inst.by_type, until the script restarts: not saved, not cloned), and going back to a type it has
-- had brings those back. A type it hasn't had keeps the values whose names it shares, except the
-- type's own defaults and Schema.type_defaults; the rest take the new defaults.
function Instrument.set_type(inst,t)
  if schema.types[t]==nil or t==inst.type then
    return
  end
  inst.by_type=inst.by_type or {}
  inst.by_type[inst.type]={values=copy(inst.values),knobs=copy(inst.knobs),lfos=copy(inst.lfos)}
  inst.type=t
  local mem=inst.by_type[t]
  if mem~=nil then
    inst.values=Instrument.full_values({type=t,values=copy(mem.values)})
    inst.knobs=copy(mem.knobs)
    inst.lfos=lfo_.sanitize(copy(mem.lfos),t)
  else
    Instrument.take_type_defaults(inst,t)
  end
  inst.dirty=true
  -- a sample type other than the one the sample was loaded as (drum, melodic, clip) needs it loaded
  -- the other way. Through a type without a sample and back, it stays as it was.
  local smp=inst.sample_obj
  if smp~=nil and smp.loaded and schema.types[t].sample and schema.sample_kind(t)~=smp:kind() and inst.sample~=nil and inst.sample.file~=nil then
    Instrument.load_sample(inst,inst.sample.file,nil,true)
  end
  for _,tr in ipairs(loaded_tracks(inst)) do
    tr:instrument_reloaded(true)
  end
  if t==TYPE_MIDI then
    load_on_stopped(inst)
  end
end

-- what the Instrument screen's undo keeps of an instrument (lib/instundo.lua): its name, type,
-- values, knobs and LFOs. Not its sample.
function Instrument.snapshot(inst)
  return {name=inst.name,type=inst.type,values=copy(inst.values),knobs=copy(inst.knobs),lfos=copy(inst.lfos)}
end

-- the instrument becomes what a snapshot has, and is heard so
function Instrument.restore(inst,state)
  local type_changed=inst.type~=state.type
  inst.name=state.name
  inst.type=state.type
  inst.values=copy(state.values)
  inst.knobs=copy(state.knobs)
  inst.lfos=copy(state.lfos)
  inst.dirty=true
  if type_changed then
    -- as set_type: a sample loaded as another kind (drum, melodic, clip) is loaded the other way
    local smp=inst.sample_obj
    if smp~=nil and smp.loaded and schema.types[inst.type].sample and schema.sample_kind(inst.type)~=smp:kind() and inst.sample~=nil and inst.sample.file~=nil then
      Instrument.load_sample(inst,inst.sample.file,nil,true)
    end
  end
  Instrument.heard(inst,type_changed)
end

-- an instrument changed as a whole: tracks playing it get the new sound, and with another type its
-- patterns are read again (drum and oilcan read hex, the rest notes)
function Instrument.heard(inst,type_changed)
  for _,tr in ipairs(loaded_tracks(inst)) do
    tr:instrument_reloaded(type_changed)
  end
  if type_changed then
    for _,ptn in pairs(patterns) do
      if ptn.instrument==inst.id then
        ptn:parse_tli()
      end
    end
    if inst.type==TYPE_MIDI then
      load_on_stopped(inst)
    end
  end
end

-- the whole instrument, copied (CTRL+ALT+C on the Instrument screen) to be pasted over another
-- (CTRL+ALT+V), in this project or the next: kept in data/zyxdrasil/meta/instrument_clipboard.json
local clipboard=nil
local function clipboard_file()
  return _path.data.."zyxdrasil/meta/instrument_clipboard.json"
end

function Instrument.copy_whole(inst)
  clipboard=copy(Instrument.dumps(inst))
  clipboard.from=inst.id
  util.make_dir(_path.data.."zyxdrasil/meta")
  projectfile_.write_json(clipboard_file(),clipboard)
end

-- the copy over instrument number n: everything (name, type, values, knobs, LFOs, the sample and
-- its cursors). Returns the instrument and a note about a sample that is missing, or nil: nothing
-- was copied.
function Instrument.paste_whole(n)
  if clipboard==nil then
    clipboard=projectfile_.read_json(clipboard_file())
  end
  if clipboard==nil then
    return nil
  end
  local data=copy(clipboard)
  data.id=n
  data.from=nil
  local new=Instrument.loads(data)
  if new==nil then
    return nil
  end
  Instrument.heard(new,true)
  local missing=Instrument.samples_text(Instrument.find_missing({new}))
  Instrument.sample(new)
  return new,missing
end

-- the first time an instrument becomes type t: shared values carried over, the rest the defaults
function Instrument.take_type_defaults(inst,t)
  local old=inst.values
  local nv=schema.defaults(t)
  local keep_default={}
  for _,k in ipairs(schema.type_defaults) do
    keep_default[k]=true
  end
  -- the new type's own defaults win too (einradda: a closed filter, mono)
  for k,_ in pairs(schema.types[t].defaults or {}) do
    keep_default[k]=true
  end
  for k,_ in pairs(nv) do
    if old[k]~=nil and not keep_default[k] then
      nv[k]=old[k]
    end
  end
  inst.values=nv
  inst.knobs=schema.default_knobs(t)
  inst.lfos=lfo_.sanitize(inst.lfos,t) -- an LFO whose target the new type lacks turns off
end

-- the instrument's sample object (drum and melodic only), created and loaded when first needed
function Instrument.sample(inst)
  if inst==nil or schema.types[inst.type]==nil or not schema.types[inst.type].sample then
    return nil
  end
  if inst.sample_obj==nil then
    inst.sample_obj=sample_:new{id=inst.id}
    inst.sample_obj.inst=inst
    if inst.sample~=nil and inst.sample.file~=nil and util.file_exists(inst.sample.file) then
      Instrument.load_sample(inst,inst.sample.file,inst.sample.state)
    end
  end
  return inst.sample_obj
end

function Instrument.has_sample(inst)
  return inst~=nil and inst.sample_obj~=nil and inst.sample_obj.loaded
end

-- a sample type whose sample file isn't there (moved, renamed, another norns): it stays silent
function Instrument.sample_missing(inst)
  return inst~=nil and schema.types[inst.type]~=nil and schema.types[inst.type].sample
    and inst.sample~=nil and inst.sample.file~=nil and inst.sample.file~=""
    and not util.file_exists(inst.sample.file)
end

-- where missing samples are looked for: the audio folder, zxcvbn's data folder (its samples/), and
-- the projects (a bundle's samples)
function Instrument.sample_folders()
  local dirs={_path.audio,_path.data.."zxcvbn/"}
  if projectfile_~=nil then
    table.insert(dirs,projectfile_.folder())
  end
  return dirs
end

-- the files under the sample folders with one of these names: name -> {paths}. One find for all.
local function files_named(names)
  local found={}
  local dirs={}
  for _,d in ipairs(Instrument.sample_folders()) do
    if util.file_exists(d) then
      table.insert(dirs,projectfile_.q((d:gsub("/$",""))))
    end
  end
  if #dirs==0 then
    return found
  end
  local p=io.popen("find -L "..table.concat(dirs," ").." -type f 2>/dev/null")
  if p==nil then
    return found
  end
  for line in p:lines() do
    local name=line:match("([^/]+)$")
    if name~=nil and names[name] then
      found[name]=found[name] or {}
      table.insert(found[name],line)
    end
  end
  p:close()
  return found
end

-- how many folders, going up from the file, two paths share (break-ops/kick.wav in both: 1)
local function folders_shared(a,b)
  local pa,pb={},{}
  for part in a:gmatch("[^/]+") do table.insert(pa,part) end
  for part in b:gmatch("[^/]+") do table.insert(pb,part) end
  local n=0
  for i=1,math.min(#pa,#pb)-1 do
    if pa[#pa-i]~=pb[#pb-i] then
      break
    end
    n=n+1
  end
  return n
end

-- after a load, bundle or merge: these instruments' (all of them: nil) missing samples are looked for
-- by file name under the sample folders. The copy sharing the most folders with the old path wins
-- (break-ops/kick.wav over Samples/kick.wav); two equally good copies: it stays missing. A found one
-- loads (with its saved slices) and the instrument keeps the new path when the project is saved.
-- Each one goes to the console (maiden). Returns how many were found and how many are still missing.
function Instrument.find_missing(insts)
  local missing,names={},{}
  for _,inst in pairs(insts or instruments) do
    if Instrument.sample_missing(inst) then
      table.insert(missing,inst)
      names[inst.sample.file:match("([^/]+)$") or ""]=true
    end
  end
  if #missing==0 then
    return 0,0
  end
  local files=files_named(names)
  local found,left=0,0
  for _,inst in ipairs(missing) do
    local old=inst.sample.file
    local best,best_n,tie=nil,-1,false
    for _,path in ipairs(files[old:match("([^/]+)$") or ""] or {}) do
      local n=folders_shared(old,path)
      if n>best_n then
        best,best_n,tie=path,n,false
      elseif n==best_n then
        tie=true
      end
    end
    local hex=Instrument.hex(inst.id)
    if best~=nil and not tie then
      print(string.format("found sample: instrument %s %s -> %s",hex,old,best))
      Instrument.load_sample(inst,best,inst.sample.state)
      found=found+1
    else
      left=left+1
      if tie then
        print(string.format("missing sample: instrument %s %s: more than one copy, pick one with CTRL+O:",hex,old))
        for _,path in ipairs(files[old:match("([^/]+)$")]) do
          print("  "..path)
        end
      else
        print(string.format("missing sample: instrument %s %s",hex,old))
      end
    end
  end
  return found,left
end

-- the message part: "found 3 samples", "found 3, 1 missing", "2 samples missing", or nil
function Instrument.samples_text(found,left)
  local function s(n) return n==1 and "" or "s" end
  if found>0 and left>0 then
    return string.format("found %d, %d missing",found,left)
  elseif found>0 then
    return string.format("found %d sample%s",found,s(found))
  elseif left>0 then
    return string.format("%d sample%s missing",left,s(left))
  end
end

-- ask: loaded by hand (file picker, type change). A drum sample then asks auto or manual.
function Instrument.load_sample(inst,path,state,ask)
  if not util.file_exists(path) or string.sub(path,-1)=="/" then
    show_message("no file")
    return
  end
  if inst.sample_obj==nil then
    inst.sample_obj=sample_:new{id=inst.id}
    inst.sample_obj.inst=inst
  end
  print(string.format("instrument %s: load sample %s",Instrument.hex(inst.id),path))
  -- a saved state with cursors (a project, a PSET) restores them: no onset detection for them
  local saved=state~=nil and state~="{}" and json.decode(state) or nil
  local restoring=type(saved)=="table" and saved.cursors~=nil
  inst.sample_obj:load_sample(path,schema.sample_kind(inst.type),Instrument.value(inst,"slices") or 16,ask and (state==nil or state=="{}"),restoring)
  if state~=nil and state~="{}" then
    inst.sample_obj:loads(state)
  end
  inst.sample=inst.sample or {}
  inst.sample.file=path
  inst.dirty=true
end

-- import an oilcan .oilkit file into the 7 timbres. Returns true when it was read.
-- The file is the zxcvbn format: 7 lists of the timbre values in Schema.oilcan_fields order.
function Instrument.import_oilkit(inst,path)
  if not util.file_exists(path) then
    show_message("no kit file")
    return false
  end
  local r=tab.load(path)
  if type(r)~="table" then
    show_message("could not read kit")
    return false
  end
  for j=1,OILCAN_NUM_TIMBERS do
    if r[j]~=nil then
      for k,f in ipairs(schema.oilcan_fields) do
        if r[j][k]~=nil then
          Instrument.set_value(inst,f.id.."_"..j,r[j][k])
        end
      end
    end
  end
  return true
end

-- one oilcan timbre's values, by field id (the Instrument screen's CTRL+C)
-- the fields one timbre (oilcan) or one slot (an annad or bilun kit) has, without its number
local function part_fields(inst)
  local ty=schema.types[inst.type]
  if ty~=nil and ty.slots then
    return ty.slot_fields
  end
  local ids={}
  for i,f in ipairs(schema.oilcan_fields) do
    ids[i]=f.id
  end
  return ids
end

function Instrument.copy_timbre(inst,j)
  local t={}
  for _,id in ipairs(part_fields(inst)) do
    t[id]=Instrument.value(inst,id.."_"..j)
  end
  return t
end

-- put copied values into timbre j (CTRL+V): tracks playing the instrument hear it right away
function Instrument.paste_timbre(inst,j,t)
  for _,id in ipairs(part_fields(inst)) do
    if t[id]~=nil then
      Instrument.set_value(inst,id.."_"..j,t[id])
    end
  end
end

-- save the 7 timbres to an .oilkit file (same format as import_oilkit reads)
function Instrument.save_oilkit(inst,path)
  local r={}
  for j=1,OILCAN_NUM_TIMBERS do
    r[j]={}
    for k,f in ipairs(schema.oilcan_fields) do
      r[j][k]=Instrument.value(inst,f.id.."_"..j)
    end
  end
  tab.save(r,path)
end

-- what gets saved: everything but the runtime sample object
function Instrument.dumps(inst)
  local data={
    id=inst.id,
    name=inst.name,
    type=inst.type,
    level=schema.LEVEL, -- its volume is for the engine with the loudness makeup (Instrument.level_upgrade)
    values=inst.values,
    knobs=inst.knobs,
    lfos=inst.lfos,
  }
  -- option fields also by their text: lists that change (mx.samples sets, MIDI devices) still
  -- find the same choice on load
  local names={}
  for k,v in pairs(inst.values or {}) do
    local f=schema.field(k)
    if f~=nil and f.kind=="option" and type(v)=="number" then
      local o=schema.options(f)[v]
      if o~=nil then
        names[k]=tostring(o)
      end
    end
  end
  if next(names)~=nil then
    data.option_names=names
  end
  if inst.sample~=nil and inst.sample.file~=nil then
    data.sample={file=inst.sample.file}
    if inst.sample_obj~=nil and inst.sample_obj.loaded then
      data.sample.state=inst.sample_obj:dumps()
    else
      data.sample.state=inst.sample.state
    end
  end
  return data
end

-- melodic, drum, clip and midi had a low-pass filter (a cutoff note, the shared filter field); now
-- they have a DJ filter (djfilter, -100..100). An older instrument's cutoff becomes the low-pass side
-- at about the same frequency (open: off), and a knob or LFO on the filter moves the DJ filter.
local DJ_TYPES={[TYPE_MELODIC]=true,[TYPE_DRUM]=true,[TYPE_CLIP]=true,[TYPE_MIDI]=true}
function Instrument.filter_to_dj(note)
  note=tonumber(note)
  if note==nil or note>=134 then
    return 0
  end
  local hz=440*2^((note-69)/12)
  return util.clamp(-util.round(100*math.log(20000/hz)/math.log(1000)),-100,0)
end

function Instrument.dj_upgrade(t,values,data)
  if not DJ_TYPES[t] then
    return
  end
  if values.djfilter==nil and values.filter~=nil then
    values.djfilter=Instrument.filter_to_dj(values.filter)
  end
  for _,kn in pairs(type(data.knobs)=="table" and data.knobs or {}) do
    if type(kn)=="table" and kn.field=="filter" then
      local k=schema.knob("djfilter")
      kn.field,kn.min,kn.max=k.field,k.min,k.max
    end
  end
  for _,l in pairs(type(data.lfos)=="table" and data.lfos or {}) do
    if type(l)=="table" and l.target=="filter" then
      l.target="djfilter"
    end
  end
end

-- an instrument saved before the synths were brought to one loudness: the engine now plays it louder
-- (or softer) by schema.level_makeup, so its volume goes the other way and it sounds as it did. A knob
-- on its volume moves with it. inst.values and inst.type are set; inst.knobs come after (loads).
function Instrument.level_upgrade(inst,data)
  if (tonumber(data.level) or 1)>=schema.LEVEL then
    return 0
  end
  local d=schema.level_makeup(inst.type,inst.values)
  if d==0 then
    return 0
  end
  local f=schema.field("volume")
  local lo,hi=f.min or -48,f.max or 12
  inst.values.volume=util.clamp((tonumber(inst.values.volume) or 0)-d,lo,hi)
  for _,kn in ipairs(type(data.knobs)=="table" and data.knobs or {}) do
    if type(kn)=="table" and kn.field=="volume" then
      for _,key in ipairs({"min","max","punch"}) do
        if tonumber(kn[key])~=nil then
          kn[key]=util.clamp(kn[key]-d,lo,hi)
        end
      end
    end
  end
  return d
end

function Instrument.loads(data)
  if data==nil or tonumber(data.id)==nil then
    return nil
  end
  local inst=Instrument.new_table(math.floor(data.id))
  inst.name=data.name or ""
  local values=data.values or {}
  if data.type==TYPE_JF then
    -- jf is now one of crow's outputs: an old jf instrument loads as crow set to "jf"
    inst.type=TYPE_CROW
    values={volume=values.volume,crow_type=CROW_JF}
  elseif schema.types[data.type]~=nil then
    inst.type=data.type
  end
  if inst.type==TYPE_SYNK and values.synk_model==nil and values.fletta_model~=nil then
    values.synk_model=schema.synk_from_fletta(values.fletta_model) -- a fletta from Zyxi
  end
  Instrument.dj_upgrade(inst.type,values,data)
  inst.values=Instrument.full_values({type=inst.type,values=values})
  if type(data.option_names)=="table" then
    for k,name in pairs(data.option_names) do
      local f=schema.field(k)
      if f~=nil and f.kind=="option" and inst.values[k]~=nil then
        for i,o in ipairs(schema.options(f)) do
          if tostring(o)==name then
            inst.values[k]=i
            break
          end
        end
      end
    end
  end
  Instrument.level_upgrade(inst,data)
  if (tonumber(inst.values.midi_audio) or 1)>2 then
    inst.values.midi_audio=2 -- in L and in R are gone: an external input is stereo
  end
  inst.knobs=schema.default_knobs(inst.type)
  if type(data.knobs)=="table" then
    -- a knob on a field the type no longer has (midi's cc value) is left empty
    local has={}
    for _,name in ipairs(schema.field_names(inst.type)) do
      has[name]=true
    end
    for k=1,4 do
      local kn=data.knobs[k]
      if type(kn)=="table" then
        inst.knobs[k]=(kn.field==nil or has[kn.field]) and kn or {}
      end
    end
  end
  inst.lfos=lfo_.sanitize(data.lfos,inst.type)
  inst.sample=data.sample
  inst.dirty=true -- it came from disk, so keep saving it
  instruments[inst.id]=inst
  return inst
end

-- should this instrument be written to disk?
function Instrument.should_save(inst)
  return inst.dirty or Instrument.users(inst.id)>0
end

-- a number is free for a clone when nothing was ever kept there: never edited and no pattern uses it
function Instrument.is_free(n)
  return instruments[n]==nil or not Instrument.should_save(instruments[n])
end

-- the lowest free number 01-FF, or nil when all are taken
function Instrument.free_number()
  for n=1,INSTRUMENT_MAX do
    if Instrument.is_free(n) then
      return n
    end
  end
end

-- CTRL+SHIFT+C on the Instrument screen: everything (name, type, values, knobs, LFOs, the sample
-- and its cursors) copied to number n, which it replaces. Patterns keep their own instruments.
function Instrument.clone(inst,n)
  local data=copy(Instrument.dumps(inst))
  data.id=n
  return Instrument.loads(data)
end

return Instrument
