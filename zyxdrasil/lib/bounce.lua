-- bounce (CTRL+B on a slot of the Project screen), one slot at a time.
--
-- A slot of a sound the norns makes: the slot plays once from its pattern's start and its track is
-- recorded for the pattern's length, dry (before the reverb, the delay and the flanger it sends to,
-- and before the sidechain; the engine's rec_track_start / rec_track_stop, as the Record page's
-- "track" source). The take becomes the sample of a new clip instrument, and a new, empty pattern
-- with that clip takes the pattern's place in the slot. The pattern and its instrument stay in the
-- project: the slot can go back to the old pattern's number. In real time, 60 seconds at most.
--
-- A slot of a MIDI instrument: the pattern is written as a .mid file (format 0) in
-- data/zyxdrasil/midi/, at once, and the slot stays as it is. Notes as the track would play them
-- (transpose, scale, swing, the note's v, n, y, x and its j<cc>!<value>), the pattern's program
-- change, and the instrument's cc rows as they stand (an LFO on a row is not in the file). A note's
-- chance (q) is rolled once: the file is one pass.
--
-- CTRL+B opens a small menu first (as in Zyxi), kept from one bounce to the next:
--   bounce  clip: as above.  file: the file only, the slot stays as it is.
--           .mid: only for a MIDI instrument with its audio input on (without it, a MIDI slot is
--           written as a .mid at once, with no menu)
--   end     cut: the file ends on the pattern's last pulse, so a clip of it loops in time.
--           ring out: the track stops at the pattern's end and what still sounds is recorded too (up
--           to TAIL_MAX seconds; the silence after it is taken off). The file is longer than the
--           pattern: a clip of it does not loop in time by itself.
--   UP DOWN the row, LEFT RIGHT the choice, ENTER bounces, ESC closes (E2, E3, K3, K2).
--
-- ESC (or CTRL+B again) ends a bounce that waits or records; nothing is kept.
local Bounce={}

Bounce.MAX_SECONDS=60
Bounce.TAIL_MAX=10 -- seconds of ringing out after the pattern's end, at the most
local last_to=1 -- the menu's choices, kept from one bounce to the next
local last_ring=false
local PPQ=96 -- ticks a quarter note in the file: 4 a pulse
local st=nil -- {state="ask"|"armed"|"recording"|"writing",t=,row=,ptn=,pulses=,...}

local function hex2(n)
  return string.format("%02X",n)
end

function Bounce.active()
  return st~=nil
end

function Bounce.state()
  return st~=nil and st.state or nil
end

-- the instrument a slot's pattern plays: its own, or the one its track has loaded
local function slot_instrument(t,ptn)
  if ptn.instrument~=nil and ptn.instrument>0 and instruments[ptn.instrument]~=nil then
    return instruments[ptn.instrument]
  end
  return instruments[tracks[t].loaded_inst]
end

local function project_name()
  return (projectfile_~=nil and projectfile_.current) or "untitled"
end

-- the .mid file ---------------------------------------------------------------

function Bounce.midi_folder()
  return _path.data.."zyxdrasil/midi/"
end

-- a note's codes, the ones that change what goes out as MIDI
local function note_mods(d)
  local mods={}
  for _,m in ipairs(d.mods or {}) do
    local letter,val=m[1],m[2]
    if letter=="j" and type(val)=="string" and val:find("!") then
      local cc,x=val:match("^(%d+)!(.+)$")
      local v=x~=nil and (tli.numdashcomr(x) or tonumber(x)) or nil
      if cc~=nil and tonumber(v)~=nil and tonumber(cc)<=127 then
        mods.cc=mods.cc or {}
        table.insert(mods.cc,{tonumber(cc),util.clamp(math.floor(tonumber(v)),0,127)})
      end
    elseif letter=="q" and type(val)=="string" and val:find("!") then
      local chance=val:match("^(.-)!%d+$")
      mods.q=(chance~=nil and chance~="") and (tli.numdashcomr(chance) or tonumber(chance)) or 100
    elseif letter~="m" then
      mods[letter]=tli.numdashcomr(val) or val
    end
  end
  return mods
end

-- the song of a pattern on track t: what MidiFile.encode takes. inst: the MIDI instrument
function Bounce.midi_song(t,ptn,inst)
  local tr=tracks[t]
  local get=function(f) return instrument_.value(inst,f) end
  local ch=util.clamp(math.floor(tonumber(get("midi_ch")) or 1),1,16)
  local gate=tonumber(get("gate_note")) or 0
  -- with audio on, volume is the input's level: the velocity only follows the note's v
  local audio=(tonumber(get("midi_audio")) or 1)>1
  local vol_db=audio and 0 or (params:get(t.."db")+(tonumber(get("volume")) or 0))
  local n=ptn:pulses(tr)
  local tick=PPQ/24
  local events={}
  local function ev(at,kind,a,b)
    table.insert(events,{t=at*tick,kind=kind,a=a,b=b,ch=ch})
  end
  local pc=ptn.midi_pc
  if pc~=nil and (pc.program or 0)>=1 then
    if (pc.msb or -1)>=0 then ev(0,"cc",0,pc.msb) end
    if (pc.lsb or -1)>=0 then ev(0,"cc",32,pc.lsb) end
    ev(0,"pc",pc.program-1)
  end
  if get("midi_cc_enable")==1 then
    for k=1,4 do
      local num=tonumber(get("midi_cc"..k)) or -1
      local value=util.clamp(tonumber(get("midi_cc"..k.."_val")) or 64,0,127)
      if num==MIDI_CC_BEND then
        ev(0,"bend",value<=64 and math.floor(value/64*8192+0.5) or math.floor(8192+(value-64)/63*8191+0.5))
      elseif num==MIDI_CC_AFTERTOUCH then
        ev(0,"pressure",value)
      elseif num>=0 then
        ev(0,"cc",num,value)
      end
    end
  end
  local notes=0
  for i=1,n do
    local at=(i-1)+swing_delay(i)
    for _,d in ipairs((ptn.track or {})[i] or {}) do
      local mods=note_mods(d)
      local note=d.m
      if note~=nil then
        note=tr:note_in_scale(note+(tonumber(mods.y) or params:get(t.."transpose")))
      end
      if note~=nil and math.random(0,100)<=(tonumber(mods.q) or params:get(t.."probability")) then
        note=util.clamp(math.floor(note+(tonumber(mods.n) or params:get(t.."pitch"))+0.5),0,127)
        if get("midi_cc_enable")==1 then
          for _,c in ipairs(mods.cc or {}) do
            ev(at,"cc",c[1],c[2])
          end
        end
        local dur=gate>0 and gate or (d.duration or 1)
        local trigs=math.max(1,math.floor(tonumber(mods.x) or 1))
        for k=1,trigs do
          local vel=util.linlin(-48,12,0,127,vol_db+(tonumber(mods.v) or 0)*(k>1 and (k+1) or 1))
          if vel>0 then
            local on=at+(k-1)*dur/trigs
            if on<n then
              ev(on,"note_on",note,math.max(1,math.floor(vel+0.5)))
              ev(math.min(on+dur/trigs,n),"note_off",note)
              notes=notes+1
            end
          end
        end
      end
    end
  end
  return {ppq=PPQ,tempo=clock.get_tempo(),length=n*tick,events=events},notes
end

function Bounce.write_mid(t,row)
  local pn=track_patterns[t][row]
  local ptn=patterns[pn]
  local song,notes=Bounce.midi_song(t,ptn,slot_instrument(t,ptn))
  if notes==0 then
    show_message("no notes: no file")
    return false
  end
  util.make_dir(Bounce.midi_folder())
  local name=string.format("%s-P%s.mid",project_name(),hex2(pn))
  local ok,why=midifile_.write(Bounce.midi_folder()..name,song)
  show_message(ok and string.format("%s: %d notes, in data/zyxdrasil/midi",name,notes) or why,4)
  return ok
end

-- the audio ---------------------------------------------------------------------

function Bounce.audio_folder()
  local name=projectfile_~=nil and projectfile_.current or nil
  if name~=nil then
    return projectfile_.samples_dir(name) -- with the project: a bundle takes it along
  end
  return _path.audio.."zyxdrasil/bounces/"
end

-- sample players write to their track's bus 20 dB down (as lib/recorder.lua allows for); the
-- track's own volume is taken out, since the clip plays on the same track, at that volume again
local function record_gain(t)
  local ty=tracks[t].v_type
  local g=(ty==TYPE_DRUM or ty==TYPE_MELODIC or ty==TYPE_CLIP) and 10 or 1
  local db=params:get(t.."db")
  return g*10^(util.clamp(-db,-24,30)/20)
end

function Bounce.arm(t,row,to,ring)
  local pn=track_patterns[t][row]
  local ptn=patterns[pn]
  local tr=tracks[t]
  if recorder~=nil and recorder:busy() then
    show_message("the record page is busy")
    return
  end
  local n=ptn:pulses(tr)
  local secs=n*clock.get_beat_sec()/24
  if n<=0 then
    show_message("empty pattern: nothing to bounce")
    return
  elseif secs>Bounce.MAX_SECONDS then
    show_message(string.format("%d s: over %d, not bounced",util.round(secs),Bounce.MAX_SECONDS))
    return
  end
  st={state="armed",t=t,row=row,ptn=pn,pulses=n,to=to or "clip",ring=ring==true}
  local playing=params:get("play")==1 and tr.CurrentPtn==row
  if not playing then
    tr:playPtn(row)
  end
  if params:get("play")==0 then
    play()
  end
  show_message("bounce: waits for the pattern's start",3)
end

function Bounce.cancel(quiet)
  if st~=nil and (st.state=="recording" or st.state=="tail") then
    engine.rec_track_stop("",0)
  end
  if st~=nil then
    show_progress(0)
  end
  if st~=nil and not quiet then
    show_message("bounce ended: nothing kept")
  end
  st=nil
end

local function begin()
  engine.rec_track_start(tostring(st.t),record_gain(st.t),0)
  st.state="recording"
  st.start_pulse=transport_pulse
  st.tempo=clock.get_tempo()
  show_message(string.format("bouncing P%s...",hex2(st.ptn)),st.pulses*clock.get_beat_sec()/24)
end

-- the take is a file: a clip instrument with it, and a pattern with that clip into the slot
function Bounce.done(s)
  if s.to=="file" then
    show_message("bounced to "..s.path:match("([^/]+)$"),4)
    return true
  end
  local n=instrument_.free_number()
  local pn=pattern_.free_number()
  if n==nil or pn==nil then
    show_message(n==nil and "no free instrument: the file is kept" or "no free pattern: the file is kept",4)
    return false
  end
  local old=patterns[s.ptn]
  local inst=get_instrument(n)
  instrument_.set_type(inst,TYPE_CLIP)
  inst.name="bounce"..hex2(s.ptn)
  -- cut: the loop is the pattern's length, and follows the tempo. Rung out: it is longer than that
  instrument_.set_value(inst,"bpm",s.tempo)
  instrument_.load_sample(inst,s.path,json.encode({cursors={0,s.secs}}))
  patterns[pn]=pattern_:new{id=pn}
  if old~=nil and type(old.follow)=="table" then
    -- the slot goes on to the same rows as before
    patterns[pn].follow={}
    for k,v in pairs(old.follow) do
      patterns[pn].follow[k]=v
    end
  end
  if track_patterns[s.t][s.row]==s.ptn then
    -- a step of the Project screen's undo: CTRL+Z puts the old pattern back (the clip instrument stays)
    project_.slot_step("bounce",s.t,s.row,pn,{pn})
  end
  -- the clip is the pattern's instrument as ENTER on the Instrument screen makes it so: the pattern is
  -- read again for it, and only then does it play (in its slot by now, so it knows its track)
  patterns[pn]:set_instrument(n)
  if track_patterns[s.t][s.row]==pn then
    local tr=tracks[s.t]
    if params:get("play")==1 and tr.CurrentPtn==s.row then
      tr:playPtn(s.row) -- it plays the slot: the clip takes over at the next launch
    end
  end
  if autosave_touch~=nil then
    autosave_touch()
  end
  show_message(string.format("bounced: P%s is now P%s, clip I%s",hex2(s.ptn),hex2(pn),instrument_.hex(n)),4)
  return true
end

-- the shell line that takes the silence off a rung-out file's end, never to less than the pattern's
-- length (keep, seconds), and prints the length it has then
function Bounce.trim_cmd(path,keep)
  local tmp=path..".tmp.wav"
  return string.format([[sox '%s' '%s' reverse silence 1 0.01 0.1%% reverse 2>/dev/null; ]]
    ..[[d=$(soxi -D '%s' 2>/dev/null || echo 0); ]]
    ..[[if awk "BEGIN{exit !($d<%f)}"; then sox '%s' '%s' trim 0 %f 2>/dev/null; fi; ]]
    ..[[if [ -s '%s' ]; then mv '%s' '%s'; fi; soxi -D '%s']],
    path,tmp,tmp,keep,path,tmp,keep,tmp,tmp,path,path)
end

local function finish()
  local s=st
  s.loop_secs=util.clamp(s.pulses*60/s.tempo/24,0,Bounce.MAX_SECONDS)
  s.secs=s.loop_secs
  if s.tail_start~=nil then
    s.secs=util.clamp(s.loop_secs+(util.time()-s.tail_start),s.loop_secs,Bounce.MAX_SECONDS)
  end
  util.make_dir(Bounce.audio_folder())
  s.path=string.format("%s%s-P%s-%s.wav",Bounce.audio_folder(),project_name(),hex2(s.ptn),os.date("%H%M%S"))
  os.remove(s.path)
  engine.rec_track_stop(s.path,s.secs)
  show_progress(0)
  s.state="writing"
  -- the engine writes in the background: the file is whole once its size stops changing
  clock.run(function()
    local size,tries=nil,0
    while st==s do
      clock.sleep(0.2)
      tries=tries+1
      local f=io.open(s.path,"rb")
      local now=f~=nil and f:seek("end") or nil
      if f~=nil then
        f:close()
      end
      if now~=nil and now>44 and now==size then
        if s.tail_start~=nil and norns~=nil and norns.system_cmd~=nil then
          -- rung out: the silence after it goes (in the background: the clock is not held)
          norns.system_cmd(Bounce.trim_cmd(s.path,s.loop_secs),function(out)
            local d=tonumber((tostring(out or ""):match("([%d%.]+)%s*$")))
            if d~=nil and d>0 then
              s.secs=d
            end
            if st==s then
              st=nil
              Bounce.done(s)
            end
          end)
          return
        end
        st=nil
        Bounce.done(s)
        return
      end
      size=now
      if tries>75 then
        st=nil
        show_message("bounce: the file was not written")
        return
      end
    end
  end)
end

-- the pattern is over and the bounce rings out: the track plays no more, what sounds is recorded
local function tail()
  local s=st
  s.state="tail"
  s.tail_start=util.time()
  local secs=math.min(Bounce.TAIL_MAX,Bounce.MAX_SECONDS-s.pulses*60/s.tempo/24)
  show_message("bounce: ringing out...",secs)
  clock.run(function()
    clock.sleep(math.max(secs,0))
    if st==s and s.state=="tail" then
      finish()
    end
  end)
end

-- a track's pattern starts (again) (track:emit, before its first notes)
function Bounce.pattern_edge(t)
  if st==nil or t~=st.t or params:get("play")==0 then
    return
  end
  if st.state=="armed" and tracks[t].CurrentPtn==st.row and track_patterns[t][st.row]==st.ptn then
    begin()
  elseif st.state=="recording" then
    if st.ring then
      tail()
      return "stop" -- the track stops here: its pattern does not start again
    end
    finish()
  end
end

-- the clock loop, every pulse, after the tracks
function Bounce.pulse()
  if st==nil or (st.state~="armed" and st.state~="recording" and st.state~="tail") then
    return
  end
  -- the message stays for as long as it takes (a message counts screen frames, not seconds: one
  -- shown once for the pattern's length went out before the end), and fills up
  if st.state=="recording" then
    show_message(string.format("bouncing P%s...",hex2(st.ptn)),2)
    if st.pulses>0 then
      show_progress(util.clamp((transport_pulse-st.start_pulse)/st.pulses*100,1,100))
    end
  elseif st.state=="tail" and params:get("play")==1 then
    show_message("bounce: ringing out...",2)
  end
  if st.state=="tail" then
    if params:get("play")==0 then
      finish() -- the transport stopped while it rang out: what there is, is kept
    end
  elseif params:get("play")==0 then
    Bounce.cancel() -- the transport stopped
  elseif st.state=="recording" and transport_pulse-st.start_pulse>=st.pulses then
    -- the track stopped or went elsewhere before its pattern came round again
    if st.ring then
      tail()
    else
      finish()
    end
  elseif st.state=="armed" and track_patterns[st.t][st.row]~=st.ptn then
    Bounce.cancel() -- the slot was changed while it waited
  end
end

-- the keys --------------------------------------------------------------------

-- the menu's rows: what the bounce makes, and how it ends
local ENDS={"cut","ring out"}
local function menu_to()
  return st.tos[st.to_i]
end

local function menu_go()
  local t,row,to,ring=st.t,st.row,menu_to(),st.ring
  last_to,last_ring=st.to_i,st.ring
  st=nil
  if to==".mid" then
    Bounce.write_mid(t,row)
  else
    Bounce.arm(t,row,to,ring)
  end
end

local function menu_move(d)
  st.sel=util.clamp(st.sel+d,1,2)
end

local function menu_change(d)
  if st.sel==1 then
    st.to_i=util.clamp(st.to_i+d,1,#st.tos)
  elseif menu_to()~=".mid" then
    st.ring=d>0
  end
end

-- CTRL+B on slot (t,row)
function Bounce.key(t,row)
  if st~=nil then
    if st.state=="writing" then
      show_message("bounce: writing the file")
    elseif st.state=="menu" then
      st=nil
    else
      Bounce.cancel()
    end
    return
  end
  local pn=track_patterns[t][row] or 0
  local ptn=patterns[pn]
  if pn==0 or ptn==nil then
    show_message("no pattern in the slot")
    return
  end
  local inst=slot_instrument(t,ptn)
  local ty=inst~=nil and inst.type or tracks[t]:type()
  local tos={"clip","file"}
  if ty==TYPE_CROW then
    show_message("crow: nothing to bounce")
    return
  elseif ty==TYPE_MIDI and inst~=nil then
    if (tonumber(instrument_.value(inst,"midi_audio")) or 1)<=1 then
      Bounce.write_mid(t,row) -- no audio comes back: the .mid file, at once
      return
    end
    tos={"clip","file",".mid"}
  end
  st={state="menu",t=t,row=row,ptn=pn,tos=tos,to_i=math.min(last_to,#tos),ring=last_ring,sel=1}
end

-- the menu is up
function Bounce.menu()
  return st~=nil and st.state=="menu"
end

-- true when the key was the bounce's
function Bounce.keyboard(k,v)
  if st==nil then
    return false
  end
  if st.state=="menu" then
    if v>0 then
      if k=="UP" or k=="DOWN" then
        menu_move(k=="UP" and -1 or 1)
      elseif k=="LEFT" or k=="RIGHT" then
        menu_change(k=="LEFT" and -1 or 1)
      elseif k=="ENTER" and v==1 then
        menu_go()
      elseif (k=="ESC" or k=="CTRL+B") and v==1 then
        st=nil
      end
    end
    return true -- nothing reaches the screen under the menu
  end
  if k=="ESC" and st.state~="writing" then
    if v==1 then
      Bounce.cancel()
    end
    return true
  end
  return false
end

-- the norns' own controls while the menu is up: E2 the row, E3 the choice, K3 bounces, K2 closes
function Bounce.enc(k,d)
  if k==2 then
    menu_move(d>0 and 1 or -1)
  elseif k==3 then
    menu_change(d>0 and 1 or -1)
  end
end

function Bounce.norns_key(k,z)
  if z==1 and k==3 then
    menu_go()
  elseif z==1 and k==2 then
    st=nil
  end
end

-- the menu, over the Project screen: a row a choice, the chosen one as a chip
function Bounce.redraw()
  if not Bounce.menu() then
    return
  end
  local x0,y0,w,h=6,17,116,31
  screen.level(0)
  screen.rect(x0,y0,w,h)
  screen.fill()
  screen.level(look.text)
  screen.rect(x0+1,y0+1,w-1,h-1)
  screen.stroke()
  local rows={{"bounce",st.tos,st.to_i},{"end",ENDS,st.ring and 2 or 1}}
  local dim=menu_to()==".mid" -- a .mid has no end to choose
  for i,r in ipairs(rows) do
    local y=y0+9+(i-1)*9
    local sel=st.sel==i
    local off=i==2 and dim
    screen.level(off and look.off or (sel and look.selected or look.text))
    screen.move(x0+5,y)
    screen.text(r[1])
    local x=x0+40
    for j,name in ipairs(r[2]) do
      local tw=screen.text_extents(name)
      if j==r[3] and not off then
        screen.level(sel and look.bar or look.label)
        screen.rect(x-2,y-6,tw+5,8)
        screen.fill()
        screen.level(sel and look.bar_text or 0)
      else
        screen.level(off and look.off or look.label)
      end
      screen.move(x,y)
      screen.text(name)
      x=x+tw+8
    end
  end
  screen.level(look.label)
  screen.move(x0+5,y0+h-3)
  screen.text("ENTER bounce   ESC close")
end

return Bounce
