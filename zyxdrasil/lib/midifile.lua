-- reads a standard MIDI file (.mid, format 0 or 1) and writes part of it as pattern text (TLI).
-- Plain Lua, no norns calls: the MIDI import screen (lib/midiimport.lua) uses it.
--
-- The text has one line per beat (p24: a quarter note; p12, an eighth, for bars like 7/8), split into
-- steps of the chosen grid, and a blank line between bars. Notes snap to the nearest step; a note's
-- length is written with - holds and . rests. Notes that start on the same step are one element
-- (c4e4g4); a note that rings past the next one gets h<pulses> so it isn't cut. Drum patterns take notes
-- 36-51 as slices 0-f, oilcan 36-42 as timbres 0-6, one hit and then rests. Tempo changes, bends and
-- CCs are left out: the pattern plays at the project's tempo.
local MidiFile={}

-- grid: steps per quarter note
MidiFile.GRIDS={
  {name="1/8",spq=2},
  {name="1/16",spq=4},
  {name="1/16T",spq=6},
  {name="1/32",spq=8},
}
MidiFile.DEFAULT_GRID=2
MidiFile.MAX_BARS=64
MidiFile.HEX_FIRST_NOTE=36 -- the first pad of a 16-pad drum layout (C1 in most DAWs)

local NOTE_NAMES={"c","c#","d","d#","e","f","f#","g","g#","a","a#","b"}
local HEX="0123456789abcdef"

-- parsing ---------------------------------------------------------------------

local function parse_(data)
  if data:sub(1,4)~="MThd" then
    error("not a MIDI file",0)
  end
  local function u32(p)
    local a,b,c,d=data:byte(p,p+3)
    return ((a*256+b)*256+c)*256+d
  end
  local function u16(p)
    local a,b=data:byte(p,p+1)
    return a*256+b
  end
  local hlen=u32(5)
  local song={format=u16(9),division=u16(13),tracks={},timesig=nil}
  local ntrks=u16(11)
  if song.division>=0x8000 then
    error("SMPTE timing not supported",0)
  end
  if song.division==0 then
    error("bad MIDI header",0)
  end
  local pos=9+hlen
  while pos+7<=#data and #song.tracks<ntrks do
    local id=data:sub(pos,pos+3)
    local len=u32(pos+4)
    local p=pos+8
    local stop=math.min(p+len,#data+1)
    pos=pos+8+len
    if id=="MTrk" then
      local tr={name=nil,notes={}}
      local tick=0
      local status=nil
      local open={} -- [channel*128+note] = list of {tick,velocity}, oldest first
      local function byte()
        local b=data:byte(p)
        if b==nil or p>=stop then
          error("MIDI file cut short",0)
        end
        p=p+1
        return b
      end
      local function varlen()
        local v=0
        for _=1,4 do
          local b=byte()
          v=v*128+b%128
          if b<128 then
            return v
          end
        end
        return v
      end
      local function note_off(ch,note,at)
        local list=open[ch*128+note]
        if list~=nil and #list>0 then
          local on=table.remove(list,1)
          table.insert(tr.notes,{on=on[1],off=math.max(at,on[1]),note=note,vel=on[2],ch=ch})
        end
      end
      while p<stop do
        tick=tick+varlen()
        if p>=stop then
          break
        end
        local b=data:byte(p)
        if b>=0x80 then
          status=b
          p=p+1
        elseif status==nil then
          error("bad MIDI data",0)
        end
        if status==0xFF then -- meta
          local typ=byte()
          local l=varlen()
          local body=data:sub(p,p+l-1)
          p=p+l
          if typ==0x03 and tr.name==nil then
            tr.name=body
          elseif typ==0x58 and song.timesig==nil and #body>=2 then
            song.timesig={body:byte(1),math.floor(2^body:byte(2)+0.5)}
          elseif typ==0x2F then
            break
          end
          status=nil -- meta and sysex end running status
        elseif status==0xF0 or status==0xF7 then
          p=p+varlen()
          status=nil
        elseif status>=0xF0 then
          error("bad MIDI data",0)
        else
          local kind=math.floor(status/16)
          local ch=status%16
          local d1=byte()
          local d2=(kind==0xC or kind==0xD) and 0 or byte()
          if kind==0x9 and d2>0 then
            local key=ch*128+d1
            open[key]=open[key] or {}
            table.insert(open[key],{tick,d2})
          elseif kind==0x8 or kind==0x9 then
            note_off(ch,d1,tick)
          end
        end
      end
      -- notes never let go end with the track
      for key,list in pairs(open) do
        for _=1,#list do
          note_off(math.floor(key/128),key%128,tick)
        end
      end
      table.sort(tr.notes,function(a,b)
        if a.on~=b.on then
          return a.on<b.on
        end
        return a.note<b.note
      end)
      table.insert(song.tracks,tr)
    end
  end
  return song
end

-- the song from a file's bytes, or nil and why not
function MidiFile.parse(data)
  local ok,res=pcall(parse_,data or "")
  if not ok then
    return nil,tostring(res)
  end
  return res
end

-- writing ---------------------------------------------------------------------

local function be(n,bytes)
  local out={}
  for i=bytes,1,-1 do
    out[i]=string.char(n%256)
    n=math.floor(n/256)
  end
  return table.concat(out)
end

-- a variable-length quantity, as MIDI files write times
local function vlq(n)
  local out=string.char(n%128)
  n=math.floor(n/128)
  while n>0 do
    out=string.char(128+n%128)..out
    n=math.floor(n/128)
  end
  return out
end

-- at one time: notes end, then programs and controllers, then notes start
local ORDER={note_off=1,cc=2,pc=3,bend=3,pressure=3,note_on=4}

-- a song as the bytes of a format 0 MIDI file. song: ppq (ticks a quarter note), tempo (bpm),
-- length (ticks: where the track ends), events {t (ticks), kind, a, b, ch (1-16)}. kind: "note_on"
-- (a note, b velocity), "note_off" (a note), "cc" (a number, b value), "pc" (a program, from 0),
-- "bend" (a 0-16383, 8192 none), "pressure" (a 0-127)
function MidiFile.encode(song)
  local evs={}
  for i,e in ipairs(song.events or {}) do
    evs[i]={t=math.max(0,math.floor(e.t+0.5)),kind=e.kind,a=e.a,b=e.b,ch=e.ch,i=i}
  end
  table.sort(evs,function(x,y)
    if x.t~=y.t then
      return x.t<y.t
    end
    if ORDER[x.kind]~=ORDER[y.kind] then
      return ORDER[x.kind]<ORDER[y.kind]
    end
    return x.i<y.i
  end)
  local function b7(x)
    return string.char(math.max(0,math.min(127,math.floor((x or 0)+0.5))))
  end
  local out={vlq(0),"\255\81\3",be(math.floor(60000000/math.max(song.tempo or 120,1)+0.5),3)}
  local now=0
  for _,e in ipairs(evs) do
    local ch=math.max(1,math.min(16,math.floor(e.ch or 1)))-1
    local body
    if e.kind=="note_on" then
      body=string.char(0x90+ch)..b7(e.a)..b7(math.max(1,e.b or 100))
    elseif e.kind=="note_off" then
      body=string.char(0x80+ch)..b7(e.a)..b7(0)
    elseif e.kind=="cc" then
      body=string.char(0xB0+ch)..b7(e.a)..b7(e.b)
    elseif e.kind=="pc" then
      body=string.char(0xC0+ch)..b7(e.a)
    elseif e.kind=="pressure" then
      body=string.char(0xD0+ch)..b7(e.a)
    elseif e.kind=="bend" then
      local x=math.max(0,math.min(16383,math.floor((e.a or 8192)+0.5)))
      body=string.char(0xE0+ch)..string.char(x%128)..string.char(math.floor(x/128))
    end
    if body~=nil then
      table.insert(out,vlq(e.t-now)..body)
      now=e.t
    end
  end
  local last=math.max(now,math.floor((song.length or now)+0.5))
  table.insert(out,vlq(last-now).."\255\47\0")
  local track=table.concat(out)
  return "MThd"..be(6,4)..be(0,2)..be(1,2)..be(song.ppq or 96,2).."MTrk"..be(#track,4)..track
end

-- true, or false and why not
function MidiFile.write(path,song)
  local f=io.open(path,"wb")
  if f==nil then
    return false,"can't write the file"
  end
  f:write(MidiFile.encode(song))
  f:close()
  return true
end

-- the song from a file, or nil and why not
function MidiFile.read(path)
  local f=io.open(path,"rb")
  if f==nil then
    return nil,"can't open file"
  end
  local data=f:read("*a")
  f:close()
  return MidiFile.parse(data)
end

-- what can be imported: each track with notes (split by channel when it has several), then "all"
-- when there is more than one. {name,notes (count),track,channel,all}
function MidiFile.sources(song)
  local list={}
  local total=0
  for ti,tr in ipairs(song.tracks) do
    local count={}
    local chans={}
    for _,n in ipairs(tr.notes) do
      if count[n.ch]==nil then
        count[n.ch]=0
        table.insert(chans,n.ch)
      end
      count[n.ch]=count[n.ch]+1
    end
    table.sort(chans)
    local name=(tr.name or ""):gsub("[%c]",""):gsub("^%s+",""):gsub("%s+$","")
    for _,ch in ipairs(chans) do
      table.insert(list,{name=name,track=ti,channel=#chans>1 and ch or nil,ch=ch,notes=count[ch]})
      total=total+count[ch]
    end
  end
  if #list>1 then
    table.insert(list,{name="all tracks",all=true,notes=total})
  end
  return list
end

-- a short label for a source: "T2 Bass ch2 143"
function MidiFile.source_label(src)
  if src.all then
    return "all tracks "..src.notes
  end
  local s="T"..src.track
  if src.name~="" then
    s=s.." "..src.name
  end
  if src.channel~=nil or src.ch~=nil then
    s=s.." ch"..(src.ch+1)
  end
  return s.." "..src.notes
end

function MidiFile.notes_of(song,src)
  local notes={}
  for ti,tr in ipairs(song.tracks) do
    if src.all or ti==src.track then
      for _,n in ipairs(tr.notes) do
        if src.all or src.channel==nil or n.ch==src.channel then
          table.insert(notes,n)
        end
      end
    end
  end
  return notes
end

-- lines and bars: a line is a beat (a quarter note), or an eighth when the bar isn't whole quarters
function MidiFile.geometry(song)
  local num,den=4,4
  if song.timesig~=nil and song.timesig[1]>0 and song.timesig[2]>0 then
    num,den=song.timesig[1],song.timesig[2]
  end
  local quarters=num*4/den
  local line_pulses=(quarters%1==0) and 24 or 12
  local line_ticks=song.division*line_pulses/24 -- may be fractional: positions are rounded
  local lines_per_bar=math.max(1,math.floor(quarters*24/line_pulses+0.5))
  return {num=num,den=den,line_pulses=line_pulses,line_ticks=line_ticks,lines_per_bar=lines_per_bar,
    bar_ticks=line_ticks*lines_per_bar}
end

-- how many bars the source's notes take (at least 1)
function MidiFile.bar_count(song,src)
  local g=MidiFile.geometry(song)
  local last=0
  for _,n in ipairs(MidiFile.notes_of(song,src)) do
    last=math.max(last,n.off,n.on+1)
  end
  return math.max(1,math.ceil(last/g.bar_ticks))
end

local function note_name(m)
  while m<12 do
    m=m+12
  end
  while m>131 do
    m=m-12
  end
  return NOTE_NAMES[m%12+1]..(math.floor(m/12)-1)
end

-- a file name fit for a # comment: "phrase" or "chain" anywhere in the text would make the parser
-- read the text as phrases
local function comment_safe(s)
  s=(s or ""):gsub("[%c#]","")
  s=s:gsub("[Pp][Hh][Rr][Aa][Ss][Ee]","phr"):gsub("[Cc][Hh][Aa][Ii][Nn]","chn")
  return s
end

-- the pattern text. opts: source (from sources), from_bar (1-), bars, grid (index into GRIDS),
-- velocity (true: v codes), hex ("drum" or "oilcan": slices or timbres, else notes), filename.
-- Returns the text and {notes (written), dropped (outside the slices or timbres), lines}.
function MidiFile.convert(song,opts)
  local g=MidiFile.geometry(song)
  local grid=MidiFile.GRIDS[opts.grid or MidiFile.DEFAULT_GRID]
  local step_ticks=song.division/grid.spq
  local step_pulses=math.floor(24/grid.spq)
  local steps_per_line=math.floor(grid.spq*g.line_pulses/24)
  local bars=math.max(1,opts.bars or 1)
  local nsteps=math.floor(bars*g.lines_per_bar*steps_per_line)
  local start_tick=((opts.from_bar or 1)-1)*g.bar_ticks
  local hex_max=opts.hex=="drum" and 15 or (opts.hex=="oilcan" and 6 or nil)

  -- what starts on each step: {tokens={[token]=note},vel,len}
  local steps={}
  local info={notes=0,dropped=0,lines=bars*g.lines_per_bar}
  local maxvel=1
  for _,n in ipairs(MidiFile.notes_of(song,opts.source)) do
    local s=math.floor((n.on-start_tick)/step_ticks+0.5)
    if s>=0 and s<nsteps then
      local token=nil
      if hex_max~=nil then
        local i=n.note-MidiFile.HEX_FIRST_NOTE
        if i>=0 and i<=hex_max then
          token=HEX:sub(i+1,i+1)
        end
      else
        token=note_name(n.note)
      end
      if token==nil then
        info.dropped=info.dropped+1
      else
        local e=math.floor((n.off-start_tick)/step_ticks+0.5)
        local st=steps[s] or {tokens={},vel=0,len=1}
        steps[s]=st
        if st.tokens[token]==nil then
          info.notes=info.notes+1
        end
        st.tokens[token]=n.note
        st.vel=math.max(st.vel,n.vel)
        st.len=math.max(st.len,e-s)
        maxvel=math.max(maxvel,n.vel)
      end
    end
  end

  -- one element per step
  local els={}
  local s=0
  while s<nsteps do
    local st=steps[s]
    if st==nil then
      els[s]="."
      s=s+1
    else
      local keys={}
      for token,_ in pairs(st.tokens) do
        table.insert(keys,token)
      end
      table.sort(keys,function(a,b)
        if st.tokens[a]~=st.tokens[b] then
          return st.tokens[a]<st.tokens[b]
        end
        return a<b
      end)
      local el=table.concat(keys)
      local nxt=s+1
      while nxt<nsteps and steps[nxt]==nil do
        nxt=nxt+1
      end
      if opts.velocity then
        local db=math.floor(20*math.log(st.vel/maxvel,10)+0.5)
        if db~=0 then
          el=el.." v"..db
        end
      end
      local sounding=hex_max==nil and st.len or 1
      if sounding>nxt-s and nxt<nsteps then
        -- rings past the next note: hold it with h, clipped at the pattern's end
        el=el.." h"..(math.min(sounding,nsteps-s)*step_pulses)
      end
      els[s]=el
      for i=s+1,nxt-1 do
        els[i]=(i<s+sounding) and "-" or "."
      end
      s=nxt
    end
  end

  -- lines of a beat, a blank line between bars
  local out={}
  local src=opts.source or {}
  local what=src.all and "all tracks" or ("T"..(src.track or 1)..((src.channel~=nil) and (" ch"..(src.channel+1)) or ""))
  table.insert(out,string.format("# %s %s %s",comment_safe(opts.filename or "midi"),comment_safe(what),grid.name))
  for li=0,info.lines-1 do
    if li>0 and li%g.lines_per_bar==0 then
      table.insert(out,"")
    end
    local w={}
    for i=0,steps_per_line-1 do
      table.insert(w,els[li*steps_per_line+i])
    end
    local line=table.concat(w," ")
    if li==0 then
      line=line.." p"..g.line_pulses
    end
    table.insert(out,line)
  end
  return table.concat(out,"\n"),info
end

return MidiFile
