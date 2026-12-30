-- what CTRL+B does on the Pattern screen (lib/vterm.lua): a pattern's line written again another way.
-- From Zyxi (lua/patternops.lua), with the '"' repeat (expand_repeats), which lib/pattern.lua uses too.
-- Each takes the text's lines and the number of one of them, and gives the new line (or lines), or nil and
-- why not. They read a line as the parser does (lib/tli.lua, recurse_line): a word after a space that
-- begins with a-g, A-G, a digit, "." or "-" is a step; other words are codes of the step before; brackets
-- group steps. `"` (the note before, again) is a step here too, as expand_repeats has it.
local X={}

local SHARP={"c","c#","d","d#","e","f","f#","g","g#","a","a#","b"}
local PITCH={c=0,d=2,e=4,f=5,g=7,a=9,b=11}

-- '"' is the note or chord before it, again: 'c4 c5 " .' is "c4 c5 c5 .", 'Am " - "' plays Am three times.
-- Only the note: codes after a " are its own, and the one before keeps its own. The note before can be on
-- an earlier line; with none before it a " is a rest. Done on the text, before the parser reads it: the
-- lines and the words on them stay where they are, so the mark under the playing note still finds it.
function X.expand_repeats(text)
  local last=nil
  local out={}
  for line in (text.."\n"):gmatch("([^\n]*)\n") do
    local word=line:match("^%s*(%S*)") or ""
    if word:sub(1,1)~="#" and word~="phrase" and word~="chain" then
      line=line:gsub("[^%s%(%)]+",function(tok)
        if tok=='"' then
          return last or "."
        elseif tok:match("^[a-gA-G0-9]") then
          last=tok
        end
        return nil
      end)
    end
    out[#out+1]=line
  end
  return table.concat(out,"\n")
end

local function trim(s)
  return (s:gsub("^%s*(.-)%s*$","%1"))
end

-- a line the operations leave alone: empty, a comment, "phrase x", "chain ..."
function X.plain(line)
  local first=line:match("^%s*(%S*)") or ""
  return first~="" and first:sub(1,1)~="#" and first~="phrase" and first~="chain"
end

-- the line as a tree: a list of steps {tok=,codes={}} and groups {group={...}}
local function read(line)
  local root={}
  local stack={root}
  local last=nil -- the step codes go to
  local fresh=true -- at the start of the line or right after a bracket: the next word is a step
  local i=1
  while i<=#line do
    local c=line:sub(i,i)
    if c=="(" then
      local g={group={}}
      table.insert(stack[#stack],g)
      stack[#stack+1]=g.group
      last,fresh=nil,true
      i=i+1
    elseif c==")" then
      if #stack>1 then
        stack[#stack]=nil
      end
      last,fresh=nil,true
      i=i+1
    elseif c:match("%s") then
      i=i+1
    else
      local j=i
      while j<#line and not line:sub(j+1,j+1):match("[%s%(%)]") do
        j=j+1
      end
      local w=line:sub(i,j)
      if fresh or last==nil or c:match('[a-gA-G0-9%.%-"]') then
        last={tok=w,codes={}}
        table.insert(stack[#stack],last)
      else
        table.insert(last.codes,w)
      end
      fresh=false
      i=j+1
    end
  end
  return root
end

local function write(items)
  local out={}
  for _,it in ipairs(items) do
    if it.group~=nil then
      out[#out+1]="("..write(it.group)..")"
    else
      out[#out+1]=it.tok..(#it.codes>0 and (" "..table.concat(it.codes," ")) or "")
    end
  end
  return table.concat(out," ")
end

-- the steps in the order they are written
local function leaves(items,into)
  into=into or {}
  for _,it in ipairs(items) do
    if it.group~=nil then
      leaves(it.group,into)
    else
      into[#into+1]=it
    end
  end
  return into
end

local function kind(step)
  local c=step.tok:sub(1,1)
  if step.tok=="." then
    return "rest"
  elseif step.tok=="-" then
    return "hold"
  elseif c:match('[a-gA-G0-9"]') then
    return "note"
  end
  return "other"
end

-- the codes that belong to the line and not to a note: p (its length) and o (its offset)
local function of_line(code)
  local c=code:sub(1,1)
  return c=="p" or c=="o"
end

local function split_codes(codes)
  local line,note={},{}
  for _,c in ipairs(codes) do
    table.insert(of_line(c) and line or note,c)
  end
  return line,note
end

local function join(a,b)
  local t={}
  for _,c in ipairs(a) do t[#t+1]=c end
  for _,c in ipairs(b) do t[#t+1]=c end
  return t
end

-- every note a rest, every rest the note next to it: the one before, or the one after where none is before.
-- A hold goes with what it holds.
function X.invert(line)
  local tree=read(line)
  local ls=leaves(tree)
  local was={}
  local notes=0
  for i,s in ipairs(ls) do
    was[i]={kind=kind(s),tok=s.tok,codes=s.codes}
    notes=notes+(was[i].kind=="note" and 1 or 0)
  end
  if notes==0 then
    return nil,"no notes on the line"
  end
  local owner=nil -- what a hold holds
  for i,s in ipairs(ls) do
    local k=was[i].kind
    local own,_=split_codes(was[i].codes)
    if k=="note" then
      s.tok,s.codes=".",own
      owner="note"
    elseif k=="rest" then
      local src=nil
      for j=i-1,1,-1 do
        if was[j].kind=="note" then src=was[j] break end
      end
      if src==nil then
        for j=i+1,#ls do
          if was[j].kind=="note" then src=was[j] break end
        end
      end
      local _,theirs=split_codes(src.codes)
      s.tok,s.codes=src.tok,join(theirs,was[i].codes)
      owner="rest"
    elseif k=="hold" then
      if owner=="note" then
        s.tok="."
      end
    else
      owner=nil
    end
  end
  return write(tree)
end

-- back to front. A note keeps the holds after it, so it is as long as it was.
local function reversed(items)
  local units={}
  for _,it in ipairs(items) do
    if it.group~=nil then
      units[#units+1]={{group=reversed(it.group)}}
    elseif kind(it)=="hold" and #units>0 and units[#units][1].group==nil then
      table.insert(units[#units],it)
    else
      units[#units+1]={it}
    end
  end
  local out={}
  for u=#units,1,-1 do
    for _,it in ipairs(units[u]) do
      out[#out+1]=it
    end
  end
  return out
end

function X.reverse(line)
  local tree=read(line)
  if #leaves(tree)<2 then
    return nil,"one step: nothing to turn round"
  end
  return write(reversed(tree))
end

-- every step one place on (d 1: to the right, -1: to the left), the last one round to the start
function X.rotate(line,d)
  local tree=read(line)
  local ls=leaves(tree)
  local n=#ls
  if n<2 then
    return nil,"one step: nothing to turn"
  end
  local was={}
  for i,s in ipairs(ls) do
    was[i]={tok=s.tok,codes=s.codes}
  end
  for i,s in ipairs(ls) do
    local from=was[(i-1-d)%n+1]
    s.tok,s.codes=from.tok,from.codes
  end
  return write(tree)
end

-- the notes in another order, on the steps the notes are on now
function X.shuffle(line)
  local tree=read(line)
  local slots={}
  for _,s in ipairs(leaves(tree)) do
    if kind(s)=="note" then
      slots[#slots+1]=s
    end
  end
  if #slots<2 then
    return nil,"fewer than two notes"
  end
  local was={}
  local differ=false
  for i,s in ipairs(slots) do
    local own,theirs=split_codes(s.codes)
    was[i]={tok=s.tok,codes=theirs,own=own,text=s.tok.." "..table.concat(theirs," ")}
    differ=differ or was[i].text~=was[1].text
  end
  if not differ then
    return nil,"the notes are all the same"
  end
  local order={}
  for try=1,8 do
    for i=1,#was do order[i]=i end
    for i=#order,2,-1 do
      local j=math.random(i)
      order[i],order[j]=order[j],order[i]
    end
    local same=true
    for i=1,#order do
      same=same and was[order[i]].text==was[i].text
    end
    if not same then
      break
    end
  end
  for i,s in ipairs(slots) do
    local from=was[order[i]]
    s.tok,s.codes=from.tok,join(from.codes,was[i].own)
  end
  return write(tree)
end

-- the notes and the rhythm only: every code but the line's own (p, o) goes
function X.strip(line)
  local tree=read(line)
  local n=0
  for _,s in ipairs(leaves(tree)) do
    local own,theirs=split_codes(s.codes)
    n=n+#theirs
    s.codes=own
  end
  if n==0 then
    return nil,"no codes on the line"
  end
  return write(tree)
end

-- a code on every note of the line, its value going evenly from `from` on the first note to `to` on the last
-- (a line with one note: `from`). A chord is a note here. A code of that letter a note already has goes, but
-- for a MIDI note's own controllers (j74!64). Rests, holds and repeats are left as they are.
function X.ramp(line,letter,from,to)
  local tree=read(line)
  local notes={}
  for _,s in ipairs(leaves(tree)) do
    if kind(s)=="note" and s.tok:sub(1,1)~='"' then
      notes[#notes+1]=s
    end
  end
  if #notes==0 then
    return nil,"no notes on the line"
  end
  for k,s in ipairs(notes) do
    local v=#notes==1 and from or from+(to-from)*(k-1)/(#notes-1)
    v=math.floor(v+0.5)
    local keep={}
    for _,c in ipairs(s.codes) do
      if c:sub(1,1)~=letter or c:find("!",1,true) then
        keep[#keep+1]=c
      end
    end
    keep[#keep+1]=letter..string.format("%d",v)
    s.codes=keep
  end
  return write(tree)
end

-- pulses ---------------------------------------------------------------------

-- for each line, the pulses a line has as the parser comes to it and as it leaves it: a p code holds for
-- the lines after it, up to the next phrase
function X.pulses(lines)
  local text=table.concat(lines,"\n")
  local phrased=text:find("phrase")~=nil or text:find("chain")~=nil
  local default=96
  local cur=default
  local in_phrase=not phrased
  local before,after={},{}
  for i,line in ipairs(lines) do
    local t=trim(line)
    local first=t:match("^(%S*)") or ""
    if first=="phrase" then
      in_phrase=true
      cur=default
    elseif t~="" and first:sub(1,1)~="#" and first~="chain" then
      if not in_phrase then
        -- before the first phrase: "p48" alone is the length every phrase starts with
        if first:sub(1,1)=="p" and not t:find("%s") then
          local ok,v=tli.calc_p(t:sub(2))
          if ok and type(v)=="number" then
            default=v
            cur=v
          end
        end
      else
        before[i]=cur
        for w in t:gmatch("%S+") do
          if w:sub(1,1)=="p" then
            local ok,v=tli.calc_p(w:sub(2))
            if ok and type(v)=="number" then
              cur=v
            end
          end
        end
        after[i]=cur
      end
    end
  end
  return before,after
end

local function has_p(line)
  for w in line:gmatch("%S+") do
    if w:sub(1,1)=="p" then
      return true
    end
  end
  return false
end

local function without_p(line)
  local tree=read(line)
  for _,s in ipairs(leaves(tree)) do
    local keep={}
    for _,c in ipairs(s.codes) do
      if c:sub(1,1)~="p" then
        keep[#keep+1]=c
      end
    end
    s.codes=keep
  end
  return write(tree)
end

local function number(v)
  return v==math.floor(v) and string.format("%d",v) or tostring(v)
end

-- line i, written anew as `new`, is to be `pulses` long: it gets the p code for that where it needs one, and
-- the line after it one for the length it had, so only this line changes. Returns the lines changed {i=text}.
local function with_pulses(lines,i,new,pulses)
  local before,after=X.pulses(lines)
  local out={}
  new=without_p(new)
  if before[i]~=pulses then
    new=new.." p"..number(pulses)
  end
  out[i]=new
  if after[i]~=nil and after[i]~=pulses then
    for j=i+1,#lines do
      local first=trim(lines[j]):match("^(%S*)") or ""
      if first=="phrase" then
        break
      elseif X.plain(lines[j]) then
        if not has_p(lines[j]) then
          out[j]=lines[j].." p"..number(after[i])
        end
        break
      end
    end
  end
  return out
end

-- euclid ---------------------------------------------------------------------

-- the line's notes spread as evenly as they go over `steps` steps of 6 pulses, turned by `turn` steps
function X.euclid(lines,i,steps,turn)
  local notes={}
  for _,s in ipairs(leaves(read(lines[i]))) do
    if kind(s)=="note" then
      local _,theirs=split_codes(s.codes)
      notes[#notes+1]=s.tok..(#theirs>0 and (" "..table.concat(theirs," ")) or "")
    end
  end
  if #notes==0 then
    return nil,"no notes on the line"
  elseif #notes>steps then
    return nil,string.format("%d notes do not go into %d steps",#notes,steps)
  end
  local hits=tli.er(#notes,steps,turn%steps)
  local out={}
  local k=0
  for s=1,steps do
    if hits[s] then
      k=k+1
      out[s]=notes[k]
    else
      out[s]="."
    end
  end
  -- turned, the note that is written first can be another: they stay in their order round the circle
  return with_pulses(lines,i,table.concat(out," "),steps*6)
end

-- scale ----------------------------------------------------------------------

-- a note name at the start of s: its pitch class and how long it is written
local function read_name(s)
  local letter=s:sub(1,1)
  local pc=PITCH[letter]
  if pc==nil then
    return nil
  end
  local acc=s:sub(2,2)
  if acc=="#" or (acc=="s" and letter~="e" and letter~="b") then
    return (pc+1)%12,2,pc+1>11 -- b# is the next octave's c
  elseif acc=="b" then
    return (pc-1)%12,2,false -- cb is the b of the same octave number, as the parser reads it
  end
  return pc,1,false
end

-- A note without an octave has the octave of the note before it. st.oct: that octave as the text was
-- (nil: not known); st.diff: how many octaves further the new text's note before it is.
-- fn(m): the note a note becomes. assume: where the octave is not known it is taken to be 4.
local function map_notes(w,st,fn,assume)
  local out=""
  local i=1
  while i<=#w do
    local pc,len,wrapped=read_name(w:sub(i))
    if pc==nil then
      break
    end
    local j=i+len
    local oct=w:sub(j):match("^%-?%d+")
    if oct~=nil then
      local m=12*(tonumber(oct)+(wrapped and 1 or 0)+1)+pc
      local s=math.max(0,math.min(127,fn(m)))
      out=out..SHARP[s%12+1]..(s//12-1)
      st.oct=m//12-1
      st.diff=(s//12-1)-st.oct
      j=j+#oct
    else
      if st.oct==nil and assume then
        st.oct=4
      end
      local o=st.oct or 4
      local m=12*(o+1)+pc
      local s=math.max(0,math.min(127,fn(m)))
      local d=(s//12-1)-o
      if d==st.diff then
        out=out..SHARP[s%12+1]
      elseif st.oct~=nil then
        out=out..SHARP[s%12+1]..(s//12-1)
        st.diff=d
      else
        out=out..SHARP[s%12+1]
      end
    end
    i=j
  end
  return out..w:sub(i)
end

-- chord(body,st): what a chord is written as, where it is not left as it is
local function map_line(line,st,fn,assume,chord)
  return (line:gsub("(%S+)",function(word)
    local open,body,close=word:match("^(%(*)(.-)(%)*)$")
    local c=body:sub(1,1)
    if c:match("[a-g]") then
      body=map_notes(body,st,fn,assume)
    elseif c:match("[A-G]") then
      local new=chord~=nil and chord(body,st) or nil
      if new~=nil then
        body=new
      else
        st.oct,st.diff=nil,0 -- a chord is left as it is; where it ends is not followed
      end
    end
    return open..body..close
  end))
end

local function same(m)
  return m
end

-- the octave the notes before line i are in, as far as the text says
local function before(lines,i)
  local st={oct=nil,diff=0}
  for k=1,i-1 do
    if X.plain(lines[k]) then
      map_line(lines[k],st,same,false)
      st.diff=0
    end
  end
  return st
end

-- the notes of lines `from`..`to` at the nearest note of the scale (scales.lua: mode 2 and up; root 0-11).
-- Chords stay. Returns the lines changed {i=text}.
function X.quantize(lines,from,to,mode,root)
  local st=before(lines,from)
  local out={}
  for i=from,to do
    if X.plain(lines[i]) then
      local new=map_line(lines[i],st,function(m) return scales_.snap(m,mode,root) end,false)
      if new~=lines[i] then
        out[i]=new
      end
    end
  end
  return out
end

-- line i's notes through fn(m,first): first is the line's first note. Chords stay.
local function remap(lines,i,fn)
  local st=before(lines,i)
  local first=nil
  map_line(lines[i],{oct=st.oct,diff=0},function(m)
    first=first or m
    return m
  end,true)
  if first==nil then
    return nil,"no notes on the line"
  end
  local new=map_line(lines[i],st,function(m) return fn(m,first) end,true)
  if new==lines[i] then
    return nil,"nothing to change"
  end
  return {[i]=new}
end

-- upside down round its first note: a step up is a step down
function X.mirror(lines,i)
  return remap(lines,i,function(m,first)
    local to=2*first-m
    while to<0 do to=to+12 end
    while to>127 do to=to-12 end
    return to
  end)
end

-- every note into the octave of the first
function X.fold(lines,i)
  return remap(lines,i,function(m,first)
    return 12*(first//12)+m%12
  end)
end

-- every note where it is, or an octave up or down, by chance
function X.scatter(lines,i)
  return remap(lines,i,function(m)
    local to=m+12*math.random(-1,1)
    return (to<0 or to>127) and m or to
  end)
end

-- a chord (Cmaj7, Am/e;5) as the notes the parser plays for it: c4e4g4b4
function X.chords(lines,i)
  local st=before(lines,i)
  local n=0
  local new=map_line(lines[i],st,same,false,function(body,s)
    local ok,notes=pcall(tli.chord_to_midi,tli,body,s.oct~=nil and 12*(s.oct+1) or nil)
    if not ok or type(notes)~="table" or #notes==0 then
      return nil
    end
    local out=""
    local last=nil
    for _,note in ipairs(notes) do
      if type(note.m)~="number" then
        return nil
      end
      last=math.floor(note.m)
      out=out..SHARP[last%12+1]..(last//12-1)
    end
    s.oct,s.diff=last//12-1,0
    n=n+1
    return out
  end)
  if n==0 then
    return nil,"no chord on the line"
  end
  return {[i]=new}
end

-- a whole text
function X.quantize_text(text,mode,root)
  local lines={}
  for line in (text.."\n"):gmatch("([^\n]*)\n") do
    lines[#lines+1]=line
  end
  for i,new in pairs(X.quantize(lines,1,#lines,mode,root)) do
    lines[i]=new
  end
  return table.concat(lines,"\n")
end

-- arp ------------------------------------------------------------------------

local function gcd(a,b)
  while b~=0 do
    a,b=b,a%b
  end
  return a
end

local function has_code(step,letter)
  for _,c in ipairs(step.codes) do
    if c:sub(1,1)==letter then
      return true
    end
  end
  return false
end

-- the octave of the first note of `tok` written out (a chord: ;octave), where it has none: so that it stays
-- in the octave it was in when the note before it is another
local function pin(tok,oct)
  local c=tok:sub(1,1)
  if c:match("[a-g]") then
    local pc,len=read_name(tok)
    if pc~=nil and not tok:sub(len+1):match("^%-?%d") then
      return tok:sub(1,len)..oct..tok:sub(len+1)
    end
  elseif c:match("[A-G]") and not tok:find(";") then
    return tok..";"..oct
  end
  return tok
end

-- The arps of line i written out as the notes they play: each note where the arp starts it, the line as
-- long as it was. Where the arp's step does not go into its note a whole number of times, the line is
-- written in smaller steps with holds. A random arp (rr) keeps the order the parser has for this text,
-- which is the one that plays while the text is the applied one. Returns the lines changed {i=text}.
function X.arp(lines,i)
  local text=X.expand_repeats(table.concat(lines,"\n"))
  local elines={}
  for line in (text.."\n"):gmatch("([^\n]*)\n") do
    elines[#elines+1]=line
  end
  local line=trim(elines[i] or "")
  local tree=read(line)
  local ls=leaves(tree)
  local any=false
  for _,s in ipairs(ls) do
    any=any or has_code(s,"r")
    if has_code(s,"o") then
      return nil,"the line has an offset (o): take it out first"
    end
  end
  if not any then
    return nil,"no arp on the line"
  end
  local ok,data=pcall(tli.parse_tli,tli,text,false)
  if not ok or data==nil or data.phrases==nil then
    return nil,"the text does not parse"
  end
  local phrase,li=nil,nil
  for _,ph in pairs(data.phrases) do
    for k,src in ipairs(ph.src or {}) do
      if src==i then
        phrase,li=ph,k
      end
    end
  end
  if phrase==nil or phrase.parsed==nil then
    return nil,"the text does not parse"
  end
  local _,after=X.pulses(elines)
  local pos,ele={},{}
  tli.recurse_line(pos,ele,line,after[i] or 96)
  local len=#pos
  local starts={}
  for at,hit in ipairs(pos) do
    if hit then
      starts[#starts+1]=at-1
    end
  end
  if #starts~=#ls or #ele~=#ls then
    return nil,"this line is not read the way it is written"
  end
  for k,s in ipairs(ls) do
    if ele[k].e~=s.tok then
      return nil,"this line is not read the way it is written"
    end
  end
  -- what starts where: the steps that are not held, and each arp's notes
  local events={}
  local last_arp=nil
  for k,s in ipairs(ls) do
    if s.tok~="-" then
      if has_code(s,"r") then
        local played={}
        for _,v in ipairs(phrase.parsed.track) do
          if v.line==li and v.idx==k then
            played[#played+1]=v
          end
        end
        if #played==0 then
          return nil,"the arp plays nothing"
        end
        local own,theirs={},{}
        for _,c in ipairs(s.codes) do
          local l=c:sub(1,1)
          if of_line(c) then
            own[#own+1]=c
          elseif l~="r" and l~="s" and l~="t" then
            theirs[#theirs+1]=c
          end
        end
        local chord_last=nil
        for _,p in ipairs(phrase.parsed.positions) do
          if p.line==li and p.idx==k and p.parsed~=nil and #p.parsed>0 then
            chord_last=p.parsed[#p.parsed].m
          end
        end
        for n,v in ipairs(played) do
          local m=math.floor(v.m)
          events[#events+1]={at=starts[k]+(v.start-played[1].start),tok=SHARP[m%12+1]..(m//12-1),
            codes=join(theirs,n==1 and own or {})}
        end
        local m=math.floor(played[#played].m)
        last_arp={event=#events,was=chord_last~=nil and (chord_last//12-1) or nil,now=m//12-1}
      else
        events[#events+1]={at=starts[k],tok=s.tok,codes=s.codes}
        if last_arp~=nil and kind(s)=="note" and s.tok:match("^[a-gA-G]") then
          if last_arp.was~=nil and last_arp.was~=last_arp.now then
            events[#events].tok=pin(s.tok,last_arp.was)
          end
          last_arp=nil
        end
      end
    end
  end
  local out={}
  local last_step=nil
  for _,s in ipairs(ls) do
    if s.tok~="-" then
      last_step=s
    end
  end
  local moved=last_arp~=nil and last_arp.was~=nil and last_arp.was~=last_arp.now
  local first=true
  for j=i+1,#lines do
    if X.plain(lines[j]) then
      local t2=read(lines[j])
      local nls=leaves(t2)
      if first and nls[1]~=nil and nls[1].tok=="-" and has_code(last_step,"r") then
        return nil,"the arp is held into the next line: write them as one line first"
      end
      first=false
      if not moved then
        break
      end
      -- the first note after the last arp is on a later line: it stays in its octave
      local done=false
      for _,s in ipairs(nls) do
        if kind(s)=="note" and s.tok:match("^[a-gA-G]") then
          local new=pin(s.tok,last_arp.was)
          if new~=s.tok then
            s.tok=new
            out[j]=write(t2)
          end
          done=true
          break
        end
      end
      if done then
        break
      end
    end
  end
  local g=len
  for _,e in ipairs(events) do
    if e.at>=len then
      return nil,"the arp does not fit the line"
    end
    g=gcd(g,e.at)
  end
  local cells=len//g
  if cells>192 then
    return nil,"the arp's steps are too fine to write out"
  end
  local toks={}
  for c=1,cells do
    toks[c]="-"
  end
  for _,e in ipairs(events) do
    toks[e.at//g+1]=e.tok..(#e.codes>0 and (" "..table.concat(e.codes," ")) or "")
  end
  local new=table.concat(toks," ")
  if len~=(after[i] or 96) then
    -- brackets that did not share the line's pulses evenly: the line was shorter than its p says
    for j,l in pairs(with_pulses(lines,i,new,len)) do
      out[j]=l
    end
  else
    out[i]=new
  end
  return out
end

return X
