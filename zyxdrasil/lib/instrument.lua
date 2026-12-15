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

function Instrument.set_value(inst,field,value)
  local f=schema.field(field)
  value=schema.clamp(f,value)
  inst.values[field]=value
  inst.dirty=true
  for _,t in ipairs(loaded_tracks(inst)) do
    t:instrument_edited(field)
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

-- how many of these instruments (all of them: nil) miss their sample. Each one goes to the console
-- (maiden) with its path; the screen has room only for the count.
function Instrument.count_missing(insts)
  local n=0
  for _,inst in pairs(insts or instruments) do
    if Instrument.sample_missing(inst) then
      n=n+1
      print(string.format("missing sample: instrument %s %s",Instrument.hex(inst.id),inst.sample.file))
    end
  end
  return n
end

-- "3 samples missing", or nil
function Instrument.missing_text(n)
  if n>0 then
    return string.format("%d sample%s missing",n,n==1 and "" or "s")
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
function Instrument.copy_timbre(inst,j)
  local t={}
  for _,f in ipairs(schema.oilcan_fields) do
    t[f.id]=Instrument.value(inst,f.id.."_"..j)
  end
  return t
end

-- put copied values into timbre j (CTRL+V): tracks playing the instrument hear it right away
function Instrument.paste_timbre(inst,j,t)
  for _,f in ipairs(schema.oilcan_fields) do
    if t[f.id]~=nil then
      Instrument.set_value(inst,f.id.."_"..j,t[f.id])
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
  inst.knobs=schema.default_knobs(inst.type)
  if type(data.knobs)=="table" then
    for k=1,4 do
      if type(data.knobs[k])=="table" then
        inst.knobs[k]=data.knobs[k]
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
