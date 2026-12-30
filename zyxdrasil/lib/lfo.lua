-- LFOs: 4 per instrument, each moving one field around its value. They run in the engine, 4 per
-- track (engine command lfo_set), and take their settings from the instrument the track plays,
-- applied at each pattern start (track:apply_lfos). Knobs and edits on a modulated field move its
-- centre (engine command lfo_center). A shortcode on a note keeps that note off the LFO.
--   rate: pulses per cycle (24 per beat), following the tempo
--   amount: 0-100 % of the field's range
--   modes: free (keeps running), retrig (restarts on each note), hold (one cycle, then holds the
--   last value), once (one cycle, then back to the plain value)
-- Every LFO restarts when the transport starts.
-- kind: lfo, or an envelope (AD, AHD, ADSR) that restarts on every note and moves the field by
-- amount (below 0: down; on an LFO it turns the shape over), with attack, hold, decay and release
-- in ms and sustain in %. ADSR releases at the note's end (its hold, else its length in the
-- pattern). The LFO page picks the kind on the shape row, after the LFO shapes.
-- The m shortcode changes an LFO for one note: m<n>!<rate>!<shape>!<amount>, e.g. m1!48!sin!50.
-- On an envelope the rate is its decay in ms: m2!120 (shape is skipped).
-- An empty value keeps the instrument's (m2!!sqr). The next note without it sets the LFO back.
-- The parts are divided by "!", as in j<cc>!<value> and Zyxi. ":" was the divider before: a code
-- with no "!" in it is still read that way, so older patterns play as they did.
local Lfo={}

Lfo.COUNT=4
Lfo.shapes={"sine","tri","ramp up","ramp dn","square","random","smooth","exp up","exp dn"}
Lfo.modes={"free","retrig","hold","once"}
Lfo.dirs={"both","up"}
Lfo.kinds={"lfo","AD","AHD","ADSR"}
Lfo.ENV_MS_MAX=5000
-- the shape names to type in the m shortcode, in the order of Lfo.shapes
Lfo.shape_codes={"sin","tri","up","dn","sqr","rnd","smt","eup","edn"}
Lfo.RATE_MIN=1
Lfo.RATE_MAX=3072
-- SHIFT+LEFT/RIGHT on the rate jumps between these
Lfo.rate_steps={1,2,3,4,6,8,12,16,24,32,48,64,96,128,192,256,384,512,768,1024,1536,2048,3072}

-- what an LFO can move, per type: the engine arg, how the field's value converts to it
-- (conv 0: as is, 1: note -> Hz, 2: dB -> amplitude, 3: semitones -> ratio) and a factor after that (mul)
local function lin(arg,mul) return {arg=arg,conv=0,mul=mul or 1} end
local function ms(arg) return {arg=arg,conv=0,mul=0.001} end
local function note(arg) return {arg=arg,conv=1,mul=1} end
local function db(arg) return {arg=arg,conv=2,mul=1} end
local function ratio(arg) return {arg=arg,conv=3,mul=1} end
local function common(m)
  m.volume={arg="vol",conv=2,mul=1,track_db=true} -- the engine's vol is track volume + instrument volume
  m.pan=lin("pan")
  m.send_reverb=lin("sendreverb")
  m.send_delay=lin("senddelay")
  m.send_flanger=lin("sendflanger")
  return m
end
-- the drum's playback rate, as the engine gets it (same as its live value in track.lua)
local function drum_rate_mul(t)
  return clock.get_tempo()/t:val("bpm")*2^(params:get(t.id.."pitch")/12)/(1+t:val("stretch"))
end
Lfo.targets={
  [TYPE_MXSYNTHS]=common{
    filter=note("lpf"),mod1=lin("mod1"),mod2=lin("mod2"),mod3=lin("mod3"),mod4=lin("mod4"),
    db_sub=db("sub"),attack=ms("attack"),release=ms("release"),glide=ms("glide"),bend=lin("bend"),
  },
  [TYPE_SYNK]=common{
    filter=lin("cutoff"),fletta_res=lin("res"),fletta_timbre=lin("timbre"),fletta_color=lin("color"),bend=lin("bend"),
    attack=ms("attack"),fletta_decay=ms("decay"),release=ms("release"),glide=ms("glide"),
  },
  [TYPE_HRINGIR]=common{
    hring_structure=lin("structure"),hring_brightness=lin("brightness"),hring_damping=lin("damping"),
    hring_position=lin("position"),bend=lin("bend"),
  },
  -- annad and bilun: these of one that is not a kit (a kit's slots are not LFO targets)
  [TYPE_ANNAD]=common{
    annad_morph=lin("morph"),annad_fold=lin("fold"),annad_harmonic=lin("harm"),annad_spread=lin("spread"),
    filter=lin("cutoff"),annad_res=lin("res"),bend=lin("bend"),annad_decay=ms("decay"),
  },
  [TYPE_BILUN]=common{
    bilun_shape=lin("shape"),bilun_sweep=lin("sweep"),bilun_crush=lin("crush"),bilun_length=ms("length"),bilun_space=ms("space"),
  },
  [TYPE_ZASSERSBY]=common{
    wavefold=lin("waveFolds"),fm_low=lin("fm1Amount"),fm_high=lin("fm2Amount"),
    fm_low_ratio=lin("fm1Ratio"),fm_high_ratio=lin("fm2Ratio"),peak=lin("peak"),
    aux_env=lin("auxEnvAmt"),pb_attack=ms("attack"),release=ms("release"),
    aux_release=ms("auxEnvRel"),glide=ms("glide"),bend=ratio("pitchBendRatio"),
  },
  [TYPE_EINRADDA]=common{
    filter=lin("cutoff"),ein_res=lin("res"),ein_env=lin("envamt"),ein_keyfollow=lin("keyfollow"),
    ein_saw=lin("saw"),ein_pulse=lin("pulse"),ein_pw=lin("pw"),ein_sub=lin("sub"),ein_noise=lin("noise"),
    drive=lin("drive"),bend=lin("bend"),
    attack=ms("attack"),ein_decay=ms("decay"),release=ms("release"),glide=ms("glide"),
  },
  -- decay is read when a note starts: an LFO on it sets each note's
  [TYPE_THRIR]=common{
    filter=lin("cutoff"),thrir_res=lin("res"),thrir_envmod=lin("envmod"),thrir_accent=lin("acclevel"),
    thrir_keyfollow=lin("keyfollow"),
    drive=lin("drive"),thrir_decay=ms("decay"),
  },
  -- decay and sweep speed are read when a hit starts: an LFO on them sets each hit's
  [TYPE_TROM]=common{
    trom_sweep=lin("sweep"),trom_width=lin("width"),trom_lfo=lin("lfodepth"),trom_lfo_speed=lin("lfospeed"),
    bend=lin("bend"),trom_decay=ms("decay"),trom_sweep_speed=ms("sweepspeed"),
  },
  [TYPE_OILCAN]=common{
    filter=note("lpf"),decimate=lin("decimate"),
  },
  [TYPE_MELODIC]=common{
    djfilter=lin("filter",0.01),drive=lin("drive"),attack=ms("attack"),release=ms("release"),
    mel_position=lin("position"),
  },
  [TYPE_DRUM]=common{
    djfilter=lin("filter",0.01),drive=lin("drive"),compression=lin("compression"),decimate=lin("decimate"),
    rate={arg="rate",conv=0,mul=drum_rate_mul},attack=ms("attack"),release=ms("release"),
  },
  -- clip: attack is read when the loop starts
  [TYPE_CLIP]=common{
    djfilter=lin("filter",0.01),decimate=lin("decimate"),release=ms("release"),
  },
  -- midi: its external input, while audio is on (Schema.unused hides these while it's off)
  [TYPE_MIDI]=common{
    djfilter=lin("filter",0.01),drive=lin("drive"),
  },
}
-- midi's cc rows: there is no engine arg to move, so these LFOs run in Lua (track:cc_tick, Lfo.level)
-- and the value goes out as a controller, pitch bend or aftertouch
Lfo.lua_targets={[TYPE_MIDI]={}}
for n=1,4 do
  Lfo.lua_targets[TYPE_MIDI]["midi_cc"..n.."_val"]=n
end

-- the engine's target entry for a field of a type, or nil
function Lfo.target(t,field)
  local m=Lfo.targets[t]
  return m~=nil and field~=nil and m[field] or nil
end

-- a field whose LFO runs in Lua: which cc row (1-4), or nil
function Lfo.lua_target(t,field)
  local m=Lfo.lua_targets[t]
  return m~=nil and field~=nil and m[field] or nil
end

-- true when an LFO can move the field, in the engine or in Lua
function Lfo.can_move(t,field)
  return Lfo.target(t,field)~=nil or Lfo.lua_target(t,field)~=nil
end

-- the fields an LFO of this type can move, in the Instrument screen's order
function Lfo.target_fields(t)
  local list={}
  local ty=schema.types[t]
  for _,field in ipairs(ty~=nil and ty.fields or {}) do
    if Lfo.can_move(t,field) then
      table.insert(list,field)
    end
  end
  return list
end

function Lfo.has_lfos(t)
  return Lfo.targets[t]~=nil
end

function Lfo.default()
  return {target="",shape=1,rate=96,amount=0,dir=1,mode=1,kind=1,atk=5,hld=0,dec=300,sus=50,rel=300}
end

-- 4 LFOs from saved data (missing or bad values take the defaults); targets the type lacks are off
function Lfo.sanitize(list,t)
  local out={}
  for i=1,Lfo.COUNT do
    local d=Lfo.default()
    local s=type(list)=="table" and list[i] or nil
    if type(s)=="table" then
      d.target=type(s.target)=="string" and s.target or ""
      d.shape=util.clamp(math.floor(tonumber(s.shape) or d.shape),1,#Lfo.shapes)
      d.rate=util.clamp(math.floor(tonumber(s.rate) or d.rate),Lfo.RATE_MIN,Lfo.RATE_MAX)
      d.amount=util.clamp(math.floor(tonumber(s.amount) or d.amount),-100,100)
      d.dir=util.clamp(math.floor(tonumber(s.dir) or d.dir),1,#Lfo.dirs)
      d.mode=util.clamp(math.floor(tonumber(s.mode) or d.mode),1,#Lfo.modes)
      d.kind=util.clamp(math.floor(tonumber(s.kind) or d.kind),1,#Lfo.kinds)
      for _,k in ipairs({"atk","hld","dec","rel"}) do
        d[k]=util.clamp(math.floor(tonumber(s[k]) or d[k]),0,Lfo.ENV_MS_MAX)
      end
      d.sus=util.clamp(math.floor(tonumber(s.sus) or d.sus),0,100)
    end
    if not Lfo.can_move(t,d.target) then
      d.target=""
    end
    out[i]=d
  end
  return out
end

-- the m shortcode's value ("1:48:sin:50"): the LFO number and the settings it changes
-- ({rate=,shape=,amount=}, only those given). nil for a bad LFO number; a bad value is skipped.
function Lfo.parse_shortcode(s)
  local parts={}
  s=tostring(s)
  local div=s:find("!",1,true)~=nil and "!" or ":"
  for part in (s..div):gmatch("([^"..div.."]*)"..div) do
    table.insert(parts,part)
  end
  local n=tonumber(parts[1])
  if n==nil or n~=math.floor(n) or n<1 or n>Lfo.COUNT then
    return nil
  end
  local o={}
  local rate=tonumber(parts[2] or "")
  if rate~=nil then
    o.rate=util.clamp(math.floor(rate+0.5),Lfo.RATE_MIN,Lfo.RATE_MAX)
  end
  local shape=string.lower(parts[3] or "")
  for i,code in ipairs(Lfo.shape_codes) do
    if shape==code then
      o.shape=i
    end
  end
  local amount=tonumber(parts[4] or "")
  if amount~=nil then
    o.amount=util.clamp(amount,-100,100)
  end
  return n,o
end

function Lfo.is_env(l)
  return (l.kind or 1)>1
end

-- an envelope's level (0-1) t seconds after its note started, for drawing; len: the note's length
-- (ADSR). nil once it has finished.
function Lfo.env_value(l,t,len)
  local a,h,d,r=l.atk/1000,l.kind==3 and l.hld/1000 or 0,l.dec/1000,l.rel/1000
  local sus=l.sus/100
  local curve=function(x) return (math.exp(-4*x)-math.exp(-4))/(1-math.exp(-4)) end -- the engine's -4 curve, 1 -> 0
  if t<a then
    return a>0 and t/a or 1
  end
  t=t-a
  if l.kind<4 then
    if t<h then
      return 1
    end
    t=t-h
    return t<d and curve(t/d) or nil
  end
  local stop=math.max((len or 0)-a,0)
  local held=t<d and sus+(1-sus)*curve(t/d) or sus
  if t<stop then
    return held
  end
  local at=math.min(stop,d)
  local from=at<d and sus+(1-sus)*curve(at/d) or sus
  local rt=t-stop
  return rt<r and from*curve(rt/r) or nil
end

-- an envelope's length in seconds for the drawing: attack, hold and decay, plus a held part and the
-- release for ADSR
function Lfo.env_time(l)
  local t=(l.atk+(l.kind==3 and l.hld or 0)+l.dec)/1000
  if l.kind==4 then
    t=t+0.25+l.rel/1000
  end
  return math.max(t,0.01)
end

-- cycles per second at the current tempo
function Lfo.hz(rate)
  return clock.get_tempo()/60*24/math.max(rate,1)
end

-- "2.00Hz", or the length of one cycle when it's slow
function Lfo.speed_text(rate)
  local hz=Lfo.hz(rate)
  if hz>=1 then
    return string.format("%.1fHz",hz)
  elseif hz>=0.1 then
    return string.format("%.2fHz",hz)
  end
  return string.format("%.0fs",1/hz)
end

-- the shape at phase ph (0-1), -1..1, for drawing. The random shapes draw a fixed pattern.
local RANDOM={0.6,-0.7,0.2,0.9,-0.3}
function Lfo.shape_value(shape,ph)
  ph=ph-math.floor(ph)
  if shape==1 then
    return math.sin(2*math.pi*ph)
  elseif shape==2 then
    local q=(ph+0.25)%1
    return 1-math.abs(q*4-2)
  elseif shape==3 then
    return ph*2-1
  elseif shape==4 then
    return 1-ph*2
  elseif shape==5 then
    return ph<0.5 and 1 or -1
  elseif shape==6 or shape==7 then
    local n=#RANDOM-1
    local i=math.floor(ph*n)
    local a=RANDOM[i+1]
    if shape==6 then
      return a
    end
    local b=RANDOM[i+2]
    local f=ph*n-i
    return a+(b-a)*(0.5-0.5*math.cos(math.pi*f))
  elseif shape==8 then
    return (math.exp(5*ph)-1)/(math.exp(5)-1)*2-1
  elseif shape==9 then
    return (math.exp(5*(1-ph))-1)/(math.exp(5)-1)*2-1
  end
  return 0
end

-- An LFO's level as the engine's zlfo has it, worked out in Lua for the targets that have no engine
-- arg (midi's cc rows): -1..1 (0..1 with dir "up", and for an envelope), to be multiplied by the
-- amount and the field's range.
--   l: the LFO's settings; o: a note's m shortcode over them ({shape=,rate=,amount=}, or nil)
--   note_beat: when the track's last note started (nil: none yet); len: that note's length in seconds
--   seed: a number of its own for the random shapes
local function noise(i,seed)
  return (math.sin(i*12.9898+seed*78.233)*43758.5453)%1*2-1
end
function Lfo.level(l,o,note_beat,len,seed)
  o=o or {}
  if Lfo.is_env(l) then
    if note_beat==nil then
      return 0
    end
    local e=l
    if o.rate~=nil then
      e={} -- an envelope's m rate is its decay
      for k,x in pairs(l) do e[k]=x end
      e.dec=o.rate
    end
    local sec=(clock.get_beats()-note_beat)*clock.get_beat_sec()
    return Lfo.env_value(e,sec,len) or 0
  end
  local start=Lfo.reset_beat or 0
  if l.mode>1 then
    if note_beat~=nil and note_beat>=start then
      start=note_beat
    elseif l.mode>2 then
      return 0 -- hold, once: not started
    end
  end
  local cycles=math.max((clock.get_beats()-start)*24/math.max(o.rate or l.rate,1),0)
  local ph=cycles-math.floor(cycles)
  if l.mode>2 and cycles>=1 then
    if l.mode==4 then
      return 0 -- once: done
    end
    ph=0.9999 -- hold: the end of the cycle
    cycles=0.9999
  end
  local shape=o.shape or l.shape
  local s
  if shape==6 or shape==7 then
    local i=math.floor(cycles)
    local r1=noise(i,seed or 0)
    if shape==6 then
      s=r1
    else
      local r0=noise(i-1,seed or 0)
      s=r0+(r1-r0)*(0.5-0.5*math.cos(math.pi*ph))
    end
  else
    s=Lfo.shape_value(shape,ph)
  end
  return l.dir==2 and (s+1)/2 or s
end

-- when the transport last started, in beats (for drawing the LFO's position)
Lfo.reset_beat=0
-- the tempo the engine was told last
Lfo.tempo_sent=nil

function Lfo.transport_start()
  Lfo.reset_beat=clock.get_beats()
  engine.lfo_reset()
end

-- called from the redraw loop: tell the engine when the tempo changed (MIDI clock and Link included)
function Lfo.check_tempo()
  local bpm=clock.get_tempo()
  if Lfo.tempo_sent~=bpm then
    Lfo.tempo_sent=bpm
    engine.lfo_tempo(bpm)
    for _,t in ipairs(tracks or {}) do
      t:lfo_tempo_changed()
    end
  end
end

return Lfo
