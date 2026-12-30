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
-- the type numbers are Zyxi's, so a project goes from one to the other
TYPE_BILUN=15 -- glitch percussion: clicks, beeps, bits; a kit of eight (from Zyxi)
TYPE_HRINGIR=16 -- a struck resonator, under the number of Zyxi's hringir (a resonator on the code of Rings)
TYPE_SYNK=TYPE_INFINITEPAD -- a mono synth of sixteen oscillator models, under the infinite pad's number: where Zyxi has fletta
TYPE_FLETTA=TYPE_SYNK -- Zyxi's name for the number
TYPE_ANNAD=TYPE_MXSAMPLES -- a six-oscillator drum, as one sound or a kit of eight (from Zyxi), under mx.samples' number
ANNAD_SLOTS=8 -- the slots of a kit, annad's and bilun's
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
  -- each note has its own place left or right of the pan (track:next_place), and is tuned a little by it
  spread={label="spread",min=0,max=100,step=1,default=0,fmt=function(v) return v==0 and "off" or string.format("%d%%",v) end},
  spread_order={label="spread order",kind="option",options={"round","random"},default=1},
  voice_detune={label="voice detune",min=0,max=50,step=1,default=0,fmt=function(v) return v==0 and "off" or string.format("%d cents",v) end},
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
  slices={label="slices",min=2,max=16,step=1,default=16}, -- drum: how many cursors auto finds, and the sample view's grid of slices
  -- drum and clip: the sample's tempo. It plays at song tempo / bpm, so it keeps time.
  bpm={label="bpm",min=10,max=600,step=1,default=function() return math.floor(clock.get_tempo()) end},
  play_through={label="play through",kind="option",options={"until stop","until next slice"},default=2},
  source_note={label="source note",min=1,max=127,step=1,default=60,fmt=note_name},
  -- melodic's mode. wavetable: the file is a row of single cycles and the position says which one sounds;
  -- granular: short grains of the file around the position, between the start and end markers
  mel_mode={label="mode",kind="option",options={"sample","wavetable","granular"},default=1},
  mel_position={label="position",min=0,max=1,step=0.01,default=0,fmt=pct},
  mel_cycle={label="cycle length",kind="option",options={"256","512","1024","2048"},default=4},
  grain_size={label="grain size",min=10,max=500,step=5,default=80,fmt=ms},
  grain_density={label="density",min=1,max=100,step=1,default=20,fmt=function(v) return string.format("%d /s",math.floor(v+0.5)) end},
  grain_spray={label="spray",min=0,max=1,step=0.01,default=0,fmt=pct},
  grain_pitch={label="pitch spread",min=0,max=12,step=0.1,default=0,fmt=function(v) return string.format("%.1f st",v) end},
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
  -- synk: a mono synth of sixteen oscillator models, after the simple ones of Braids as Zyxi's fletta
  -- plays them (the engine's "synk1"-"synk16" say what timbre and color do in each). The rows keep
  -- fletta's names, so a Zyxi project's values go to them; fletta_model is Zyxi's own list of 32, kept
  -- and not shown: a project from Zyxi gets its synk_model from it (Schema.synk_from_fletta)
  synk_model={label="model",kind="option",options={"saw square","fold","buzz","square sub","saw sub","square sync","saw sync",
    "3 saw","3 square","3 triangle","3 sine","3 ring","swarm","fm","feedback fm","chaotic fm"},default=6},
  fletta_model={label="model",kind="option",options={"csaw","morph","saw square","fold","buzz","square sub","saw sub",
    "square sync","saw sync","3 saw","3 square","3 triangle","3 sine","3 ring","swarm","comb","toy","z lowpass","z peak",
    "z bandpass","z highpass","vosim","harmonics","fm","feedback fm","chaotic fm","wavetables","wave map","wave line",
    "wave x4","noise","clocked noise"},default=1},
  fletta_timbre={label="timbre",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  fletta_color={label="color",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  fletta_decay={label="decay",min=5,max=4000,step=5,default=300,exp=true,fmt=ms},
  fletta_sustain={label="sustain",min=0,max=1,step=0.01,default=0.7,fmt=pct},
  fletta_res={label="resonance",min=0,max=1,step=0.01,default=0,fmt=pct},
  -- hringir: one struck resonator (the engine's "hringir"), with four of the rows of Zyxi's hringir.
  -- Zyxi's model, odd/even spread and polyphony are kept for its projects, and not shown or heard.
  hring_model={label="model",kind="option",options={"modal","sympathetic strings","string","fm voice","chord strings","string and reverb"},default=1},
  hring_structure={label="structure",min=0,max=1,step=0.01,default=0.25,fmt=pct},
  hring_brightness={label="brightness",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  hring_damping={label="damping",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  hring_position={label="position",min=0,max=1,step=0.01,default=0.3,fmt=pct},
  hring_spread={label="odd/even spread",min=0,max=1,step=0.01,default=1,fmt=pct},
  hring_poly={label="polyphony",kind="option",options={"1","2","4"},default=3},
  -- annad (from Zyxi): a six-oscillator drum (the engine's "annad0" and "annad1" say what each does).
  -- The note sets the pitch
  annad_mode={label="mode",kind="option",options={"skin","liquid","metal"},default=1},
  -- liquid: how far above the note the pitch starts, in semitones
  annad_sweep={label="sweep",kind="option",options={"+4","+7","+12","+24"},default=4},
  annad_spread={label="spread",min=0,max=1,step=0.01,default=0.2,fmt=pct},
  annad_morph={label="morph",min=0,max=1,step=0.01,default=0,fmt=function(v)
    local names={"sine","triangle","saw","square"}
    local x=v*3
    local i=math.floor(x+0.5)
    return math.abs(x-i)<0.02 and names[i+1] or string.format("%d%%",util.round(100*v))
  end},
  annad_harmonic={label="harmonic",min=0,max=1,step=0.01,default=0.4,fmt=pct},
  annad_attack={label="attack",min=-1,max=1,step=0.01,default=0,fmt=function(v)
    local p=util.round(100*math.abs(v))
    return p==0 and "click" or ((v<0 and "noise " or "slow ")..p.."%")
  end},
  annad_decay={label="decay",min=10,max=4000,step=2,default=350,exp=true,fmt=ms},
  annad_fold={label="fold",min=0,max=1,step=0.01,default=0.15,fmt=pct},
  annad_res={label="resonance",min=0,max=1,step=0.01,default=0,fmt=pct}, -- of its low-pass (the "filter" row)
  -- annad as a kit: a pattern's digit plays one of eight slots, each with these two and the seven above
  -- (stored as "<field>_<slot>", annad_decay_3)
  annad_kit={label="kit",kind="option",options={"off","on"},default=1},
  annad_tune={label="tune",min=12,max=108,step=1,default=36,fmt=note_name},
  annad_level={label="level",min=-30,max=6,step=0.5,default=0,fmt=function(v) return string.format("%+.1f dB",v) end},
  -- bilun (from Zyxi): short digital percussion. A hit is "repeat" grains, "space" apart, each "length" long
  bilun_mode={label="mode",kind="option",options={"click","beep","noise","data","zap","buzz"},default=1},
  bilun_length={label="length",min=1,max=2000,step=1,default=30,exp=true,fmt=ms},
  bilun_shape={label="shape",min=0,max=1,step=0.01,default=0.3,fmt=pct},
  bilun_sweep={label="sweep",min=-1,max=1,step=0.01,default=0,fmt=pct}, -- the pitch falls (below 0) or rises over a grain
  bilun_repeat={label="repeat",min=1,max=16,step=1,default=1,fmt=function(v) return string.format("%d",math.floor(v+0.5)) end},
  bilun_space={label="spacing",min=5,max=250,step=1,default=30,exp=true,fmt=ms},
  bilun_crush={label="crush",min=0,max=1,step=0.01,default=0,fmt=pct},
  bilun_fault={label="fault",min=0,max=1,step=0.01,default=0,fmt=pct}, -- how much a hit differs from the last
  -- bilun as a kit: a pattern's digit plays one of eight slots, each with these three and the eight above
  bilun_kit={label="kit",kind="option",options={"off","on"},default=2},
  bilun_tune={label="tune",min=12,max=127,step=1,default=84,fmt=note_name},
  bilun_level={label="level",min=-30,max=6,step=0.5,default=0,fmt=function(v) return string.format("%+.1f dB",v) end},
  bilun_pan={label="pan",min=-1,max=1,step=0.01,default=0,fmt=pct},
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
  -- thrir (a TB-303-style bass): cutoff is the shared filter field (a note). Per note, M<slide>!<accent>
  -- turns slide and accent on (M1!1); an accented note gets the accent level. slide on the
  -- instrument: every note slides.
  thrir_wave={label="wave",kind="option",options={"saw","square"},default=1},
  thrir_res={label="resonance",min=0,max=1,step=0.01,default=0.6,fmt=pct},
  thrir_envmod={label="env mod",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  -- the cutoff moves with the note, c3 where "filter" says: at 100 % by as much as the note is above
  -- or below c3, at 0 % (as new, and what a 303 does) not at all
  thrir_keyfollow={label="key follow",min=0,max=1,step=0.01,default=0,fmt=pct},
  thrir_decay={label="decay",min=30,max=3000,step=10,default=300,exp=true,fmt=ms},
  thrir_accent={label="accent level",min=0,max=1,step=0.01,default=0.5,fmt=pct},
  thrir_acc={label="accent",kind="toggle",default=0}, -- per note only (M<slide>!1), not on the Instrument screen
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
  -- the instrument's messages this much later than the norns' own sound, for a synth that answers
  -- early next to it. Zyxi's goes sooner too (below 0); here a message can't go out before it is
  -- made, so a Zyxi project's "early" loads as 0.
  midi_timing={label="timing",min=0,max=50,step=1,default=0,fmt=function(v)
    v=math.floor(v+0.5)
    return v==0 and "0 ms" or string.format("%d ms late",v)
  end},
}
-- midi: four controllers the instrument sends by itself (from Zyxi). "cc n" is the controller's
-- number (off: none; past 127: pitch bend, where a value of 64 is no bend, then channel aftertouch),
-- "cc n value" what it is sent as: a field like any other, so an LFO or a track knob can move it.
MIDI_CCS=4
MIDI_CC_BEND=128
MIDI_CC_AFTERTOUCH=129
for n=1,MIDI_CCS do
  Schema.fields["midi_cc"..n]={label="cc "..n,min=-1,max=129,step=1,default=-1,fmt=function(v)
    return v<0 and "off" or v==MIDI_CC_BEND and "pitch bend" or v==MIDI_CC_AFTERTOUCH and "aftertouch" or string.format("%d",v)
  end}
  Schema.fields["midi_cc"..n.."_val"]={label="cc "..n.." value",min=0,max=127,step=1,default=64}
end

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

-- annad's kit: the fields of a slot, and what the eight are when new
Schema.annad_slot_fields={"annad_mode","annad_spread","annad_morph","annad_harmonic","annad_attack","annad_decay","annad_fold",
  "annad_tune","annad_level","annad_sweep"}
-- bilun's kit, the same way
Schema.bilun_slot_fields={"bilun_mode","bilun_length","bilun_shape","bilun_sweep","bilun_repeat","bilun_space","bilun_crush","bilun_fault",
  "bilun_tune","bilun_level","bilun_pan"}
-- every field a kit's slot has, of either
Schema.slot_set={}
for _,id in ipairs(Schema.annad_slot_fields) do
  Schema.slot_set[id]=true
end
for _,id in ipairs(Schema.bilun_slot_fields) do
  Schema.slot_set[id]=true
end
-- mode, length, shape, sweep, repeat, spacing, crush, fault, tune, level, pan
local BILUN_KIT={
  {1,  4,0.00,0.0,1,30,0.0,0, 98, 0, 0.0}, -- 0: a dry tick
  {2, 12,0.00,0.0,1,30,0.0,0,103,-5, 0.3}, -- 1: a high blip
  {5,220,0.45,0.0,1,30,0.0,0, 31, 0, 0.0}, -- 2: a sub thump
  {3, 25,0.10,0.0,1,30,0.0,0, 81,-5,-0.3}, -- 3: a noise hat
  {4, 90,0.45,0.0,1,30,0.2,0, 77,-5, 0.4}, -- 4: a data burst
  {6,180,0.80,0.3,1,30,0.0,0, 71,-4,-0.4}, -- 5: a ratchet that speeds up
  {2,120,0.00,0.0,1,30,0.0,0, 81,-9, 0.0}, -- 6: a test tone
  {3, 60,0.80,0.0,4,12,0.5,0, 62,-5, 0.2}, -- 7: crushed bits, four times
}
-- mode, spread, morph, harmonic, attack, decay, fold, tune, level, sweep
local ANNAD_KIT={
  {2,0.10,0.00,0.15, 0.0,350,0.20,36, 0,4}, -- 0: a kick
  {1,0.45,0.10,0.60,-0.7,220,0.30,50, 0,4}, -- 1: a snare
  {3,0.70,0.60,0.80,-0.3, 60,0.50,84,-6,4}, -- 2: a closed hat
  {3,0.70,0.60,0.80,-0.3,400,0.50,84,-6,4}, -- 3: an open hat
  {2,0.20,0.00,0.30, 0.0,400,0.15,43, 0,4}, -- 4: a low tom
  {2,0.20,0.00,0.30, 0.0,300,0.15,52, 0,4}, -- 5: a high tom
  {1,0.80,0.70,0.50,-1.0,120,0.60,62, 0,4}, -- 6: a clap
  {3,0.30,1.00,0.50, 0.0,250,0.30,69,-6,4}, -- 7: a bell
}

-- a sound at random (from Zyxi) for a kit's slot, an oilcan timbre, or an annad or bilun that is not a
-- kit: {field=value}, the fields without a slot's number. Not rolled evenly: each row has its own odds,
-- so that most rolls are of use. What sets the pitch, the level and the place stays (tune, level, pan,
-- oilcan's freq, gain and headroom), and bilun's fault. rnd: a function that gives 0..1 (math.random
-- when left out). nil: not for the type
function Schema.random_sound(t,rnd)
  rnd=rnd or math.random
  local function u() return rnd() end
  local function pick(n) return math.min(n,math.floor(u()*n)+1) end
  local v
  if t==TYPE_BILUN then
    local rep=u()<0.7 and 1 or pick(7)+1
    v={bilun_mode=pick(6),
      bilun_length=u()<0.1 and 300*4^u() or 2*150^u(), -- mostly 2-300 ms
      bilun_shape=u(),
      bilun_sweep=u()<0.6 and 0 or u()*2-1,
      bilun_repeat=rep,
      bilun_space=rep>1 and 8*10^u() or 30,
      bilun_crush=u()<0.65 and 0 or u()^2*0.9}
  elseif t==TYPE_ANNAD then
    v={annad_mode=pick(3),annad_spread=u(),annad_morph=u(),annad_harmonic=u(),
      annad_attack=u()<0.4 and 0 or u()*2-1,
      annad_decay=40*40^(u()^1.5), -- 40-1600 ms, mostly short
      annad_fold=u()^1.5,
      annad_sweep=pick(4)}
  elseif t==TYPE_OILCAN then
    local ratios={0.5,1,1.41,2,2.5,3,3.5,4,5,7}
    v={sweep_time=0.1*600^u(),
      sweep_ix=u()<0.3 and (u()*2-1)*0.05 or (u()*2-1)*0.5,
      atk=u()<0.8 and 0 or u()*0.1,
      car_rel=math.min(2,0.05*40^u()),
      mod_rel=5*40^u(),
      mod_ix=u()^1.5,
      mod_ratio=u()<0.5 and ratios[pick(#ratios)] or 0.2*60^u(),
      fb=u()<0.6 and 0 or u()^2*4,
      fold=u()<0.6 and 0 or u()^2*20,
      routing=u()}
  else
    return nil
  end
  -- each onto its row's steps, within its range
  for id,x in pairs(v) do
    local f=Schema.fields[id] or Schema.oilcan_by_id[id]
    if f.min~=nil then
      local step=f.step or 0.01
      x=math.floor(x/step+0.5)*step
      x=math.max(f.min,math.min(f.max,x))
    end
    v[id]=x
  end
  return v
end

-- Zyxi's fletta has 32 models, synk the sixteen of them it plays: a fletta model (1-32) as synk's
-- (1-16); one synk does not have: square sync
local SYNK_OF_FLETTA={[3]=1,[4]=2,[5]=3,[6]=4,[7]=5,[8]=6,[9]=7,[10]=8,[11]=9,[12]=10,[13]=11,[14]=12,[15]=13,[24]=14,[25]=15,[26]=16}
function Schema.synk_from_fletta(model)
  return SYNK_OF_FLETTA[math.floor(tonumber(model) or 0)] or 6
end

-- a kit slot's field: its name without the number, and the number: "annad_decay_3" -> "annad_decay",3
function Schema.slot_field(name)
  local base,n=(name or ""):match("^(%a+_%a+)_(%d+)$")
  if base~=nil and Schema.slot_set[base] then
    return base,tonumber(n)
  end
end

-- true when the instrument (its type, and get for its values) plays as a kit of slots: annad or bilun
-- with kit on. Its patterns are then digits 0-7, as a drum's and oilcan's are digits
function Schema.is_kit(t,get)
  local ty=Schema.types[t]
  return ty~=nil and ty.kit~=nil and get~=nil and get(ty.kit)==2
end

-- types, in screen order. Every type starts with volume. knobs are the default knob fields 1-4.
Schema.types={
  [TYPE_MXSYNTHS]={name="mx.synths",fields={"volume","mx_synths","mod1","mod2","mod3","mod4","db_sub","filter","attack","release","monophonic_release","gate_note","glide","bend","pan","spread","spread_order","voice_detune","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"filter","mod1","mod2","release"}},
  -- defaults: this type's own defaults where they differ from the field's (pads were always compressed)
  -- synk, under the infinite pad's number (Zyxi's fletta). One voice: a new note fades the one before
  -- out over the mono release. swell is the pad's own and fletta_model Zyxi's: kept, and not shown
  [TYPE_SYNK]={name="synk",fields={"volume","synk_model","fletta_timbre","fletta_color","filter","fletta_res","attack","fletta_decay","fletta_sustain","release","glide","bend","gate_note","monophonic_release","pan","compressing","compressible","send_reverb","send_delay","send_flanger","swell","fletta_model"},knobs={"fletta_timbre","fletta_color","filter","fletta_decay"},defaults={compressible=1,monophonic_release=10}},
  [TYPE_ZASSERSBY]={name="zassersby",fields={"volume","envelope_type","wavefold","fm_low_ratio","fm_high_ratio","fm_low","fm_high","pb_attack","peak","release","aux_dest","aux_env","aux_release","glide","bend","gate_note","monophonic_release","pan","spread","spread_order","voice_detune","send_reverb","send_delay","send_flanger"},knobs={"wavefold","fm_high","fm_high_ratio","peak"}},
  -- mono out of the box (mono release); mono release 0 lets notes overlap, so chords play
  [TYPE_EINRADDA]={name="einradda",fields={"volume","ein_range","ein_saw","ein_pulse","ein_pw","ein_sub","ein_sub_type","ein_noise","filter","ein_res","ein_env","ein_keyfollow","drive","attack","ein_decay","ein_sustain","release","glide","bend","gate_note","monophonic_release","pan","spread","spread_order","voice_detune","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"filter","ein_res","ein_env","ein_decay"},defaults={filter=50,release=100,monophonic_release=10}},
  [TYPE_TROM]={name="trom",fields={"volume","trom_mode","trom_sweep","trom_sweep_dir","trom_sweep_speed","trom_decay","trom_width","trom_lfo","trom_lfo_speed","trom_lfo_shape","trom_sh","bend","monophonic_release","pan","spread","spread_order","voice_detune","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"trom_sweep","trom_sweep_speed","trom_decay","trom_width"},defaults={monophonic_release=10}},
  [TYPE_OILCAN]={name="oilcan",timbres=true,fields={"volume","decimate","oil_release","filter","monophonic_release","pan","send_reverb","send_delay","send_flanger"},knobs={"oil_release","decimate","filter","pan"}},
  [TYPE_MELODIC]={name="melodic",sample=true,fields={"volume","mel_mode","mel_position","mel_cycle","grain_size","grain_density","grain_spray","grain_pitch","source_note","djfilter","drive","attack","release","monophonic_release","gate_note","gate","pan","spread","spread_order","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"djfilter","drive","attack","release"}},
  -- annad, under mx.samples' number. Its last four fields are mx.samples' own, kept and not shown
  -- a new hit cuts the one before it of the same slot (mono release)
  [TYPE_ANNAD]={name="annad",slots=true,kit="annad_kit",slot_fields=Schema.annad_slot_fields,fields={"volume","annad_kit","annad_mode","annad_sweep","annad_spread","annad_morph","annad_harmonic","annad_attack","annad_decay","annad_fold","filter","annad_res","glide","bend","monophonic_release","pan","spread","spread_order","voice_detune","compressing","compressible","send_reverb","send_delay","send_flanger","mx_sample","attack","release","gate_note"},knobs={"annad_decay","annad_harmonic","annad_fold","annad_morph"},defaults={monophonic_release=10}},
  -- hringir. Its last three fields are Zyxi's hringir's own (model, odd/even spread, polyphony): kept and not shown
  [TYPE_HRINGIR]={name="hringir",fields={"volume","hring_structure","hring_brightness","hring_damping","hring_position","bend","monophonic_release","pan","spread","spread_order","voice_detune","compressing","compressible","send_reverb","send_delay","send_flanger","hring_model","hring_spread","hring_poly"},knobs={"hring_structure","hring_brightness","hring_damping","hring_position"},defaults={compressible=1}},
  [TYPE_BILUN]={name="bilun",slots=true,kit="bilun_kit",slot_fields=Schema.bilun_slot_fields,fields={"volume","bilun_kit","bilun_mode","bilun_length","bilun_shape","bilun_sweep","bilun_repeat","bilun_space","bilun_crush","bilun_fault","monophonic_release","pan","spread","spread_order","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"bilun_shape","bilun_sweep","bilun_crush","bilun_fault"},defaults={monophonic_release=5}},
  [TYPE_DRUM]={name="drum",sample=true,fields={"volume","slices","bpm","rate","stretch","play_through","gate","djfilter","decimate","drive","compression","attack","release","pan","spread","spread_order","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"stretch","decimate","gate","djfilter"}},
  [TYPE_CROW]={name="crow",fields={"volume","crow_type","crow_gate","attack","release","crow_sustain","glide","gate_note"},knobs={"crow_sustain","glide","attack","release"}},
  -- audio (midi_audio, right under the type) off: a plain MIDI instrument, its input's fields are hidden (Schema.unused)
  [TYPE_MIDI]={name="midi",fields={"midi_audio","volume","midi_dev","midi_ch","midi_timing","gate_note","midi_cc_enable","midi_cc1","midi_cc1_val","midi_cc2","midi_cc2_val","midi_cc3","midi_cc3_val","midi_cc4","midi_cc4_val","djfilter","drive","pan","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"djfilter","drive","pan","send_reverb"}},
  -- clip: plays its loop (the sample screen's start and end markers) from the slot launch on,
  -- looping by itself; any note restarts it. bpm: the sample's tempo (speed = song tempo / bpm).
  [TYPE_CLIP]={name="clip",sample=true,fields={"volume","bpm","djfilter","decimate","attack","release","pan","spread","spread_order","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"djfilter","decimate","bpm","release"}},
  -- mono; filter: a fairly closed cutoff, so env mod is heard
  [TYPE_THRIR]={name="thrir",fields={"volume","thrir_wave","filter","thrir_res","thrir_keyfollow","thrir_envmod","thrir_decay","thrir_accent","thrir_slide","thrir_slidetime","drive","gate_note","pan","spread","spread_order","compressing","compressible","send_reverb","send_delay","send_flanger"},knobs={"filter","thrir_res","thrir_envmod","thrir_decay"},defaults={filter=48}},
}
-- the order the Instrument screen cycles through: synths, then samples and percussion, then external
for slot,row in ipairs(ANNAD_KIT) do
  for k,id in ipairs(Schema.annad_slot_fields) do
    Schema.types[TYPE_ANNAD].defaults[id.."_"..slot]=row[k]
  end
end
Schema.types[TYPE_BILUN].defaults=Schema.types[TYPE_BILUN].defaults or {}
for slot,row in ipairs(BILUN_KIT) do
  for k,id in ipairs(Schema.bilun_slot_fields) do
    Schema.types[TYPE_BILUN].defaults[id.."_"..slot]=row[k]
  end
end
Schema.type_order={TYPE_MXSYNTHS,TYPE_EINRADDA,TYPE_THRIR,TYPE_ZASSERSBY,TYPE_SYNK,TYPE_HRINGIR,TYPE_ANNAD,TYPE_BILUN,TYPE_OILCAN,TYPE_TROM,TYPE_DRUM,TYPE_MELODIC,TYPE_CLIP,TYPE_MIDI,TYPE_CROW}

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
  -- a cc row's value under its controller's number: "  cc 74"
  local cc=string.match(field or "","^midi_cc(%d)_val$")
  if cc~=nil and get~=nil and (tonumber(get("midi_cc"..cc)) or -1)>=0 then
    local num=tonumber(get("midi_cc"..cc))
    if num>=MIDI_CC_BEND then
      return num==MIDI_CC_BEND and "  pitch bend" or "  aftertouch"
    end
    return string.format("  cc %d",num)
  end
  local synth=mx_synth(t,get)
  local m=mod_index(field)
  if synth~=nil and m~=nil then
    local names=Schema.mx_mod_names[synth]
    if names~=nil and names[m] then
      return names[m]
    end
  end
  -- a slot's field, where it stands alone (a knob's row): "decay 3"
  local base,slot=Schema.slot_field(field)
  if base~=nil and f~=nil then
    return f.label.." "..slot
  end
  return f~=nil and f.label or field
end

-- true when the field does nothing for this instrument: the row is hidden, and knobs and LFOs
-- don't offer it (supersaw's mod 2; mdapiano can't bend)
-- crow with "jf" outputs: Just Friends plays its own envelope, so only volume and outputs remain
local CROW_JF_USES={volume=true,crow_type=true}
-- midi: the fields of its external input, unused while audio is off
MIDI_AUDIO_FIELDS={djfilter=true,drive=true,pan=true,compressing=true,compressible=true,send_reverb=true,send_delay=true,send_flanger=true}
-- annad: mx.samples' fields, kept for projects from before; fletta: the infinite pad's
local ANNAD_KEPT={mx_sample=true,attack=true,release=true,gate_note=true}
local FLETTA_KEPT={swell=true,fletta_model=true}
local HRINGIR_KEPT={hring_model=true,hring_spread=true,hring_poly=true}
-- annad as a kit: these are each slot's own, or (filter, resonance, glide) not there for a kit
local ANNAD_SLOTTED={filter=true,annad_res=true,glide=true,annad_sweep=true,annad_mode=true,annad_spread=true,annad_morph=true,annad_harmonic=true,annad_attack=true,annad_decay=true,annad_fold=true}
function Schema.unused(t,get,field)
  if t==TYPE_CROW and get~=nil and get("crow_type")==CROW_JF then
    return not CROW_JF_USES[field]
  end
  if t==TYPE_ANNAD then
    local kit=get~=nil and get("annad_kit")==2
    local base,slot=Schema.slot_field(field)
    if base~=nil then
      return not kit or (base=="annad_sweep" and get("annad_mode_"..slot)~=2) -- the sweep is liquid's
    end
    if field=="annad_sweep" and get~=nil and get("annad_mode")~=2 then
      return true
    end
    return ANNAD_KEPT[field]==true or (kit and ANNAD_SLOTTED[field]==true)
  end
  if t==TYPE_BILUN then
    -- as a kit the sound's rows are each slot's own; not as a kit there are no slots
    local kit=get~=nil and get("bilun_kit")==2
    if Schema.slot_field(field)~=nil then
      return not kit
    end
    return kit and Schema.slot_set[field]==true
  end
  if t==TYPE_SYNK then
    return FLETTA_KEPT[field]==true
  end
  if t==TYPE_HRINGIR then
    return HRINGIR_KEPT[field]==true
  end
  if t==TYPE_MIDI then
    -- a cc row's value while the row is off
    local n=string.match(field or "","^midi_cc(%d)_val$")
    if n~=nil then
      return get~=nil and (tonumber(get("midi_cc"..n)) or -1)<0
    end
    return MIDI_AUDIO_FIELDS[field]==true and (get==nil or get("midi_audio")==1)
  end
  if t==TYPE_MELODIC then
    -- the rows of the two other modes, each only in its mode
    local mode=get~=nil and get("mel_mode") or 1
    if field=="mel_position" then
      return mode==1
    elseif field=="mel_cycle" then
      return mode~=2
    elseif field=="grain_size" or field=="grain_density" or field=="grain_spray" or field=="grain_pitch" then
      return mode~=3
    end
    return false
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

-- the engine's makeup for an instrument, in dB (lib/Engine_zyxdrasil.sc levelMakeup and synkMakeup:
-- the same numbers, change both): how much louder it plays than before the synths were brought to
-- one loudness. lib/instrument.lua takes it off the volume of an instrument saved before that.
Schema.LEVEL=2 -- 1: before the makeup; 2: with it
local SYNK_MAKEUP={2.5,-2.5,7,0,5.5,-2.5,0.5,4,-0.5,-3.5,-5,-3,7.5,-5.5,-3,-2.5}
function Schema.level_makeup(t,values)
  if t==TYPE_EINRADDA then return 10
  elseif t==TYPE_ZASSERSBY then return 12
  elseif t==TYPE_THRIR then return 5
  elseif t==TYPE_TROM then return 1.5
  elseif t==TYPE_HRINGIR then return 3
  elseif t==TYPE_BILUN then return -4
  elseif t==TYPE_SYNK then
    return SYNK_MAKEUP[math.floor(tonumber(values~=nil and values.synk_model) or 6)] or 0
  end
  return 0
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
    if Schema.slot_set[base] then
      return Schema.fields[base]
    end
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
  if ty.slots then
    for j=1,ANNAD_SLOTS do
      for _,id in ipairs(ty.slot_fields) do
        table.insert(names,id.."_"..j)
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
-- mx.synths' j<mod>!<value>: mod 1-4 at 0-100 %, 50 the middle, as the Instrument screen shows it
function Schema.mx_mod(n,x)
  return {"mod"..util.clamp(math.floor(n),1,4),(util.clamp(x,0,100)-50)/50}
end
Schema.shortcodes={
  j={
    [TYPE_DRUM]=decimate,
    [TYPE_OILCAN]=decimate,
    [TYPE_CLIP]=decimate,
    [TYPE_SYNK]=function(x) return {{"fletta_timbre",util.clamp(x,0,100)/100}} end,
    [TYPE_HRINGIR]=function(x) return {{"hring_structure",util.clamp(x,0,100)/100}} end,
    [TYPE_ANNAD]=function(x) return {{"annad_harmonic",util.clamp(x,0,100)/100}} end,
    [TYPE_BILUN]=function(x) return {{"bilun_shape",util.clamp(x,0,100)/100}} end,
    -- mx.synths: j<mod>!<value> (j2!50: mod 2 at 50 %), read in track:play_step. A bare j50 is mod 1.
    [TYPE_MXSYNTHS]=function(x) return {Schema.mx_mod(1,x)} end,
    [TYPE_ZASSERSBY]=function(x) return {{"wavefold",util.clamp(x,0,300)/100}} end,
    [TYPE_EINRADDA]=function(x) return {{"ein_res",util.clamp(x,0,100)/100}} end,
    [TYPE_TROM]=function(x) return {{"trom_sweep",util.clamp(x,0,48)}} end,
    [TYPE_MELODIC]=function(x) return {{"mel_position",util.clamp(x,0,100)/100}} end,
  },
  i={
    default=function(x) return {{"filter",x+30},{"djfilter",util.clamp(x,-100,100)}} end,
    [TYPE_ZASSERSBY]=function(x) return {{"fm_low",util.clamp(x,0,100)/100}} end,
    [TYPE_TROM]=function(x) return {{"trom_width",util.clamp(x,0,100)/100}} end,
    [TYPE_SYNK]=function(x) return {{"fletta_color",util.clamp(x,0,100)/100}} end,
    [TYPE_HRINGIR]=function(x) return {{"hring_brightness",util.clamp(x,0,100)/100}} end,
    [TYPE_ANNAD]=function(x) return {{"annad_morph",util.clamp(x,0,100)/100}} end,
    [TYPE_BILUN]=function(x) return {{"bilun_sweep",util.clamp(x,-100,100)/100}} end,
  },
  h={default=function(x) return {{"gate",x},{"gate_note",x}} end},
  k={
    default=function(x) return {{"attack",x}} end,
    [TYPE_ZASSERSBY]=function(x) return {{"fm_high",util.clamp(x,0,100)/100}} end,
    [TYPE_HRINGIR]=function(x) return {{"hring_position",util.clamp(x,0,100)/100}} end,
    [TYPE_ANNAD]=function(x) return {{"annad_attack",util.clamp(x,-100,100)/100}} end,
    [TYPE_BILUN]=function(x) return {{"bilun_repeat",util.clamp(math.floor(x),1,16)}} end,
  },
  l={
    default=function(x) return {{"release",x},{"oil_release",util.clamp(x,0,500)/100}} end,
    [TYPE_TROM]=function(x) return {{"trom_decay",util.clamp(x,6,2500)}} end,
    [TYPE_HRINGIR]=function(x) return {{"hring_damping",util.clamp(x,0,100)/100}} end,
    [TYPE_ANNAD]=function(x) return {{"annad_decay",util.clamp(x,10,4000)}} end,
    [TYPE_BILUN]=function(x) return {{"bilun_length",util.clamp(x,1,2000)}} end,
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
    [TYPE_SYNK]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
    [TYPE_HRINGIR]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
    [TYPE_ANNAD]=function(x) return {{"bend",util.clamp(x,-200,200)/100}} end,
  },
  -- M: trom's mode, 1-6 = A-F; thrir: M<slide>!<accent>, each on above 0 (M1!1, M1 = M1!0, M!1).
  -- (":" as the divider, as it was written before, is still read)
  M={
    [TYPE_TROM]=function(x) return {{"trom_mode",util.clamp(math.floor(x),1,6)}} end,
    [TYPE_SYNK]=function(x) return {{"synk_model",util.clamp(math.floor(tonumber(x) or 1),1,16)}} end,
    [TYPE_ANNAD]=function(x) return {{"annad_mode",util.clamp(math.floor(tonumber(x) or 1),1,3)}} end,
    [TYPE_BILUN]=function(x) return {{"bilun_mode",util.clamp(math.floor(tonumber(x) or 1),1,6)}} end,
    [TYPE_THRIR]=function(x)
      local slide,accent=x,0
      if type(x)~="number" then
        local a,b=tostring(x):match("^(%-?[%d%.]*)[!:]?(%-?[%d%.]*)$")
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
  ["j.fletta_timbre"]={range="0-100"},
  ["j.hring_structure"]={range="0-100"},
  ["j.annad_harmonic"]={range="0-100"},
  ["j.bilun_shape"]={range="0-100"},
  ["i.fletta_color"]={range="0-100"},
  ["i.hring_brightness"]={range="0-100"},
  ["i.annad_morph"]={range="0-100",note="0 sine, 33 triangle,\n67 saw, 100 square"},
  ["i.bilun_sweep"]={range="-100..100",note="below 0 the pitch falls,\nabove it rises"},
  ["k.hring_position"]={range="0-100"},
  ["k.annad_attack"]={range="-100..100",note="below 0 noise, 0 a click,\nabove slow"},
  ["k.bilun_repeat"]={range="1-16"},
  ["l.hring_damping"]={range="0-100"},
  ["l.annad_decay"]={range="10-4000 ms"},
  ["l.bilun_length"]={range="1-2000 ms"},
  ["M.synk_model"]={range="1-16",note="the model, as its row\nlists them"},
  ["M.annad_mode"]={range="1-3",note="skin, liquid, metal"},
  ["M.bilun_mode"]={range="1-6",note="click, beep, noise, data,\nzap, buzz"},
  ["j.wavefold"]={range="0-300"},
  ["j.ein_res"]={range="0-100"},
  ["j.mel_position"]={range="0-100",note="wavetable, granular"},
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
  ["M.thrir_slide"]={label="slide!accent",range="0-1!0-1",note="M1 slide, M0!1 accent"},
}

-- the instrument shortcodes in the order the help page and the Instrument screen list them
Schema.shortcode_order={"j","i","k","l","h","w","u","z","Z","N","T","M"}

-- the shortcode letters that set a field for a type, e.g. "j" for mod 2 on mx.synths, "h" for hold.
-- Found by trying each code with a few values. mx.synths: j1!-j4! for mod 1-4. volume: the track's v.
local letters_cache={}
function Schema.shortcode_letters(t,field)
  local key=tostring(t)
  if letters_cache[key]==nil then
    local found={volume={"v"}}
    for _,letter in ipairs(Schema.shortcode_order) do
      local seen={}
      for _,x in ipairs({0,1,50}) do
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
    if t==TYPE_MXSYNTHS then
      for m=1,4 do
        found["mod"..m]={"j"..m.."!"}
      end
    end
    letters_cache[key]=found
  end
  return letters_cache[key][field]
end

-- codes whose value is read whole, as text (thrir's M1!1): not a random list or range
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
