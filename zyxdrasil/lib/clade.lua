-- the Instrument screen (CTRL+I). Edits one instrument at a time; instruments are created as you browse.
--   UP/DOWN, E2          select a row (PAGE UP/DOWN: PAGE_ROWS at a time)
--   LEFT/RIGHT, E3       change the value by one step (SHIFT: coarse)
--   CTRL+LEFT/RIGHT      previous / next instrument number
--   CTRL+SHIFT+RIGHT     a new instrument: the lowest free number; again, the next free above
--                        (CTRL+SHIFT+LEFT: below). Not assigned: ENTER does that
--   ENTER                assign the shown instrument to the pattern you came from
--   letters, BACKSPACE   type the name (on the name row)
--   TAB                  sample view (drum, melodic)
--   CTRL+O               load a sample (drum, melodic), or the kit list (oilcan: load and save .oilkit)
--   CTRL+M               mute the selected track
--   CTRL+I               the instrument's LFO page (lib/lfopage.lua); CTRL+I again comes back
--   CTRL+R               the record page (drum, melodic; lib/recorder.lua); CTRL+R again comes back
--                        oilcan: a sound at random for the timbre shown (the "random timbre" row
--                        too; SHIFT+RIGHT there: every timbre)
--   CTRL+C, CTRL+V       oilcan: copy the shown timbre, paste into the shown timbre (any instrument)
--                        the other types: as CTRL+ALT+C and CTRL+ALT+V
--   CTRL+ALT+C, +V       copy the whole instrument, paste it over the shown one (kept from project
--                        to project)
--   CTRL+Z, CTRL+Y       undo and redo what was changed here and on the LFO page (lib/instundo.lua)
--   CTRL+F               the patterns that play it and their slots (lib/uses.lua)
-- After a row's value, what the track at the cursor plays it with when that differs: (a note's
-- code), {a knob}, [the track's own].
local clade={}

local timbre_clipboard=nil -- CTRL+C on an oilcan instrument: {values=,from=} (until restart)

local VISIBLE_ROWS=6
local ROW_WIDTH=121 -- label (from x=2) and value (to x=127) together, leaving a gap between them
local NAME_MAX=16

function string.split(pString,pPattern)
  local Table={} -- NOTE: use {n = 0} in Lua-5.0
  local fpat="(.-)"..pPattern
  local last_end=1
  local s,e,cap=pString:find(fpat,1)
  while s do
    if s~=1 or cap~="" then
      table.insert(Table,cap)
    end
    last_end=e+1
    s,e,cap=pString:find(fpat,last_end)
  end
  if last_end<=#pString then
    cap=pString:sub(last_end)
    table.insert(Table,cap)
  end
  return Table
end

function clade:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function clade:init()
  self.inst_n=1 -- the instrument shown (also "the last viewed")
  self.row=2 -- the name row (1 is the library's save and load)
  self.top=1 -- first visible row
  self.timbre=1 -- oilcan timbre shown
  self.mode="fields" -- "fields", "sample", "files" (sample picker), "kits" (oilcan kit list), "lfo", "record"
  -- or "library" (the instrument library's load list, lib/instlib.lua)
  self.lib=instlib_:new()
  self.lib_pick=1 -- the library row's field: 1 save, 2 load
  self.lfo=lfopage_:new()
  self.target=nil -- the pattern ENTER assigns to
  self.kits=kitlist_:new()
end

-- show the highlighted slot's pattern instrument, or the last viewed one when that pattern has none
function clade:open()
  self.target=patterns[track_patterns[TP_x][TP_y]]
  if self.target~=nil and (self.target.instrument or 0)>0 then
    self.inst_n=self.target.instrument
  end
  get_instrument(self.inst_n)
  if self.mode=="record" then
    if recorder.state~="setup" then
      return -- a take that is recording, waiting or being trimmed stays on screen
    end
    recorder:close()
  end
  self.mode="fields"
end

function clade:inst()
  return get_instrument(self.inst_n)
end

-- reads the shown instrument's values (for schema.label_for, format_for and unused)
function clade:getter()
  local inst=self:inst()
  return function(field) return instrument_.value(inst,field) end
end

function clade:assigned()
  return self.target~=nil and self.target.instrument==self.inst_n
end

-- the rows for the shown instrument, in screen order
function clade:rows()
  local inst=self:inst()
  local ty=schema.types[inst.type]
  local rows={{kind="library",label="library"},{kind="name",label="name"},{kind="type",label="type"}}
  if ty.sample then
    table.insert(rows,{kind="sample",label="sample"})
  end
  local get=self:getter()
  for _,field in ipairs(ty.fields) do
    if not schema.unused(inst.type,get,field) then
      table.insert(rows,{kind="field",field=field})
    end
    if ty.timbres and field=="volume" then
      table.insert(rows,{kind="timbre",label="timbre"})
      table.insert(rows,{kind="action",label="preview timbre",value="RIGHT",fn=function()
        tracks[TP_x]:play_fn_preview_oilcan(inst,self.timbre)
      end})
      -- a sound at random for the timbre shown (CTRL+R too); SHIFT+RIGHT: all of them
      table.insert(rows,{kind="action",label="random timbre",value="RIGHT",fn=function(all)
        self:randomize(all)
      end})
      for _,f in ipairs(schema.oilcan_fields) do
        table.insert(rows,{kind="field",field=f.id.."_"..self.timbre,label="  "..f.label})
      end
    end
    -- annad, bilun: under the kit row, with kit on the slot shown and its rows; a sound at random
    -- for it (CTRL+R too; SHIFT+RIGHT: every slot), or with kit off for the one sound
    if ty.slots and field==ty.kit then
      local kit=schema.is_kit(inst.type,get)
      if kit then
        table.insert(rows,{kind="timbre",label="slot"})
      end
      table.insert(rows,{kind="action",label=kit and "preview slot" or "preview",value="RIGHT",fn=function()
        tracks[TP_x]:play_fn_preview_oilcan(inst,kit and self.timbre or 0)
      end})
      table.insert(rows,{kind="action",label=kit and "random slot" or "random sound",value="RIGHT",fn=function(all)
        self:randomize(all)
      end})
      if kit then
        for _,id in ipairs(ty.slot_fields) do
          local name=id.."_"..self.timbre
          if not schema.unused(inst.type,get,name) then
            table.insert(rows,{kind="field",field=name,label="  "..schema.field(id).label})
          end
        end
      end
    end
  end
  for k=1,KNOB_COUNT do
    table.insert(rows,{kind="knob_field",k=k,label="knob "..k})
    if inst.knobs[k]~=nil and inst.knobs[k].field~=nil then
      table.insert(rows,{kind="knob_min",k=k,label="  min"})
      table.insert(rows,{kind="knob_max",k=k,label="  max"})
      -- where the field jumps while the knob is punched (the grid's THROW rows 3-6, a mapped "punch" param)
      table.insert(rows,{kind="knob_punch",k=k,label="  punch"})
    end
  end
  if inst.type==TYPE_MIDI then
    table.insert(rows,{kind="action",label="midi panic",value="RIGHT",fn=function()
      for _,t in ipairs(tracks) do
        if t.loaded_inst==inst.id then
          t:midi_panic()
        end
      end
      show_message("midi panic")
    end}) 
  end
  return rows
end

-- a field's label, with the shortcode letters that set it, e.g. "filter (i)", and a ~ when one of
-- the instrument's LFOs moves it (the LFO page has the settings)
function clade:row_label(r)
  if r.label~=nil then
    return r.label
  end
  local inst=self:inst()
  local label=schema.label_for(inst.type,self:getter(),r.field)
  local letters=schema.shortcode_letters(inst.type,r.field)
  if letters~=nil then
    label=label.." ("..table.concat(letters,",")..")"
  end
  if r.kind=="field" and lfo_.can_move(inst.type,r.field) then
    for _,l in ipairs(inst.lfos or {}) do
      if l.target==r.field then
        return label.." ~"
      end
    end
  end
  return label
end

-- what the track at the cursor plays a field with, when it plays this instrument and that differs
-- from the stored value: a knob move (until the next pattern start) or a note's shortcode
function clade:row_sounding(r)
  if r.kind~="field" then
    return nil
  end
  local inst=self:inst()
  local t=tracks[TP_x]
  if t==nil or t.loaded_inst~=inst.id or t.v_type~=inst.type then
    return nil
  end
  local v,whose=t:sounding(r.field)
  if v==nil then
    return nil
  end
  local sounding=schema.format_for(inst.type,self:getter(),r.field,v)
  if sounding==schema.format_for(inst.type,self:getter(),r.field,instrument_.value(inst,r.field)) then
    return nil
  end
  -- in brackets by whose it is, as Zyxi shows it: (a note's code), {a knob}, [the track's own]
  if whose=="note" then
    return "("..sounding..")"
  elseif whose=="knob" then
    return "{"..sounding.."}"
  elseif whose=="own" then
    return "["..sounding.."]"
  end
  return ">"..sounding
end

-- "stored (sounding)", shortened until it fits beside the label
function clade:fit(label,stored,sounding)
  local room=ROW_WIDTH-screen.text_extents(label)
  for _,v in ipairs({stored.."  "..sounding,stored.." "..sounding}) do
    if screen.text_extents(v)<=room then
      return v
    end
  end
  return sounding
end

-- CTRL+ALT+C / CTRL+ALT+V: the whole instrument
function clade:copy_paste_whole(is_copy)
  local inst=self:inst()
  if is_copy then
    instrument_.copy_whole(inst)
    show_message("copied I"..instrument_.hex(inst.id)..(inst.name~="" and (" "..inst.name) or ""))
    return
  end
  local new,missing=instrument_.paste_whole(inst.id)
  if new==nil then
    show_message("nothing copied: CTRL+ALT+C")
    return
  end
  self.timbre=1
  self:select_row(0)
  show_message("pasted over I"..instrument_.hex(new.id)..(missing~=nil and (", "..missing) or ""),missing~=nil and 4 or nil)
end

function clade:row_value(r)
  local inst=self:inst()
  if r.kind=="name" then
    return inst.name~="" and inst.name or "--"
  elseif r.kind=="type" then
    return schema.type_name(inst.type)
  elseif r.kind=="sample" then
    local smp=inst.sample_obj
    if smp~=nil and smp.loaded then
      return smp.filename
    elseif inst.sample~=nil and inst.sample.file~=nil then
      local _,fname=string.match(inst.sample.file,"(.-)([^\\/]-%.?([^%.\\/]*))$")
      if instrument_.sample_missing(inst) then
        return "missing "..(fname or "?") -- the file isn't there: CTRL+O loads another
      end
      return fname or "?"
    end
    return "CTRL+O loads"
  elseif r.kind=="field" then
    return schema.format_for(inst.type,self:getter(),r.field,instrument_.value(inst,r.field))
  elseif r.kind=="timbre" then
    if schema.types[inst.type].slots then
      return string.format("%d (digit %d)",self.timbre,self.timbre-1) -- a pattern's digit plays it
    end
    return tostring(self.timbre)
  elseif r.kind=="knob_field" then
    local a=inst.knobs[r.k]
    if a==nil or a.field==nil then
      return "none"
    end
    return schema.label_for(inst.type,self:getter(),a.field)
  elseif r.kind=="knob_min" or r.kind=="knob_max" then
    local a=inst.knobs[r.k]
    return schema.format_for(inst.type,self:getter(),a.field,r.kind=="knob_min" and a.min or a.max)
  elseif r.kind=="knob_punch" then
    local a=inst.knobs[r.k]
    return schema.format_for(inst.type,self:getter(),a.field,a.punch~=nil and a.punch or a.max)
  elseif r.kind=="action" then
    return r.value or ""
  end
  return ""
end

-- the fields a knob can control: every field of the type the instrument uses
-- CTRL+SHIFT+M (lib/midilearn.lua) on a knob's rows: that knob of the selected track
function clade:learn_target()
  if self.mode~="fields" then
    return nil
  end
  local r=self:rows()[self.row]
  if r==nil or r.k==nil or params.lookup[TP_x.."knob"..r.k]==nil then
    return nil
  end
  return TP_x.."knob"..r.k,"T"..TP_x.." knob "..r.k
end

function clade:knob_choices()
  local choices={"none"}
  local get=self:getter()
  for _,name in ipairs(schema.field_names(self:inst().type)) do
    if not schema.unused(self:inst().type,get,name) then
      table.insert(choices,name)
    end
  end
  return choices
end

function clade:change(r,d,coarse)
  local inst=self:inst()
  if r.kind=="library" then
    self.lib_pick=util.clamp(self.lib_pick+d,1,2)
  elseif r.kind=="type" then
    local idx=1
    for i,t in ipairs(schema.type_order) do
      if t==inst.type then
        idx=i
      end
    end
    idx=util.clamp(idx+d,1,#schema.type_order)
    if schema.type_order[idx]~=inst.type then
      instrument_.set_type(inst,schema.type_order[idx])
      self.timbre=1
      -- drum and oilcan patterns read hex, the rest notes: re-parse the patterns using it
      for _,ptn in pairs(patterns) do
        if ptn.instrument==inst.id then
          ptn:parse_tli()
        end
      end
    end
  elseif r.kind=="field" then
    local f=schema.field(r.field)
    instrument_.set_value(inst,r.field,schema.delta(f,instrument_.value(inst,r.field),d,coarse))
  elseif r.kind=="timbre" then
    self.timbre=util.clamp(self.timbre+d,1,self:timbre_max())
  elseif r.kind=="knob_field" then
    local choices=self:knob_choices()
    local idx=1
    local a=inst.knobs[r.k]
    for i,name in ipairs(choices) do
      if a~=nil and name==a.field then
        idx=i
      end
    end
    idx=util.clamp(idx+d,1,#choices)
    instrument_.set_knob(inst,r.k,idx==1 and {} or schema.knob(choices[idx]))
  elseif r.kind=="knob_min" or r.kind=="knob_max" or r.kind=="knob_punch" then
    local a=instrument_.copy(inst.knobs[r.k])
    local f=schema.field(a.field)
    if r.kind=="knob_min" then
      a.min=schema.delta(f,a.min,d,coarse)
    elseif r.kind=="knob_punch" then
      a.punch=schema.delta(f,a.punch~=nil and a.punch or a.max,d,coarse)
    else
      a.max=schema.delta(f,a.max,d,coarse)
    end
    instrument_.set_knob(inst,r.k,a)
  elseif r.kind=="action" then
    if d>0 and r.fn~=nil then
      r.fn(coarse)
    end
  end
end

-- a sound at random (Schema.random_sound, from Zyxi) for the oilcan timbre shown, or for all of
-- them: its freq, gain and headroom stay, so it keeps its pitch and level. It is played at once;
-- CTRL+Z brings the old one back.
function clade:randomize(all)
  local inst=self:inst()
  if schema.random_sound(inst.type)==nil then
    return false
  end
  local ty=schema.types[inst.type]
  if ty.slots and not schema.is_kit(inst.type,self:getter()) then
    -- an annad or bilun that is not a kit: its one sound
    for id,x in pairs(schema.random_sound(inst.type)) do
      instrument_.set_value(inst,id,x)
    end
    tracks[TP_x]:play_fn_preview_oilcan(inst,0)
    show_message("a sound at random (CTRL+Z: back)")
    return true
  end
  local what=ty.slots and "slot" or "timbre"
  for j=(all and 1 or self.timbre),(all and self:timbre_max() or self.timbre) do
    for id,x in pairs(schema.random_sound(inst.type)) do
      instrument_.set_value(inst,id.."_"..j,x)
    end
  end
  tracks[TP_x]:play_fn_preview_oilcan(inst,self.timbre)
  show_message(all and ("all "..what.."s at random (CTRL+Z: back)") or (what.." "..self.timbre.." at random (CTRL+Z: back)"))
  return true
end

-- how many timbres (oilcan) or slots (an annad or bilun kit) the shown instrument has
function clade:timbre_max()
  return schema.types[self:inst().type].slots and ANNAD_SLOTS or OILCAN_NUM_TIMBERS
end

-- true when the shown instrument has timbres or slots to copy and paste one by one: an oilcan, or an
-- annad or bilun with kit on
function clade:has_parts()
  local inst=self:inst()
  local ty=schema.types[inst.type]
  return ty.timbres==true or (ty.slots==true and schema.is_kit(inst.type,self:getter()))
end

function clade:select_row(d)
  local rows=self:rows()
  self.row=util.clamp(self.row+d,1,#rows)
  if self.row<self.top then
    self.top=self.row
  elseif self.row>self.top+VISIBLE_ROWS-1 then
    self.top=self.row-VISIBLE_ROWS+1
  end
end

function clade:browse(d)
  self.inst_n=util.clamp(self.inst_n+d,1,INSTRUMENT_MAX)
  get_instrument(self.inst_n)
  self.mode="fields"
  self.timbre=1
  self:select_row(0)
end

function clade:assign()
  if self.target==nil then
    show_message("no pattern to assign to")
    return
  end
  local inst=self:inst()
  self.target:set_instrument(inst.id)
  inst.dirty=true
  show_message(string.format("I%s -> P%s",instrument_.hex(inst.id),instrument_.hex(self.target.id)))
end

function clade:toggle_sample()
  if self.mode~="fields" then
    self.mode="fields"
    return
  end
  local inst=self:inst()
  if not schema.types[inst.type].sample then
    show_message("no sample for "..schema.type_name(inst.type))
    return
  end
  local smp=instrument_.sample(inst)
  if smp==nil or not smp.loaded then
    show_message("no sample: CTRL+O loads one")
    return
  end
  self.mode="sample"
end

-- CTRL+I on the Instrument screen: the LFO page, or back from it
function clade:toggle_lfo()
  if self.mode=="lfo" then
    self.mode="fields"
    return
  end
  local inst=self:inst()
  if not lfo_.has_lfos(inst.type) then
    show_message("no LFOs for "..schema.type_name(inst.type))
    return
  end
  self.mode="lfo"
end

-- CTRL+R: the record page (drum, melodic), or back from it. Leaving throws away a take that
-- wasn't saved. A saved take becomes the instrument's sample and the sample view opens.
function clade:toggle_record()
  if self.mode=="record" then
    if recorder.state=="saving" then
      show_message("saving...")
      return
    end
    recorder:close()
    self.mode="fields"
    return
  end
  local inst=self:inst()
  if not schema.types[inst.type].sample then
    show_message("recording is for sample types")
    return
  end
  recorder.on_saved=function(target,path)
    instrument_.load_sample(target,path,nil,true)
    recorder:close()
    self.inst_n=target.id
    self.mode="sample"
    show_message("recorded into I"..instrument_.hex(target.id))
  end
  recorder:open(inst)
  self.mode="record"
end

function clade:open_loader()
  local inst=self:inst()
  if self.mode=="files" or self.mode=="kits" then
    self.mode="fields"
    return
  end
  if inst.type==TYPE_OILCAN then
    self.kits:refresh()
    self.mode="kits"
    return
  end
  if not schema.types[inst.type].sample then
    show_message("samples are for sample types")
    return
  end
  local picker=get_file_picker()
  -- starts: the file is a chain just made (lib/viewselect.lua), and these are its parts' starts in
  -- seconds. A drum gets a cursor at each, so the parts are its slices (16 at most)
  picker.on_load=function(path,starts)
    if starts~=nil and schema.sample_kind(inst.type)=="drum" then
      local cursors={}
      for i=1,math.min(#starts,16) do
        cursors[i]=starts[i]
      end
      instrument_.load_sample(inst,path,json.encode({cursors=cursors}))
    else
      instrument_.load_sample(inst,path,nil,true)
    end
    self.mode="sample"
  end
  self.mode="files"
end

local function typed_char(k)
  if k=="SPACE" then
    return " "
  elseif k=="MINUS" then
    return "-"
  elseif k=="SHIFT+MINUS" then
    return "_"
  elseif k=="DOT" then
    return "."
  elseif #k==1 then
    return string.lower(k)
  elseif k:sub(1,6)=="SHIFT+" and #k==7 then
    return k:sub(7)
  end
  return nil
end

-- the help page (CTRL+H): the keys of the part that is shown
function clade:help_rows()
  local inst=self:inst()
  if self.mode=="sample" then
    local smp=instrument_.sample(inst)
    return help_.sample_rows(smp~=nil and (smp.is_clip and "clip" or smp.is_melodic and "melodic") or "drum"),"HELP sample"
  elseif self.mode=="files" then
    return help_.files_rows(),"HELP files"
  elseif self.mode=="kits" then
    return help_.kits_rows(),"HELP kits"
  elseif self.mode=="library" then
    return help_.instlib_rows(),"HELP library"
  elseif self.mode=="lfo" then
    return help_.lfo_rows(),"HELP lfo"
  elseif self.mode=="record" then
    return help_.record_rows(),"HELP record"
  end
  return help_.instrument_rows(inst),"HELP instrument"
end

-- CTRL+SHIFT+RIGHT: show a new instrument, the lowest free number (never edited, no pattern uses
-- it: mx.synths with defaults). When the shown one is already free, RIGHT takes the next free number
-- above it and LEFT the next below, so presses count up or down (as new patterns do on the Project
-- screen). Not assigned: ENTER does that.
function clade:new_instrument(d)
  local n
  if instrument_.is_free(self.inst_n) then
    n=self.inst_n+d
    while n>=1 and n<=INSTRUMENT_MAX and not instrument_.is_free(n) do
      n=n+d
    end
    if n<1 or n>INSTRUMENT_MAX then
      show_message(d>0 and "no free instrument above" or "no free instrument below")
      return
    end
  else
    n=instrument_.free_number()
    if n==nil then
      show_message("no free instrument")
      return
    end
  end
  self:browse(n-self.inst_n)
  show_message(string.format("new I%s: ENTER assigns",instrument_.hex(n)))
end

-- CTRL+SHIFT+C: copy the shown instrument to the lowest free number and show the copy (not
-- assigned: ENTER does that)
function clade:clone()
  local inst=self:inst()
  local n=instrument_.free_number()
  if n==nil then
    show_message("no free instrument")
    return
  end
  instrument_.clone(inst,n)
  self.inst_n=n
  self.timbre=1
  self:select_row(0)
  show_message(string.format("cloned I%s > I%s",instrument_.hex(inst.id),instrument_.hex(n)))
end

-- CTRL+C / CTRL+V on an oilcan instrument: copy the shown timbre, paste into the shown timbre.
-- The copy can go into another instrument (CTRL+LEFT/RIGHT to it, choose the timbre, CTRL+V).
function clade:copy_paste_timbre(copy)
  local inst=self:inst()
  if not self:has_parts() then
    show_message("copy, paste: oilcan timbres, kit slots")
    return
  end
  local what=schema.types[inst.type].slots and "slot" or "timbre"
  if copy then
    timbre_clipboard={values=instrument_.copy_timbre(inst,self.timbre),type=inst.type,
      from=string.format("I%s %s %d",instrument_.hex(inst.id),what,self.timbre)}
    show_message("copied "..timbre_clipboard.from)
  elseif timbre_clipboard==nil then
    show_message("nothing copied: CTRL+C")
  elseif timbre_clipboard.type~=inst.type then
    show_message("copied from another type") -- an oilcan timbre does not fit an annad slot
  else
    instrument_.paste_timbre(inst,self.timbre,timbre_clipboard.values)
    show_message("pasted to "..what.." "..self.timbre)
  end
end

-- what a key changes of the instrument is a step of its undo (lib/instundo.lua)
function clade:undoable()
  return self.mode=="fields" or self.mode=="lfo" or self.mode=="kits" or self.mode=="library"
end

-- where the cursor is, for the undo's runs of one key on one row; typing the name is one run
function clade:undo_place(k)
  if self.mode=="lfo" then
    return k,"lfo"..self.lfo.slot..":"..self.lfo.row
  elseif self.mode=="fields" and self.row==2 and k~="LEFT" and k~="RIGHT" then
    return "type","name"
  end
  return k,self.mode..self.row
end

function clade:wrapped(k,fn)
  if not self:undoable() then
    fn()
    return
  end
  local n=self.inst_n
  local key,row=self:undo_place(k)
  instundo_.wrap(n,key,row,fn,function() return self.inst_n==n end)
end

function clade:keyboard(k,v)
  if (self.mode=="fields" or self.mode=="lfo") and (k=="CTRL+Z" or k=="CTRL+Y" or k=="CTRL+SHIFT+Z") then
    if v>0 and instundo_.step(self.inst_n,k=="CTRL+Z" and -1 or 1) then
      self.timbre=util.clamp(self.timbre,1,self:timbre_max())
      self:select_row(0)
    end
    return
  end
  if v==0 then
    self:keyboard_inner(k,v)
    return
  end
  self:wrapped(k,function() self:keyboard_inner(k,v) end)
end

function clade:keyboard_inner(k,v)
  local inst=self:inst()
  if (k=="ALT+CTRL+C" or k=="ALT+CTRL+V") and (self.mode=="fields" or self.mode=="lfo") then
    if v==1 then
      self:copy_paste_whole(k=="ALT+CTRL+C")
    end
    return
  end
  if k=="CTRL+SHIFT+C" then
    -- on the fields and the LFO page only
    if v==1 and (self.mode=="fields" or self.mode=="lfo") then
      self:clone()
    end
    return
  end
  if k=="CTRL+R" and self.mode=="fields" and schema.random_sound(inst.type)~=nil then
    if v==1 then
      self:randomize(false) -- oilcan has no sample to record: a sound at random
    end
    return
  end
  if k=="CTRL+R" then
    if v==1 and (self.mode~="files" and self.mode~="kits" and self.mode~="library") then
      self:toggle_record()
    end
    return
  end
  if self.mode=="record" then
    recorder:keyboard(k,v)
    return
  end
  if self.mode=="lfo" and k~="CTRL+M" then
    if not lfo_.has_lfos(inst.type) then
      self.mode="fields"
      return
    end
    self.lfo:keyboard(inst,k,v)
    return
  end
  if self.mode=="library" then
    if k=="ESC" then
      if v==1 then
        self.mode="fields"
      end
    elseif self.lib:keyboard(inst,k,v) then
      self.mode="fields" -- loaded
    end
    return
  end
  if k=="TAB" then
    if v==1 then
      self:toggle_sample()
    end
    return
  elseif k=="CTRL+O" then
    if v==1 then
      self:open_loader()
    end
    return
  elseif k=="CTRL+M" then
    if v==1 then
      params:set(TP_x.."mute",1-params:get(TP_x.."mute"))
      show_message((params:get(TP_x.."mute")==1 and "muted" or "unmuted").." track "..TP_x)
    end
    return
  end
  if self.mode=="sample" then
    local smp=instrument_.sample(inst)
    if smp~=nil then
      smp:keyboard(k,v)
    end
    return
  elseif self.mode=="files" then
    get_file_picker():keyboard(k,v)
    return
  elseif self.mode=="kits" then
    self.kits:keyboard(inst,k,v)
    return
  end
  if v==0 then
    return
  end
  local rows=self:rows()
  local r=rows[self.row] or rows[1]
  if k=="ENTER" and r.kind=="library" then
    if v==1 then
      self:library()
    end
  elseif k=="ENTER" then
    if v==1 then
      self:assign()
    end
  elseif k=="CTRL+SHIFT+RIGHT" or k=="CTRL+SHIFT+LEFT" then
    if v==1 then
      self:new_instrument(k=="CTRL+SHIFT+RIGHT" and 1 or -1)
    end
  elseif k=="CTRL+LEFT" then
    self:browse(-1)
  elseif k=="CTRL+RIGHT" then
    self:browse(1)
  elseif k=="CTRL+C" or k=="CTRL+V" then
    if v==1 then
      if self:has_parts() then
        self:copy_paste_timbre(k=="CTRL+C")
      else
        self:copy_paste_whole(k=="CTRL+C") -- no timbres: the whole instrument
      end
    end
  elseif k=="UP" then
    self:select_row(-1)
  elseif k=="DOWN" then
    self:select_row(1)
  elseif k=="PAGEUP" or k=="PAGEDOWN" then
    if v==1 then
      for i=1,PAGE_ROWS do self:select_row(k=="PAGEUP" and -1 or 1) end
    end
  elseif k=="LEFT" then
    self:change(r,-1,false)
  elseif k=="RIGHT" then
    self:change(r,1,false)
  elseif k=="SHIFT+LEFT" then
    self:change(r,-1,true)
  elseif k=="SHIFT+RIGHT" then
    self:change(r,1,true)
  elseif r.kind~="name" and (k=="SHIFT+EQUAL" or k=="KPPLUS") then
    self:change(r,1,false) -- "+" adds one step
  elseif r.kind~="name" and (k=="SHIFT+MINUS" or k=="KPMINUS") then
    self:change(r,-1,false) -- "_" takes one step off (on the name row it types "_")
  elseif r.kind=="name" then
    if k=="BACKSPACE" then
      inst.name=inst.name:sub(1,-2)
      inst.dirty=true
    else
      local c=typed_char(k)
      if c~=nil and #inst.name<NAME_MAX then
        inst.name=inst.name..c
        inst.dirty=true
      end
    end
  end
end

function clade:enc(k,d)
  self:wrapped("enc"..k,function() self:enc_inner(k,d) end)
end

function clade:key(k,z)
  self:wrapped("key"..k,function() self:key_inner(k,z) end)
end

function clade:enc_inner(k,d)
  local inst=self:inst()
  if self.mode=="record" then
    recorder:enc(k,d)
    return
  end
  if self.mode=="sample" then
    local smp=instrument_.sample(inst)
    if smp~=nil then
      smp:enc(k,d)
    end
    return
  elseif self.mode=="files" then
    get_file_picker():enc(k,d)
    return
  elseif self.mode=="kits" then
    self.kits:enc(inst,k,d)
    return
  elseif self.mode=="library" then
    self.lib:enc(inst,k,d)
    return
  elseif self.mode=="lfo" then
    self.lfo:enc(inst,k,d)
    return
  end
  if k==2 then
    self:select_row(d>0 and 1 or -1)
  elseif k==3 then
    local rows=self:rows()
    self:change(rows[self.row] or rows[1],d>0 and 1 or -1,false)
  end
end

function clade:key_inner(k,z)
  local inst=self:inst()
  if self.mode=="sample" then
    local smp=instrument_.sample(inst)
    if smp~=nil then
      smp:key(k,z)
    end
  elseif self.mode=="files" then
    get_file_picker():key(k,z)
  elseif self.mode=="kits" then
    if k==2 and z==1 then
      self.mode="fields"
    else
      self.kits:key(inst,k,z)
    end
  elseif self.mode=="library" then
    if k==2 and z==1 then
      self.mode="fields"
    elseif k==3 and z==1 and self.lib:load(inst) then
      self.mode="fields"
    end
  elseif self.mode=="fields" and k==3 and z==1 then
    local rows=self:rows()
    if (rows[self.row] or {}).kind=="library" then
      self:library() -- K3 on the library row: save or load, like ENTER
    end
  end
end

function clade:redraw()
  local inst=self:inst()
  if self.mode=="record" then
    recorder:redraw(instruments[recorder.inst_id] or inst)
    return
  end
  if self.mode=="sample" then
    local smp=instrument_.sample(inst)
    if smp~=nil and smp.loaded then
      shown_sample=smp
      if smp.is_clip then
        shown_clip=smp -- its listen loop stops when this screen is left (redraw in zyxdrasil.lua)
      end
      smp:redraw()
      return
    end
    self.mode="fields"
  elseif self.mode=="files" then
    get_file_picker():redraw()
    return
  elseif self.mode=="kits" then
    if inst.type==TYPE_OILCAN then
      self.kits:redraw(inst)
      return
    end
    self.mode="fields"
  elseif self.mode=="lfo" then
    if lfo_.has_lfos(inst.type) then
      self.lfo:redraw(inst)
      return
    end
    self.mode="fields"
  elseif self.mode=="library" then
    self.lib:redraw(inst)
    return
  end

  -- header: number and name, then which pattern uses it
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  local title="I"..instrument_.hex(inst.id)
  if inst.name~="" then
    title=title.." "..inst.name
  end
  local right="not assigned"
  if self:assigned() then
    right=string.format("[P %s, x%d]",instrument_.hex(self.target.id),instrument_.users(inst.id))
  elseif instrument_.users(inst.id)>0 then
    right=string.format("%d pat",instrument_.users(inst.id)) -- in use on other patterns
  end
  screen.text(look.left(1,title,right))
  screen.move(127,6)
  screen.text_right(right)

  local rows=self:rows()
  if self.row>#rows then
    self.row=#rows
  end
  if self.top>self.row then
    self.top=self.row
  end
  for i=self.top,math.min(#rows,self.top+VISIBLE_ROWS-1) do
    local r=rows[i]
    local y=8*(i-self.top+1)+7
    local selected=i==self.row
    if selected then
      screen.level(look.row_bg)
      screen.rect(0,y-6,128,8)
      screen.fill()
    end
    screen.level(selected and look.selected or look.text)
    screen.move(2,y)
    local label=self:row_label(r)
    screen.text(label)
    if r.kind=="library" then
      self:draw_library(y,selected)
      goto next_row
    end
    screen.move(127,y)
    local value=self:row_value(r)
    local sounding=self:row_sounding(r)
    if sounding~=nil then
      value=self:fit(label,value,sounding)
    end
    if r.kind=="name" and selected and math.floor(clock.get_beats()*2)%2==0 then
      value=(inst.name)..""..(#inst.name<NAME_MAX and "_" or "")
    end
    screen.text_right(look.value(2,label,value))
    ::next_row::
  end
end

-- the library row: two small fields, save and load. The picked one is a chip in the header's colours
-- while the row is selected; the other is plain text
function clade:draw_library(y,selected)
  local inst=self:inst()
  local fields={{x=78,w=24,text=self.lib:save_waiting(inst) and "again?" or "save"},{x=104,w=24,text="load"}}
  for i,f in ipairs(fields) do
    if selected and self.lib_pick==i then
      screen.level(look.bar)
      screen.rect(f.x,y-6,f.w,8)
      screen.fill()
      screen.level(look.bar_text)
    else
      screen.level(selected and look.text or look.label)
    end
    screen.move(f.x+f.w/2,y)
    screen.text_center(f.text)
  end
end

-- ENTER (K3) on the library row: save the shown instrument, or open the list to load one
function clade:library()
  local inst=self:inst()
  if self.lib_pick==1 then
    if self.lib:save(inst)=="name" then
      self.row=2 -- the name row
    end
  else
    self.lib:refresh()
    self.mode="library"
  end
end

return clade
