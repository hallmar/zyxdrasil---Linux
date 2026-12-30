-- undo for an instrument (from Zyxi's lua/instundo.lua): CTRL+Z on the Instrument screen and its LFO
-- page takes back what a key or encoder changed (a row's value, the type, the name, a knob's field,
-- range or punch, a paste, an oilcan kit or a library instrument loaded, an LFO's setting); CTRL+Y or
-- CTRL+SHIFT+Z brings it again. Each instrument has its own steps; a held key, or a run of the same
-- key on one row, is one step. Not kept with the project, and gone when another project loads.
-- Not undone: which sample file is loaded. The sample's cursors have steps of their own (lib/sample.lua).
local U={}

U.MAX=32
U.RUN=1.0 -- seconds within which the same key on the same row adds to the step before
local of={} -- number -> {past={},future={},key=,row=,time=}

function U.reset()
  of={}
end

-- a value as text, the same for the same settings
local function written(v)
  if type(v)~="table" then
    return tostring(v)
  end
  local keys={}
  for k in pairs(v) do
    keys[#keys+1]=k
  end
  table.sort(keys,function(a,b) return tostring(a)<tostring(b) end)
  local out={}
  for _,k in ipairs(keys) do
    out[#out+1]=tostring(k).."="..written(v[k])
  end
  return "{"..table.concat(out,",").."}"
end

local function steps(n)
  of[n]=of[n] or {past={},future={}}
  return of[n]
end

-- d -1: undo, 1: redo. True when a step was taken.
function U.step(n,d)
  local h=steps(n)
  local from,to=d<0 and h.past or h.future,d<0 and h.future or h.past
  local inst=instruments[n]
  if inst==nil or #from==0 then
    show_message(d<0 and "nothing to undo" or "nothing to redo")
    return false
  end
  to[#to+1]=instrument_.snapshot(inst)
  instrument_.restore(inst,table.remove(from))
  h.key=nil
  show_message(string.format("%s: %d to undo, %d to redo",d<0 and "undo" or "redo",#h.past,#h.future))
  return true
end

-- runs what may change instrument n and keeps what it was before as a step. key and row: what was
-- pressed and where, for the run. still(): false when fn went to another instrument (no step then).
function U.wrap(n,key,row,fn,still)
  local was=instruments[n]
  if was==nil then
    fn()
    return
  end
  local before=instrument_.snapshot(was)
  local text=written(before)
  fn()
  local now=instruments[n]
  if (still~=nil and not still()) or now==nil or written(instrument_.snapshot(now))==text then
    return
  end
  local h=steps(n)
  local t=util.time()
  local run=h.key==key and h.row==row and t-(h.time or 0)<U.RUN
  if not run then
    h.past[#h.past+1]=before
    if #h.past>U.MAX then
      table.remove(h.past,1)
    end
  end
  h.future={}
  h.key,h.row,h.time=key,row,t
end

return U
