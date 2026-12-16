-- merging: the songs of another project, or a zxcvbn PSET, into the open project (Project settings >
-- merge), to put several songs together for a live set.
--
-- A merge brings a block: the source's rows from its first filled slot to its last, all 8 tracks
-- (empty rows inside it too, so its islands stay as they were). A zxcvbn PSET is a block of one
-- row: its tracks 1-8, one pattern each (tracks 9 and 10 are left out).
--   comes along   the block's patterns and the instruments they use, with new numbers (the lowest
--                 free ones, in their old order; pattern.is_free, Instrument.is_free), follow-action
--                 jump rows moved with the block, and the block's row names. Two songs that use
--                 identical instruments each keep their own copy.
--   stays         every setting: params (tempo, launch quantize, swing, mixer, FX, MIDI maps) and
--                 the track settings (volume, transpose, scale, mute groups, repeats).
--   samples       stay where they are: instruments keep the sample's full path (a bundle of the
--                 live set collects them, wherever they are).
-- The block is placed on the Project screen (Project:start_placing): its rows must be empty on all
-- 8 tracks, with an empty row (or the end of the grid) above and below, so songs never run into
-- each other's islands. Nothing changes until it is placed; it isn't saved until the project is.
local Merge={}

local ROWS=255

local function hex(n)
  return string.format("%02X",n)
end

local function slot_taken(t,r)
  return track_patterns[t]~=nil and (track_patterns[t][r] or 0)~=0
end

local function row_empty(r)
  for t=1,8 do
    if slot_taken(t,r) then
      return false
    end
  end
  return true
end

-- the block from a saved project's data (doc.data, with patterns and instruments read in)
local function block_from_data(data,name)
  local by_id={}
  for _,p in ipairs(data.patterns or {}) do
    if tonumber(p.id)~=nil then
      by_id[math.floor(p.id)]=p
    end
  end
  local insts={}
  for _,d in ipairs(data.instruments or {}) do
    if tonumber(d.id)~=nil then
      insts[math.floor(d.id)]=d
    end
  end
  -- the filled slots: a slot whose pattern wasn't saved counts as empty
  local first,last=nil,nil
  local tp=type(data.track_patterns)=="table" and data.track_patterns or {}
  for t=1,8 do
    local col=type(tp[t])=="table" and tp[t] or {}
    for r=1,ROWS do
      local n=tonumber(col[r]) or 0
      if n~=0 and by_id[n]~=nil then
        first=first==nil and r or math.min(first,r)
        last=last==nil and r or math.max(last,r)
      end
    end
  end
  if first==nil then
    return nil,name.." has no patterns in slots"
  end
  local block={name=name,first=first,height=last-first+1,slots={},patterns={},instruments={},row_names={}}
  for t=1,8 do
    local col=type(tp[t])=="table" and tp[t] or {}
    for r=first,last do
      local n=tonumber(col[r]) or 0
      if n~=0 and by_id[n]~=nil then
        local br=r-first+1
        block.slots[br]=block.slots[br] or {}
        block.slots[br][t]=n
        block.patterns[n]=by_id[n]
        local i=tonumber(by_id[n].instrument) or 0
        if i>0 and insts[i]~=nil then
          block.instruments[i]=insts[i]
        end
      end
    end
  end
  for k,v in pairs(type(data.row_names)=="table" and data.row_names or {}) do
    local r=tonumber(k)
    if r~=nil and r>=first and r<=last and type(v)=="string" and v~="" then
      block.row_names[r-first+1]=v:sub(1,ROW_NAME_MAX)
    end
  end
  return block
end

-- a saved project as a block. Returns the block, or nil and why.
function Merge.from_project(name)
  local doc,why=projectfile_.read(name)
  if doc==nil then
    return nil,why
  end
  return block_from_data(doc.data,name)
end

-- zxcvbn PSETs --------------------------------------------------------------------------------
-- A zxcvbn PSET is data/zxcvbn/zxcvbn-NN.pset (its params, one "id": value a line; the first line
-- "-- name") and zxcvbn-NN.pset.json next to it ({tracks={...}}: each track a JSON string of
-- {states={<text editor>,<sample>}}). Each zxcvbn track has one clade (NNtrack_type) and its
-- settings as NN<field> params, mostly under the names zyxdrasil's instrument fields have. Its
-- text keeps zxcvbn's words, except "pattern <name>", which is "phrase <name>" here.

function Merge.zxcvbn_folder()
  return _path.data.."zxcvbn/"
end

-- zxcvbn's clade list (v3.0.2; earlier versions had other orders). zyxdrasil's TYPE_ numbers are the
-- same, except the clades it dropped: dx7 -> einradda and wsyn -> thrir (default settings, only the
-- volume carries over), jf -> crow's "jf" outputs (Instrument.loads), softcut: left out.
local ZXCVBN_SOFTCUT=8
local ZXCVBN_ONLY_VOLUME={[TYPE_EINRADDA]=true,[TYPE_THRIR]=true}
-- zyxdrasil field -> zxcvbn param, where the names differ
local ZXCVBN_NAMES={volume="db",glide="crow_slew"}
-- fields that point at things of the norns it was saved on
local ZXCVBN_SKIP={midi_dev=true}

-- the PSETs there are: {file=, number=, name=}, by number. Only those with their .json.
function Merge.zxcvbn_list()
  local list={}
  local dir=Merge.zxcvbn_folder()
  for _,entry in ipairs(util.scandir(dir) or {}) do
    local nn=entry:match("^zxcvbn%-(%d+)%.pset$")
    if nn~=nil and util.file_exists(dir..entry..".json") then
      local name=""
      local f=io.open(dir..entry,"rb")
      if f~=nil then
        local line=f:read("*l") or ""
        f:close()
        if line:sub(1,2)=="--" then
          name=line:sub(4)
        end
      end
      table.insert(list,{file=dir..entry,number=tonumber(nn),name=name})
    end
  end
  table.sort(list,function(a,b) return a.number<b.number end)
  return list
end

-- the params of a .pset file, as norns reads them (core/paramset.lua): id -> number or text
function Merge.read_pset(path)
  local f=io.open(path,"rb")
  if f==nil then
    return nil
  end
  local values={}
  for line in f:lines() do
    if line:sub(1,2)~="--" then
      local id,value=line:match('^(".-")%s*:%s*(.*)$')
      if id~=nil then
        id=id:gsub('^"',''):gsub('"$',''):gsub('\\"','"')
        if values[id]==nil then
          values[id]=tonumber(value) or value
        end
      end
    end
  end
  f:close()
  return values
end

local function decode(s)
  if type(s)~="string" then
    return nil
  end
  local ok,d=pcall(json.decode,s)
  if ok and type(d)=="table" then
    return d
  end
end

-- zxcvbn's text in zyxdrasil's words: a section starts with "pattern <name>" there and
-- "phrase <name>" here (the line on its own, as TLI reads it)
function Merge.zxcvbn_text(text)
  local lines={}
  for line in (text.."\n"):gmatch("(.-)\n") do
    local words={}
    for w in line:gmatch("%S+") do
      table.insert(words,w)
    end
    if #words==2 and words[1]=="pattern" then
      line=line:gsub("pattern","phrase",1)
    end
    table.insert(lines,line)
  end
  return table.concat(lines,"\n")
end

-- one zxcvbn track's instrument (as Instrument.dumps writes it), or nil for a softcut track
local function zxcvbn_instrument(P,i,n,sample_state)
  local zt=tonumber(P[i.."track_type"]) or 1
  if zt==ZXCVBN_SOFTCUT then
    return nil
  end
  local t=zt
  if schema.types[t]==nil and t~=TYPE_JF then
    t=TYPE_MXSYNTHS
  end
  local values={}
  local fields=t==TYPE_JF and {"volume"} or schema.types[t].fields
  for _,field in ipairs(fields) do
    if not ZXCVBN_SKIP[field] and (field=="volume" or not ZXCVBN_ONLY_VOLUME[t]) then
      local v=tonumber(P[i..(ZXCVBN_NAMES[field] or field)])
      local f=schema.field(field)
      if v~=nil and f~=nil then
        values[field]=schema.clamp(f,v)
      end
    end
  end
  if t==TYPE_OILCAN then
    for j=1,OILCAN_NUM_TIMBERS do
      for _,f in ipairs(schema.oilcan_fields) do
        local v=tonumber(P[i..f.id.."_"..j])
        if v~=nil then
          values[f.id.."_"..j]=util.clamp(v,f.min,f.max)
        end
      end
    end
  end
  local d={id=n,name="",type=t,values=values}
  local file=P[i.."sample_file"]
  if t~=TYPE_JF and schema.types[t].sample and type(file)=="string" and file:match("%.%w+$") then
    d.sample={file=file,state=sample_state~="{}" and sample_state or nil}
  end
  return d
end

-- a zxcvbn PSET (its .pset file) as a block of one row. Returns the block, or nil and why.
function Merge.from_zxcvbn(path)
  local P=Merge.read_pset(path)
  if P==nil then
    return nil,"could not read the PSET"
  end
  local f=io.open(path..".json","rb")
  local doc=nil
  if f~=nil then
    doc=decode(f:read("*a"))
    f:close()
  end
  if doc==nil or type(doc.tracks)~="table" then
    return nil,"could not read the PSET's tracks"
  end
  local name=path:match("([^/]*)%.pset$") or "zxcvbn"
  local block={name=name,first=1,height=1,slots={[1]={}},patterns={},instruments={},row_names={},skipped=0}
  for i=1,8 do
    local tr=decode(doc.tracks[i])
    local states=tr~=nil and type(tr.states)=="table" and tr.states or {}
    local vt=decode(states[1])
    local text=vt~=nil and type(vt.text)=="string" and vt.text or ""
    if not text:match("^%s*$") then
      local inst=zxcvbn_instrument(P,i,i,type(states[2])=="string" and states[2] or nil)
      if inst==nil then
        block.skipped=block.skipped+1
      else
        block.instruments[i]=inst
        block.patterns[i]={id=i,vterm=json.encode({text=Merge.zxcvbn_text(text)}),instrument=i}
        block.slots[1][i]=i
      end
    end
  end
  if next(block.patterns)==nil then
    return nil,"no tracks with patterns"
  end
  -- the PSET's name on the row
  local f2=io.open(path,"rb")
  if f2~=nil then
    local line=f2:read("*l") or ""
    f2:close()
    if line:sub(1,2)=="--" and line:sub(4)~="" then
      block.row_names[1]=line:sub(4,3+ROW_NAME_MAX)
    end
  end
  return block
end

-- numbers and placing ---------------------------------------------------------------------------

local function sorted_keys(t)
  local list={}
  for k,_ in pairs(t) do
    table.insert(list,k)
  end
  table.sort(list)
  return list
end

-- the new numbers: {patterns={[old]=new}, instruments={[old]=new}}, or nil and why (nothing free enough)
function Merge.plan(block)
  local plan={patterns={},instruments={}}
  local olds=sorted_keys(block.patterns)
  local n=0
  for _,old in ipairs(olds) do
    repeat
      n=n+1
    until n>255 or pattern_.is_free(n)
    if n>255 then
      return nil,string.format("needs %d free patterns",#olds)
    end
    plan.patterns[old]=n
  end
  olds=sorted_keys(block.instruments)
  n=0
  for _,old in ipairs(olds) do
    repeat
      n=n+1
    until n>INSTRUMENT_MAX or instrument_.is_free(n)
    if n>INSTRUMENT_MAX then
      return nil,string.format("needs %d free instruments",#olds)
    end
    plan.instruments[old]=n
  end
  return plan
end

-- can the block go at row (its first row there)? Its rows empty on all 8 tracks, and the rows
-- just above and below too, where there are any.
function Merge.fits(block,row)
  if row<1 or row+block.height-1>ROWS then
    return false
  end
  for r=math.max(1,row-1),math.min(ROWS,row+block.height) do
    if not row_empty(r) then
      return false
    end
  end
  return true
end

-- the next row the block fits at, from row on in direction d (1 down, -1 up); nil if none
function Merge.next_fit(block,row,d)
  local r=row
  while r>=1 and r<=ROWS-block.height+1 do
    if Merge.fits(block,r) then
      return r
    end
    r=r+d
  end
end

-- where placing starts: the first row it fits at from row down, else from the top
function Merge.first_fit(block,row)
  return Merge.next_fit(block,math.max(1,row),1) or Merge.next_fit(block,1,1)
end

-- put the block in at row. Returns true and what came in ({patterns=, instruments=, first=, last=,
-- samples= a note about missing samples, found or not}), or false and why.
function Merge.apply(block,row)
  if not Merge.fits(block,row) then
    return false,"needs empty rows"
  end
  local plan,why=Merge.plan(block)
  if plan==nil then
    return false,why
  end
  -- instruments first, then the slots, then the patterns: a pattern's text is parsed as it loads,
  -- and that needs its instrument (drum and oilcan read hex)
  local new_insts={}
  for old,new in pairs(plan.instruments) do
    local d=instrument_.copy(block.instruments[old])
    d.id=new
    local inst=instrument_.loads(d)
    if inst~=nil then
      table.insert(new_insts,inst)
    end
  end
  for br,cols in pairs(block.slots) do
    for t,old in pairs(cols) do
      track_patterns[t][row+br-1]=plan.patterns[old]
    end
  end
  local shift=row-block.first
  for old,new in pairs(plan.patterns) do
    local p=instrument_.copy(block.patterns[old])
    p.id=new
    p.instrument=plan.instruments[tonumber(p.instrument) or 0] or 0
    if type(p.follow)=="table" then
      for _,k in ipairs({"a_row","b_row"}) do
        if tonumber(p.follow[k])~=nil then
          p.follow[k]=util.clamp(math.floor(p.follow[k])+shift,1,ROWS)
        end
      end
    end
    projectfile_.pattern_load(p)
  end
  for br,name in pairs(block.row_names) do
    row_names[row+br-1]=name
  end
  -- missing samples looked for by name, then the samples load now, not at their first note
  local found,left=instrument_.find_missing(new_insts)
  for _,inst in ipairs(new_insts) do
    instrument_.sample(inst)
  end
  local np,ni=0,0
  for _ in pairs(plan.patterns) do np=np+1 end
  for _ in pairs(plan.instruments) do ni=ni+1 end
  return true,{patterns=np,instruments=ni,first=hex(row),last=hex(row+block.height-1),
    samples=instrument_.samples_text(found,left)}
end

return Merge
