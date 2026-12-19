-- instrument field schema: types, fields, defaults, shortcode maps and default knobs.
-- read by the Instrument screen (clade.lua), the sound code (track.lua) and saving.
-- ranges and defaults are copied from the old per-track params, so sounds stay the same.

local Schema={}

TYPE_MXSYNTHS=1
TYPE_EINRADDA=2 -- a small mono-style subtractive synth (was dx7, dropped; old dx7 saves load as it)
TYPE_INFINITEPAD=3
TYPE_ZASSERSBY=4
TYPE_OILCAN=5
TYPE_MELODIC=6
TYPE_MXSAMPLES=7
TYPE_TROM=8 -- one channel of a Syncussion-style drum (was tonic, dropped; old tonic saves load as it)
TYPE_DRUM=9
TYPE_CROW=10
TYPE_MIDI=11
TYPE_JF=12 -- Just Friends: now Crow's "jf" outputs; old jf saves load as crow (Instrument.loads)
TYPE_THRIR=13 -- a TB-303-style mono bass (was wsyn, dropped; old wsyn saves load as it)
TYPE_CLIP=14 -- a looping sample, like a clip in Ableton: starts when its slot launches, loops by itself
CROW_JF=3 -- crow_type "jf": notes go to Just Friends over ii instead of crow's outputs

OILCAN_NUM_TIMBERS=7

local function pct(v) return string.format("%d%%",util.round(100*v)) end
local function note_name(v) return musicutil.note_num_to_name(math.floor(v),true) end
local function ms(v) return string.format("%d ms",math.floor(v)) end
local function num2(v) return string.format("%.2f",v) end
-- mod 1-4 are stored -1..1 and shown 0-100 % (50 % = the middle, like the j shortcode)
local function modpct(v) return string.format("%d%%",util.round((v+1)*50)) end

Schema.mx_synths={"polyperc","synthy","casio","icarus","epiano","toshiya","malone","kalimba","mdapiano","dreadpiano","aaaaaa","triangles","bigbass","supersaw"}

-- kind: "num" (default), "option" (stored as index, options is a list or a function returning one),
-- "toggle" (stored as 0/1)
Schema.fields={
  volume={label="volume",min=-48,max=12,step=0.1,default=0,fmt=function(v) return string.format("%.1f dB",v) end},
  filter={label="filter",min=24,max=135,step=0.5,default=135,fmt=note_name},
  -- melodic, drum, clip and midi (external input): a DJ filter, one knob with no resonance. 0 is off,
  -- below 0 low-pass, above 0 high-pass; at +-100 the cutoff is at the far end (20 Hz / 20 kHz)
  djfilter={label="filter",min=-100,max=100,step=1,default=0,fmt=function(v)
    v=util.round(v)
    if v==0 then
      return "off"
    end
    return (v<0 and "LP " or "HP ")..math.abs(v).."%"
  end},
  pan={label="pan",min=-1,max=1,step=0.01,default=0,fmt=num2},
  attack={label="attack",min=5,max=2000,step=5,default=5,exp=true,fmt=ms},
  release={label="release",min=5,max=2000,step=5,default=200,exp=true,fmt=ms},
  monophonic_release={label="mono release",min=0,max=2000,step=10,default=0,fmt=ms},
  gate_note={label="hold",min=0,max=384,step=1,default=0,fmt=function(v) return v==0 and "full" or string.format("%d pls",math.floor(v)) end},
  gate={label="gate",min=0,max=100,step=1,default=100,fmt=function(v) return string.format("%d%%",v) end},
  drive={label="drive",min=0,max=1,step=0.01,default=0,fmt=pct},
  compression={label="compression",min=0,max=1,step=0.01,default=0,fmt=pct},
  compressing={label="compressing",kind="toggle",default=0},
  compressible={label="compressible",kind="toggle",default=0},
  send_reverb={label="reverb send",min=0,max=1,step=0.01,default=0,fmt=pct},
  send_delay={label="delay send",min=0,max=1,step=0.01,default=0,fmt=pct},
  send_flanger={label="flanger send",min=0,max=1,step=0.01,default=0,fmt=pct},
  decimate={label="decimate",min=0,max=1,step=0.01,default=0,fmt=pct},
  rate={label="rate",min=-2,max=2,step=0.01,default=1,fmt=function(v) return string.format("%s%2.0f%%",v>-0.001 and "+" or "",v*100) end},
  stretch={label="stretch",min=0,max=5,step=0.01,default=0,fmt=pct},
  slices={label="slices",min=2,max=16,step=1,default=16}, -- drum: how many cursors auto finds, and CTRL+G's grid
  -- drum and clip: the sample's tempo. It plays at song tempo / bpm, so it keeps time.
  bpm={label="bpm",min=10,max=600,step=1,default=function() return math.floor(clock.get_tempo()) end},
  play_through={label="play through",kind="option",options={"until stop","until next slice"},default=2},
  source_note={label="source note",min=1,max=127,step=1,default=60,fmt=note_name},
  swell={label="swell",min=0.1,max=2,step=0.01,default=1,fmt=pct},
  mx_sample={label="sample set",kind="option",options=function() return mx_sample_options or {"none"} end,default=1},
  mx_synths={label="synth",kind="option",options=Schema.mx_synths,default=1},
  mod1={label="mod 1",min=-1,max=1,step=0.02,default=0,fmt=modpct},
  mod2={label="mod 2",min=-1,max=1,step=0.02,default=0,fmt=modpct},
  mod3={label="mod 3",min=-1,max=1,step=0.02,default=0,fmt=modpct},
  mod4={label="mod 4",min=-1,max=1,step=0.02,default=0,fmt=modpct},
  db_sub={label="sub volume",min=-48,max=12,step=0.1,default=-6,fmt=function(v) return string.format("%.1f dB",v) end},
  glide={label="glide",min=0,max=1000,step=1,default=0,fmt=ms},
  envelope_type={label="envelope type",kind="option",options={"lpg","sustain"},default=1},
  wavefold={label="wavefold",min=0,max=3,step=0.01,default=0,fmt=num2},
  fm_low_ratio={label="fm low ratio",min=0.1,max=1,step=0.01,default=0.5,fmt=num2},
  fm_high_ratio={label="fm high ratio",min=1,max=10,step=0.01,default=3,fmt=num2},
  fm_low={label="fm low",min=0,max=1,step=0.01,default=0,fmt=num2},
  fm_high={label="fm high",min=0,max=1,step=0.01,default=0,fmt=num2},
  pb_attack={label="pb attack",min=3,max=8000,step=10,default=40,exp=true,fmt=ms},
  peak={label="peak",min=100,max=10000,step=10,default=10000,exp=true,fmt=function(v) return string.format("%d Hz",math.floor(v)) end},
  aux_dest={label="aux destination",kind="option",options={"wavefold","fm low","fm high","pitch"},default=1},
  aux_env={label="aux envelope",min=0,max=1,step=0.01,default=0,fmt=num2},
  aux_release={label="aux decay",min=5,max=2000,step=5,default=200,exp=true,fmt=ms},
  oil_release={label="release macro",min=0,max=5,step=0.01,default=1,fmt=function(v) return string.format("%.2fx",v) end},
  -- bend: a live pitch offset (einradda, zassersby), for small bends and vibrato through the LFOs
  bend={label="bend",min=-2,max=2,step=0.01,default=0,fmt=function(v) return string.format("%+.2f st",v) end},
  -- einradda: saw, pulse, sub and noise into a 4-pole ladder filter, one ADSR for filter and amp
  ein_range={label="range",kind="option",options={"16'","8'","4'","2'"},default=2},
  ein_saw={label="saw",min=0,max=1,step=0.01,default=1,fmt=pct},
  ein_pulse={label="pulse",min=0,max=1,step=0.01,default=0,fmt=pct},
  ein_pw={label="pulse width",min=0.05,max=0.5,step=0.01,default=0.5,fmt=pct},
  ein_sub={label="sub",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  ein_sub_type={label="sub type",kind="option",options={"-1 oct","-2 oct","-2 oct 25%"},default=1},
  ein_noise={label="noise",min=0,max=1,step=0.01,default=0,fmt=pct},
  ein_res={label="resonance",min=0,max=1,step=0.01,default=0.3,fmt=pct},
  ein_env={label="env amount",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  ein_keyfollow={label="key follow",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  ein_decay={label="decay",min=5,max=4000,step=5,default=300,exp=true,fmt=ms},
  ein_sustain={label="sustain",min=0,max=1,step=0.01,default=0.4,fmt=pct},
  -- trom (after the SY0.5): the note sets the pitch, and the filter follows it
  trom_mode={label="mode",kind="option",options={"A 1 osc","B fm","C mix","D hit sweep","E fm+noise","F noise"},default=1},
  trom_sweep={label="sweep",min=0,max=48,step=0.5,default=12,fmt=function(v) return v==0 and "off" or string.format("%.1f st",v) end},
  trom_sweep_dir={label="sweep dir",kind="option",options={"down","up"},default=1},
  trom_sweep_speed={label="sweep speed",min=5,max=4000,step=5,default=250,exp=true,fmt=ms},
  trom_decay={label="decay",min=6,max=2500,step=2,default=400,exp=true,fmt=ms},
  trom_width={label="width",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  trom_lfo={label="lfo depth",min=0,max=12,step=0.05,default=0,fmt=function(v) return v==0 and "off" or string.format("%.2f st",v) end},
  trom_lfo_speed={label="lfo speed",min=0.4,max=50,step=0.1,default=6,exp=true,fmt=function(v) return string.format("%.1f Hz",v) end},
  trom_lfo_shape={label="lfo shape",kind="option",options={"triangle","square"},default=1},
  trom_sh={label="s/h",kind="toggle",default=0},
  -- thrir (a TB-303-style bass): cutoff is the shared filter field (a note). Per note, M<slide>:<accent>
  -- turns slide and accent on (M1:1); an accented note gets the accent level. slide on the
  -- instrument: every note slides.
  thrir_wave={label="wave",kind="option",options={"saw","square"},default=1},
  thrir_res={label="resonance",min=0,max=1,step=0.01,default=0.6,fmt=pct},
  thrir_envmod={label="env mod",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  thrir_decay={label="decay",min=30,max=3000,step=10,default=300,exp=true,fmt=ms},
  thrir_accent={label="accent level",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  thrir_acc={label="accent",kind="toggle",default=0}, -- per note only (M<slide>:1), not on the Instrument screen
  thrir_slide={label="slide",kind="toggle",default=0},
  thrir_slidetime={label="slide time",min=10,max=1000,step=1,default=60,exp=true,fmt=ms},
  crow_type={label="outputs",kind="option",options={"1+2","3+4","jf"},default=1},
  crow_gate={label="2nd output",kind="option",options={"envelope","gate"},default=2},
  crow_sustain={label="sustain",min=0,max=10,step=0.1,default=10,fmt=function(v) return string.format("%.1f V",v) end},
  midi_dev={label="device",kind="option",options=function() return midi_device_list or {"none"} end,default=1},
  midi_ch={label="channel",min=1,max=16,step=1,default=1},
  midi_cc_enable={label="send cc",kind="toggle",default=1}, -- off: the notes' j<cc>!<value> codes aren't sent
  -- an external instrument: the synth the MIDI goes to comes back in on these norns inputs and plays
  -- through the track (filter, drive, pan, sends, sidechain, volume, mute, meter)
  -- stereo only: it takes both inputs, and the Mixer's audio in is off while it runs
  midi_audio={label="audio",kind="option",options={"off","in L+R"},default=1},
}

-- oilcan timbre fields, stored in an instrument as "<field>_<timbre>" (e.g. freq_3)
Schema.oilcan_fields={
  {id="freq",label="freq",min=5,max=10000,step=1,default=115,exp=true,fmt=function(v) return string.format("%d Hz",math.floor(v)) end},
  {id="sweep_time",label="sweep time",min=0.001,max=100,step=0.1,default=0.10,fmt=function(v) return string.format("%.2f%%",v) end},
  {id="sweep_ix",label="sweep index",min=-1,max=1,step=0.01,default=0.04,fmt=num2},
  {id="atk",label="attack",min=0,max=1,step=0.01,default=0,fmt=function(v) return string.format("%.2f s",v) end},
  {id="car_rel",label="release",min=0.01,max=3,step=0.01,default=0.5,fmt=function(v) return string.format("%.2f s",v) end},
  {id="mod_rel",label="mod release",min=0.1,max=200,step=1,default=100,fmt=function(v) return string.format("%d%%",math.floor(v)) end},
  {id="mod_ix",label="mod level",min=0,max=1,step=0.01,default=0,fmt=num2},
  {id="mod_ratio",label="mod ratio",min=0.001,max=32,step=0.01,default=1,fmt=num2},
  {id="fb",label="feedback",min=0,max=10,step=0.05,default=0,fmt=num2},
  {id="fold",label="fold",min=0,max=100,step=0.5,default=0,fmt=function(v) return string.format("%.1fx",v) end},
  {id="headroom",label="headroom",min=0.001,max=1,step=0.01,default=1,fmt=num2},
  {id="gain",label="gain",min=0,max=10,step=0.05,default=1,fmt=function(v) return string.format("%.2fx",v) end},
  {id="routing",label="routing",min=0,max=1,step=0.01,default=0.1,fmt=num2},
}
Schema.oilcan_by_id={}
for _,f in ipairs(Schema.oilcan_fields) do
  Schema.oilcan_by_id[f.id]=f
end

-- types, in screen order. Every type starts with volume. knobs are the default knob fields 1-4.
Schema.types={
  [TYPE_MXSYNTHS]={name="mx.synths",fields={"volume","mx_synths","mod1","mod2","mod3","mod4","db_sub","filter","attack","release","monophonic_release","gate_note","glide","bend","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"filter","mod1","mod2","release"}},
  -- defaults: this type's own defaults where they differ from the field's (pads were always compressed)
  [TYPE_INFINITEPAD]={name="infinite pad",fields={"volume","swell","filter","attack","release","gate_note","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"swell","filter","attack","release"},defaults={compressible=1}},
  [TYPE_ZASSERSBY]={name="zassersby",fields={"volume","envelope_type","wavefold","fm_low_ratio","fm_high_ratio","fm_low","fm_high","pb_attack","peak","release","aux_dest","aux_env","aux_release","glide","bend","gate_note","monophonic_release","pan","send_reverb","send_delay","send_flanger"},knobs={"wavefold","fm_high","fm_high_ratio","peak"}},
  -- mono out of the box (mono release); mono release 0 lets notes overlap, so chords play
  [TYPE_EINRADDA]={name="einradda",fields={"volume","ein_range","ein_saw","ein_pulse","ein_pw","ein_sub","ein_sub_type","ein_noise","filter","ein_res","ein_env","ein_keyfollow","drive","attack","ein_decay","ein_sustain","release","glide","bend","gate_note","monophonic_release","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"filter","ein_res","ein_env","ein_decay"},defaults={filter=50,release=100,monophonic_release=10}},
  [TYPE_TROM]={name="trom",fields={"volume","trom_mode","trom_sweep","trom_sweep_dir","trom_sweep_speed","trom_decay","trom_width","trom_lfo","trom_lfo_speed","trom_lfo_shape","trom_sh","bend","monophonic_release","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"trom_sweep","trom_sweep_speed","trom_decay","trom_width"},defaults={monophonic_release=10}},
  [TYPE_OILCAN]={name="oilcan",timbres=true,fields={"volume","decimate","oil_release","filter","monophonic_release","pan","send_reverb","send_delay","send_flanger"},knobs={"oil_release","decimate","filter","pan"}},
  [TYPE_MELODIC]={name="melodic",sample=true,fields={"volume","source_note","djfilter","drive","attack","release","monophonic_release","gate_note","gate","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"djfilter","drive","attack","release"}},
  [TYPE_MXSAMPLES]={name="mx.samples",fields={"volume","mx_sample","attack","release","gate_note","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"attack","release","pan","send_reverb"}},
  [TYPE_DRUM]={name="drum",sample=true,fields={"volume","slices","bpm","rate","stretch","play_through","gate","djfilter","decimate","drive","compression","attack","release","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"stretch","decimate","gate","djfilter"}},
  [TYPE_CROW]={name="crow",fields={"volume","crow_type","crow_gate","attack","release","crow_sustain","glide","gate_note"},knobs={"crow_sustain","glide","attack","release"}},
  -- audio (midi_audio, right under the type) off: a plain MIDI instrument, its input's fields are hidden (Schema.unused)
  [TYPE_MIDI]={name="midi",fields={"midi_audio","volume","midi_dev","midi_ch","gate_note","midi_cc_enable","djfilter","drive","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"djfilter","drive","pan","send_reverb"}},
  -- clip: plays its loop (the sample screen's start and end markers) from the slot launch on,
  -- looping by itself; any note restarts it. bpm: the sample's tempo (speed = song tempo / bpm).
  [TYPE_CLIP]={name="clip",sample=true,fields={"volume","bpm","djfilter","decimate","attack","release","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"djfilter","decimate","bpm","release"}},
  -- mono; filter: a fairly closed cutoff, so env mod is heard
  [TYPE_THRIR]={name="thrir",fields={"volume","thrir_wave","filter","thrir_res","thrir_envmod","thrir_decay","thrir_accent","thrir_slide","thrir_slidetime","drive","gate_note","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"filter","thrir_res","thrir_envmod","thrir_decay"},defaults={filter=48}},
}
-- the order the Instrument screen cycles through: synths, then samples and percussion, then external
Schema.type_order={TYPE_MXSYNTHS,TYPE_EINRADDA,TYPE_THRIR,TYPE_ZASSERSBY,TYPE_INFINITEPAD,TYPE_MXSAMPLES,TYPE_OILCAN,TYPE_TROM,TYPE_DRUM,TYPE_MELODIC,TYPE_CLIP,TYPE_MIDI,TYPE_CROW}

-- the sample kind of a type: how its sample screen works (drum: slices, melodic: 4 markers and a
-- back-and-forth loop, clip: a loop's start and end), nil for types without a sample
function Schema.sample_kind(t)
  if t==TYPE_DRUM then
    return "drum"
  elseif t==TYPE_MELODIC then
    return "melodic"
  elseif t==TYPE_CLIP then
    return "clip"
  end
  return nil
end

-- what mod 1-4 do in each mx.synths synth (the Instrument screen, knobs, LFO page and help show these
-- names); false: the synth doesn't use it
Schema.mx_mod_names={
  polyperc={"pulse width","cutoff","drive","detune"},
  synthy={"stereo","lowcut","resonance","detune"},
  casio={"artifacts","phasing","resonance","detune"},
  icarus={"feedback","delay time","pulse width","detune"},
  epiano={"trem depth","tine mix","fm index","trem speed"},
  toshiya={"detune","klank","lowcut","chorus"},
  malone={"detune speed","filter","resonance","detune"},
  kalimba={"stereo","vibrato rate","vibrato depth","tone mix"},
  mdapiano={"stereo","vibrato rate","vibrato depth","tuning"},
  dreadpiano={"string decay","noise tone","filter width","detune"},
  aaaaaa={"voice","vowel","detune","resonance"},
  triangles={"bellow","crush","detune","vibrato"},
  bigbass={"distortion","lowcut","resonance","detune"},
  supersaw={"mix",false,"resonance","detune"},
}

-- the mx.synths synth name an instrument plays; get(field) reads its values
local function mx_synth(t,get)
  if t~=TYPE_MXSYNTHS or get==nil then
    return nil
  end
  return Schema.mx_synths[get("mx_synths")] or Schema.mx_synths[1]
end
local function mod_index(field)
  return tonumber(string.match(field or "","^mod(%d)$"))
end

-- a field's label for an instrument of type t (get(field) reads its values): mod 1-4 of mx.synths
-- take the synth's names
function Schema.label_for(t,get,field)
  local f=Schema.field(field)
  local synth=mx_synth(t,get)
  local m=mod_index(field)
  if synth~=nil and m~=nil then
    local names=Schema.mx_mod_names[synth]
    if names~=nil and names[m] then
      return names[m]
    end
  end
  return f~=nil and f.label or field
end

-- true when the field does nothing for this instrument: the row is hidden, and knobs and LFOs
-- don't offer it (supersaw's mod 2; mdapiano can't bend)
-- crow with "jf" outputs: Just Friends plays its own envelope, so only volume and outputs remain
local CROW_JF_USES={volume=true,crow_type=true}
-- midi: the fields of its external input, unused while audio is off
MIDI_AUDIO_FIELDS={djfilter=true,drive=true,pan=true,compressing=true,compressible=true,send_reverb=true,send_delay=true,send_flanger=true}
function Schema.unused(t,get,field)
  if t==TYPE_CROW and get~=nil and get("crow_type")==CROW_JF then
    return not CROW_JF_USES[field]
  end
  if t==TYPE_MIDI then
    return MIDI_AUDIO_FIELDS[field]==true and (get==nil or get("midi_audio")==1)
  end
  local synth=mx_synth(t,get)
  if synth==nil then
    return false
  end
  local m=mod_index(field)
  if m~=nil then
    local names=Schema.mx_mod_names[synth]
    return names~=nil and names[m]==false
  end
  return field=="bend" and synth=="mdapiano"
end

-- a value as text for this instrument: Schema.format, plus aaaaaa's voice at 0 % ("auto": follows
-- the note) and mdapiano's tuning in its lower half ("off": it only uses the upper half)
function Schema.format_for(t,get,field,v)
  local synth=mx_synth(t,get)
  if v~=nil and synth=="aaaaaa" and field=="mod1" and v<=-0.99 then
    return "auto"
  elseif v~=nil and synth=="mdapiano" and field=="mod4" and v<=0 then
    return "off"
  end
  return Schema.format(Schema.field(field),v)
end

function Schema.type_name(t)
  return Schema.types[t]~=nil and Schema.types[t].name or "?"
end

-- the field definition for a name, including oilcan timbre fields like "freq_3"
function Schema.field(name)
  if name==nil then
    return nil
  end
  if Schema.fields[name]~=nil then
    return Schema.fields[name]
  end
  local base=name:match("^(.-)_%d+$")
  if base~=nil then
    return Schema.oilcan_by_id[base]
  end
end

function Schema.options(f)
  if type(f.options)=="function" then
    return f.options()
  end
  return f.options or {}
end

function Schema.default(f)
  if type(f.default)=="function" then
    return f.default()
  end
  return f.default
end

function Schema.range(f)
  if f.kind=="toggle" then
    return 0,1
  elseif f.kind=="option" then
    return 1,math.max(1,#Schema.options(f))
  end
  return f.min,f.max
end

function Schema.clamp(f,v)
  if f==nil or type(v)~="number" then
    return v
  end
  local lo,hi=Schema.range(f)
  v=util.clamp(v,lo,hi)
  if f.kind=="option" or f.kind=="toggle" then
    v=math.floor(v+0.5)
  end
  return v
end

-- one or more steps; coarse is 10 steps (or one option)
function Schema.delta(f,v,d,coarse)
  if f.kind=="option" or f.kind=="toggle" then
    return Schema.clamp(f,v+d)
  end
  local step=f.step or 1
  if f.exp then
    step=math.max(step,math.abs(v)*0.03)
  end
  if coarse then
    step=step*10
  end
  local nv=v+d*step
  if f.step~=nil then
    nv=util.round(nv,f.step)
  end
  return Schema.clamp(f,nv)
end

function Schema.format(f,v)
  if f==nil then
    return tostring(v)
  end
  if v==nil then
    return "-"
  end
  if f.kind=="toggle" then
    return v==1 and "yes" or "no"
  elseif f.kind=="option" then
    return tostring(Schema.options(f)[v] or v)
  elseif f.fmt~=nil then
    return f.fmt(v)
  end
  if math.floor(v)==v then
    return tostring(math.floor(v))
  end
  return string.format("%.2f",v)
end

-- every field name an instrument of this type stores, in screen order
function Schema.field_names(t)
  local names={}
  local ty=Schema.types[t]
  if ty==nil then
    return names
  end
  for _,name in ipairs(ty.fields) do
    table.insert(names,name)
  end
  if ty.timbres then
    for j=1,OILCAN_NUM_TIMBERS do
      for _,f in ipairs(Schema.oilcan_fields) do
        table.insert(names,f.id.."_"..j)
      end
    end
  end
  return names
end

function Schema.defaults(t)
  local v={}
  for _,name in ipairs(Schema.field_names(t)) do
    v[name]=Schema.default(Schema.field(name))
  end
  local ty=Schema.types[t]
  for name,x in pairs(ty~=nil and ty.defaults or {}) do
    if v[name]~=nil then
      v[name]=x
    end
  end
  return v
end

-- fields that always take the new type's default when an instrument changes type
Schema.type_defaults={"compressing","compressible"}

function Schema.knob(field)
  local f=Schema.field(field)
  if f==nil then
    return {}
  end
  local lo,hi=Schema.range(f)
  return {field=field,min=lo,max=hi}
end

function Schema.default_knobs(t)
  local knobs={}
  local ty=Schema.types[t]
  for k=1,4 do
    if ty~=nil and ty.knobs[k]~=nil then
      knobs[k]=Schema.knob(ty.knobs[k])
    else
      knobs[k]={}
    end
  end
  return knobs
end

-- shortcode -> list of {field,value} for a type. "default" applies to types without their own entry.
local function decimate(x) return {{"decimate",util.clamp(x,0,100)/100}} end
Schema.shortcodes={
  j={
    [TYPE_DRUM]=decimate,
    [TYPE_OILCAN]=decimate,
    [TYPE_CLIP]=decimate,
    [TYPE_INFINITEPAD]=function(x) return {{"swell",util.clamp(x,0,200)/100}} end,
    [TYPE_MXSYNTHS]=function(x)
      x=util.clamp(x,0,400)
      local i=math.floor((x-1)/100)+1
      i=i<1 and 1 or i
      x=x-(i-1)*100
      return {{"mod"..i,(x-50)/50}}
    end,
    [TYPE_ZASSERSBY]=function(x) return {{"wavefold",util.clamp(x,0,300)/100}} end,
    [TYPE_EINRADDA]=function(x) return {{"ein_res",util.clamp(x,0,100)/100}} end,
    [TYPE_TROM]=function(x) return {{"trom_sweep",util.clamp(x,0,48)}} end,
  },
  i={
    default=function(x) return {{"filter",x+30},{"djfilter",util.clamp(x,-100,100)}} end,
    [TYPE_ZASSERSBY]=function(x) return {{"fm_low",util.clamp(x,0,100)/100}} end,
    [TYPE_TROM]=function(x) return {{"trom_width",util.clamp(x,0,100)/100}} end,
  },
  h={default=function(x) return {{"gate",x},{"gate_note",x}} end},
  k={
    default=function(x) return {{"attack",x}} end,
    [TYPE_ZASSERSBY]=function(x) return {{"fm_high",util.clamp(x,0,100)/100}} end,
  },
  l={
    default=function(x) return {{"release",x},{"oil_release",util.clamp(x,0,500)/100}} end,
    [TYPE_TROM]=function(x) return {{"trom_decay",util.clamp(x,6,2500)}} end,
  },
  w={default=function(x) return {{"pan",x/100}} end},
  u={default=function(x) return {{"rate",x/100}} end},
  z={default=function(x) return {{"send_reverb",x/100}} end},
  Z={default=function(x) return {{"send_delay",x/100}} end},
  N={default=function(x) return {{"glide",util.clamp(x,0,1000)}} end},
  -- T: tune, in cents (shortcode values are whole numbers)
  T={
    [TYPE_MXSYNTHS]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
    [TYPE_ZASSERSBY]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
    [TYPE_EINRADDA]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
    [TYPE_TROM]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
  },
  -- M: trom's mode, 1-6 = A-F; thrir: M<slide>:<accent>, each on above 0 (M1:1, M1 = M1:0, M:1)
  M={
    [TYPE_TROM]=function(x) return {{"trom_mode",util.clamp(math.floor(x),1,6)}} end,
    [TYPE_THRIR]=function(x)
      local slide,accent=x,0
      if type(x)~="number" then
        local a,b=tostring(x):match("^(%-?[%d%.]*):?(%-?[%d%.]*)$")
        slide=a~=nil and tonumber(a) or 0
        accent=b~=nil and tonumber(b) or 0
      end
      return {{"thrir_slide",slide>0 and 1 or 0},{"thrir_acc",accent>0 and 1 or 0}}
    end,
  },
}

-- what to type for each shortcode, by "<letter>.<field>", for the Pattern screen help (CTRL+H).
-- Keep in step with Schema.shortcodes above. label replaces the field's label, note adds a line under it.
Schema.shortcode_hints={
  ["j.decimate"]={range="0-100"},
  ["j.swell"]={range="0-200"},
  ["j.wavefold"]={range="0-300"},
  ["j.ein_res"]={range="0-100"},
  ["j.trom_sweep"]={range="0-48",note="semitones"},
  ["i.filter"]={range="0-105",note="cutoff note = i+30"},
  ["i.djfilter"]={range="-100..100",note="below 0 LP, above HP"},
  ["i.fm_low"]={range="0-100"},
  ["i.trom_width"]={range="0-100"},
  ["h.gate"]={range="0-100 %"},
  ["h.gate_note"]={label="hold",range="0-384",note="pls, 0 = full note"},
  ["k.attack"]={range="5-2000 ms"},
  ["k.fm_high"]={range="0-100"},
  ["l.release"]={range="5-2000 ms"},
  ["l.oil_release"]={label="release",range="0-500"},
  ["l.trom_decay"]={range="6-2500 ms"},
  ["w.pan"]={range="-100..100"},
  ["u.rate"]={range="-200..200 %"},
  ["z.send_reverb"]={label="reverb",range="0-100"},
  ["Z.send_delay"]={label="delay",range="0-100"},
  ["N.glide"]={range="0-1000 ms"},
  ["T.bend"]={label="tune",range="-200..200",note="cents"},
  ["M.trom_mode"]={range="1-6",note="A-F"},
  ["M.thrir_slide"]={label="slide:accent",range="0-1:0-1",note="M1 slide, M0:1 accent"},
}

-- the instrument shortcodes in the order the help page and the Instrument screen list them
Schema.shortcode_order={"j","i","k","l","h","w","u","z","Z","N","T","M"}

-- the shortcode letters that set a field for a type, e.g. "j" for mod 2 on mx.synths, "h" for hold.
-- Found by trying each code with a few values (j picks mod 1-4 by range). volume: the track's v.
local letters_cache={}
function Schema.shortcode_letters(t,field)
  local key=tostring(t)
  if letters_cache[key]==nil then
    local found={volume={"v"}}
    for _,letter in ipairs(Schema.shortcode_order) do
      local seen={}
      for _,x in ipairs({0,1,50,101,201,301}) do
        local ok,targets=pcall(Schema.shortcode,t,letter,x)
        for _,target in ipairs(ok and targets or {}) do
          local name=target[1]
          if not seen[name] then
            seen[name]=true
            found[name]=found[name] or {}
            table.insert(found[name],letter)
          end
        end
      end
    end
    letters_cache[key]=found
  end
  return letters_cache[key][field]
end

-- codes whose value is read whole, as text (thrir's M1:1): not a random list or range
Schema.text_shortcodes={M={[TYPE_THRIR]=true}}
function Schema.takes_text(t,letter)
  local tx=Schema.text_shortcodes[letter]
  return tx~=nil and tx[t]==true
end

function Schema.shortcode(t,letter,x)
  local sc=Schema.shortcodes[letter]
  if sc==nil or (type(x)~="number" and not (type(x)=="string" and Schema.takes_text(t,letter))) then
    return nil
  end
  local fn=sc[t] or sc.default
  if fn==nil then
    return nil
  end
  return fn(x)
end

return Schema
