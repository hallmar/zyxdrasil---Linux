local track={}

STATE_VTERM=1
STATE_SAMPLE=2
STATE_LOADSCREEN=3

-- TYPE_* numbers and OILCAN_NUM_TIMBERS live in lib/instrument_schema.lua

-- live fields: they change notes already sounding. Per type, each live field maps to the engine
-- args it sets, sent with engine.track_set(track, arg, value). Every other field is read once,
-- when a note starts. A shortcode on a note sets that note only and locks those args for it.
-- (m, the LFO shortcode, is the exception: the LFOs are the track's; see track:lfo_shortcodes.)
local function hz(v) return musicutil.note_num_to_freq(v) end
-- the DJ filter (melodic, drum, clip, midi's external input): -100..100 % to the engine's -1..1
local function dj(v) return util.clamp(v or 0,-100,100)/100 end
local function ratio(v) return 2^(v/12) end -- semitones -> frequency ratio
local function arg_fn(name,conv)
  return function(t,v) return {{name,conv~=nil and conv(v) or v}} end
end
local function with_common(m)
  m.volume=function(t) return {{"vol",util.dbamp(t:db())}} end
  m.pan=arg_fn("pan")
  m.send_reverb=arg_fn("sendreverb")
  m.send_delay=arg_fn("senddelay")
  m.send_flanger=arg_fn("sendflanger")
  return m
end
local function with_compression(m)
  m.compressing=arg_fn("compressing")
  m.compressible=arg_fn("compressible")
  return m
end
-- release: an envelope reads its release time when the note lets go, so a change while a note is
-- held still applies to it (types whose release starts at note off)
local function with_release(m)
  m.release=arg_fn("release",function(v) return v/1000 end)
  return m
end
local LIVE={
  [TYPE_MXSYNTHS]=with_release(with_compression(with_common{
    filter=arg_fn("lpf",hz),
    mod1=arg_fn("mod1"),mod2=arg_fn("mod2"),mod3=arg_fn("mod3"),mod4=arg_fn("mod4"),
    db_sub=arg_fn("sub",util.dbamp),
    bend=arg_fn("bend"),
  })),
  [TYPE_INFINITEPAD]=with_release(with_compression(with_common{})), -- its filter sweep is set when the note starts
  [TYPE_ZASSERSBY]=with_release(with_common{
    wavefold=arg_fn("waveFolds"),
    fm_low=arg_fn("fm1Amount"),fm_high=arg_fn("fm2Amount"),
    fm_low_ratio=arg_fn("fm1Ratio"),fm_high_ratio=arg_fn("fm2Ratio"),
    peak=arg_fn("peak"),
    bend=arg_fn("pitchBendRatio",ratio),
    aux_env=arg_fn("auxEnvAmt"),
    aux_dest=function(t,v)
      return {{"auxEnvFold",v==1 and 1 or 0},{"auxEnvfm1",v==2 and 1 or 0},{"auxEnvfm2",v==3 and 1 or 0},{"auxEnvhz",v==4 and 1 or 0}}
    end,
  }), -- release: ASR envelope only, the LPG one starts its decay right away
  [TYPE_EINRADDA]=with_release(with_compression(with_common{
    filter=arg_fn("cutoff"), -- as a note: the filter envelope and key follow add semitones to it
    ein_res=arg_fn("res"),ein_env=arg_fn("envamt"),ein_keyfollow=arg_fn("keyfollow"),
    ein_saw=arg_fn("saw"),ein_pulse=arg_fn("pulse"),ein_pw=arg_fn("pw"),
    ein_sub=arg_fn("sub"),ein_sub_type=arg_fn("subtype",function(v) return v-1 end),ein_noise=arg_fn("noise"),
    drive=arg_fn("drive"),bend=arg_fn("bend"),
  })),
  -- thrir: decay is read when a note starts (a slide keeps the envelope it has)
  [TYPE_THRIR]=with_compression(with_common{
    filter=arg_fn("cutoff"), -- as a note: the filter envelope adds semitones to it
    thrir_res=arg_fn("res"),thrir_envmod=arg_fn("envmod"),thrir_accent=arg_fn("acclevel"),
    thrir_wave=arg_fn("wave",function(v) return v-1 end),drive=arg_fn("drive"),
  }),
  [TYPE_TROM]=with_compression(with_common{
    trom_mode=arg_fn("mode",function(v) return v-1 end),
    trom_width=arg_fn("width"),trom_sweep=arg_fn("sweep"),
    trom_sweep_dir=arg_fn("sweepdir",function(v) return v-1 end),
    trom_lfo=arg_fn("lfodepth"),trom_lfo_speed=arg_fn("lfospeed"),
    trom_lfo_shape=arg_fn("lfoshape",function(v) return v-1 end),
    trom_sh=arg_fn("sh"),bend=arg_fn("bend"),
  }), -- decay and sweep speed are read when the hit starts
  [TYPE_OILCAN]=with_common{
    filter=arg_fn("lpf",hz),
    decimate=arg_fn("decimate"),
  },
  [TYPE_MELODIC]=with_release(with_compression(with_common{
    djfilter=arg_fn("filter",dj),
    drive=arg_fn("drive"),
  })),
  [TYPE_DRUM]=with_release(with_compression(with_common{
    djfilter=arg_fn("filter",dj),
    drive=arg_fn("drive"),
    compression=arg_fn("compression"),
    decimate=arg_fn("decimate"),
    -- the playback rate the engine gets at note start (sample.lua and slice_on), from the live rate
    rate=function(t,v)
      return {{"rate",clock.get_tempo()/t:val("bpm")*v*2^(params:get(t.id.."pitch")/12)/(1+t:val("stretch"))}}
    end,
  })),
  [TYPE_MXSAMPLES]=with_release(with_compression(with_common{})),
  -- clip: its speed follows the tempo (track:lfo_tempo_changed sends it again when the tempo moves)
  [TYPE_CLIP]=with_release(with_compression(with_common{
    djfilter=arg_fn("filter",dj),
    decimate=arg_fn("decimate"),
    bpm=function(t,v) return {{"rate",clock.get_tempo()/v}} end,
  })),
  -- midi: its external input (audio on), see track:ext_update
  [TYPE_MIDI]=with_compression(with_common{
    djfilter=arg_fn("filter",dj),
    drive=arg_fn("drive"),
  }),
}
local LIVE_GAP=0.02 -- seconds between two sends of one engine arg; the last value always gets there
-- types whose notes are held in the engine and released with engine.note_off(track, note)
local HELD_TYPES={[TYPE_MXSYNTHS]=true,[TYPE_ZASSERSBY]=true,[TYPE_OILCAN]=true}

KNOB_COUNT=4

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

function track:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function track:init()
  self.throws={} -- FX throws held: send field -> {source -> true} (track:throw)
  self.PtnStart=nil --index of which pattern slot we started playing
  self.CurrentPtn=nil--index of the current pattern playing
  self.cfgPtn=nil -- current pattern to be played
  self.queuedPtn=nil
  self.queuedRow=nil -- row queued with CTRL+SPACE, plays next instead of the follow action
  self.play_count=0 -- how many times the current pattern has played (for follow "after")
  self.pc_row=nil -- the row whose MIDI program change was sent; nil = send at the next pattern start
  self.tempo_row=nil -- the row whose pattern tempo was set; nil = set it at the next pattern start
  self.swing_wait={} -- steps held back by swing: {left=pulses to go, t=the step's notes}
  self.br=nil -- beat repeat while on: {len=,start=,phase=,ptn=,missed_start=} (track:beat_repeat)
  self.PlayIndex=0 --keeps track of how much is done of the pattern.
  self.last_note=0
  -- live values sent to the engine: the last per arg (sends that change nothing are skipped),
  -- when it went, and the newest one waiting because the last send was too recent
  self.live_sent={} -- by engine arg; numbers 1-4 are the LFOs' centres
  self.live_time={}
  self.live_pending={}
  -- the note being played: its shortcode values (over), the engine args those lock, its note shift
  self.over=nil
  self.locked="-"
  self.note_pitch=nil
  self.shortcode_reverb=false -- a note's reverb shortcode keeps the reverb on while the track plays
  -- the engine's 4 LFOs of this track (lib/lfo.lua): the field each moves (field -> LFO number),
  -- the settings sent last, and when the last note started (for drawing the LFO page)
  self.lfo_slot_of={}
  self.lfo_sent={}
  self.lfo_note_beat=nil
  -- the last note's m shortcodes: LFO number -> {rate=,shape=,amount=}, until the next note
  self.lfo_over=nil
  -- for the Instrument screen: the last note's shortcode values, shown until that note ends
  self.shown_over=nil
  self.shown_until=0

  self.lseq=lseq_:new{id=self.id}

  -- the live sound: a copy of the loaded instrument's values (track.v), rebuilt at every pattern start.
  -- Until a pattern with an instrument plays, the track uses mx.synths defaults.
  self.loaded_inst=0
  self.v_type=TYPE_MXSYNTHS
  self.v=schema.defaults(TYPE_MXSYNTHS)
  self.knob_touched={false,false,false,false}

  -- clip: whether the track's loop is playing in the engine; the slot it was started for (a new
  -- slot restarts it, the same one looping doesn't); pending: start it on this pulse
  self.clip_on=false
  self.clip_row=nil
  self.clip_pending=false
  self.jf_on=false -- Just Friends was put in synth mode (crow's "jf" outputs)
  self.ext_input=0 -- a MIDI instrument's external input running in the engine: 0 none, 1 in L, 2 in R, 3 in L+R

  -- notes still sounding, so they can be released when the instrument changes
  self.held_notes={}
  self.held_slices={}
  self.midi_notes={}

  -- track params: the only per-track params. Everything else lives in the instrument.
  params:add_group("TRACK "..self.id,14+BEAT_REPEAT_COUNT)
  params:add{type="control",id=self.id.."db",name="track volume (v)",
    controlspec=controlspec.new(-48,12,"lin",0.1,-6,"dB",0.1/60),
    action=function(v) self:push_live("volume") end}
  params:add{type="control",id=self.id.."probability",name="probability (q)",
    controlspec=controlspec.new(0,100,"lin",1,100,"%",1/100)}
  params:add{type="control",id=self.id.."pitch",name="note (n)",
    controlspec=controlspec.new(-24,24,"lin",0.1,0,"",0.1/48),
    formatter=function(param) return string.format("%s%2.1f",param:get()>-0.01 and "+" or "",param:get()) end}
  params:add{type="control",id=self.id.."transpose",name="transpose (y)",
    controlspec=controlspec.new(-127,127,"lin",1,0,"",1/254),
    formatter=function(param) return string.format("%s%2.0f",param:get()>-0.01 and "+" or "",param:get()) end}

  self.note_cache={}
  self.scale_notes={}
  for i=1,127 do
    table.insert(self.scale_notes,i)
  end
  self.scale_names={"chromatic"}
  for i=1,#musicutil.SCALES do
    table.insert(self.scale_names,string.lower(musicutil.SCALES[i].name))
  end
  params:add{type="option",id=self.id.."scale_mode",name="scale mode",
    options=self.scale_names,default=1,
  action=function() self:scale_build() end}
  params:add{type="number",id=self.id.."root_note",name="root note",
    min=0,max=127,default=0,formatter=function(param) return musicutil.note_num_to_name(param:get(),false) end,
  action=function() self:scale_build() end}

  params:add{type="binary",name="mute",id=self.id.."mute",behavior="toggle",action=function(v)
    -- a playing clip goes silent but keeps its place in the loop (other notes just stop coming);
    -- an external input goes silent
    if self.clip_on or self.ext_input>0 then
      engine.track_set(self.id,"mute",v)
    end
  end}
  params:add_number(self.id.."mute_group","mute group",1,10,self.id)

  -- retrig hold (drum only): while held, each hit retriggers "activated retrig" extra times.
  -- The id stays activate_dnr so existing MIDI mappings keep working.
  params:add_number(self.id.."retrig_add","activated retrig",0,32,0)
  params:add{type="binary",name="retrig hold",id=self.id.."activate_dnr",behavior="momentary"}

  -- beat repeat lengths (the grid's SHIFT layer: row r of this track's column), in pulses
  for r=1,BEAT_REPEAT_COUNT do
    params:add{type="number",id=self.id.."repeat"..r,name="repeat "..r,min=1,max=BEAT_REPEAT_MAX,
      default=BEAT_REPEAT_DEFAULTS[r],formatter=function(param) return beat_repeat_name(param:get()) end}
  end
  -- each time the slice comes round again: this much quieter (dB), and this much higher or lower
  -- (semitones, - down), adding up from one repeat to the next
  params:add{type="number",id=self.id.."repeat_decay",name="repeat decay",min=0,max=24,default=0,
    formatter=function(param) return param:get()==0 and "off" or ("-"..param:get().." dB") end}
  params:add{type="number",id=self.id.."repeat_pitch",name="repeat pitch",min=-12,max=12,default=0,
    formatter=function(param) local v=param:get() return v==0 and "off" or string.format("%+d st",v) end}

  -- macro knobs: MIDI-mappable, each instrument says which field each knob controls
  for k=1,KNOB_COUNT do
    params:add{type="control",id=self.id.."knob"..k,name="knob "..k,
      controlspec=controlspec.new(0,1,"lin",0.01,0,"",0.01),
      formatter=function(param)
        local a=self:knob_assign(k)
        if a==nil or a.field==nil then
          return string.format("%d%% (none)",util.round(param:get()*100))
        end
        local get=function(field) return self:val(field) end
        return schema.label_for(self.v_type,get,a.field)..": "..schema.format_for(self.v_type,get,a.field,self:knob_value(k,param:get()))
      end,
      action=function(x) self:knob_moved(k) end}
    -- knob positions are never saved in the project
    if params.set_save~=nil then
      params:set_save(self.id.."knob"..k,false)
    end
  end

  -- shortcodes are per note, like a tracker: they set the note they are on and nothing else
  -- (see track:begin_note). v is a volume offset in dB for the note; q n y replace the track's
  -- probability, note and transpose for that note only. The track params themselves don't change.

  -- add playback functions for each kind of engine. They read track.v (with the note's shortcode
  -- values on top) and the track params.
  local V=function(field) return self:val(field) end
  self.play_fn={}
  -- spliced sample
  self.play_fn[TYPE_DRUM]={
    note_on=function(d,mods)
      if d.note_to_emit==nil then
        do return end
      end
      local smp=self:sample()
      if smp==nil or not smp.loaded then
        do return end
      end
      local id=self.id.."_"..d.note_to_emit
      self.held_slices[id]="slice"
      smp:play{
        on=true,
        id=id,
        v=self:note_values(),
        main_db=0, -- the track's volume goes live as vol; db is this note's offset
        vol=self:vol(),
        locked=self.locked,
        ci=(d.note_to_emit-1)%math.max(#smp.cursors,1)+1,
        db=mods.v or 0,
        pan=V("pan"),
        duration=d.duration_scaled,
        rate=clock.get_tempo()/V("bpm")*V("rate"),
        watch=smp:watch_id(),
        retrig=(util.clamp((mods.x or 1)-1,0,30) or 0)+params:get(self.id.."retrig_add")*params:get(self.id.."activate_dnr"),
        pitch=self:pitch(),
        gate=V("gate")/100,
      }
    end,
  }
  -- melodic sample
  self.play_fn[TYPE_MELODIC]={
    note_on=function(d,mods)
      if d.note_to_emit==nil then
        do return end
      end
      local smp=self:sample()
      if smp==nil or not smp.loaded then
        do return end
      end
      local id=self.id.."_"..d.note_to_emit
      self.held_slices[id]="melodic"
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      smp:play{
        on=true,
        id=id,
        v=self:note_values(),
        main_db=0,
        vol=self:vol(),
        locked=self.locked,
        db=mods.v or 0,
        pitch=d.note_to_emit-V("source_note")+self:pitch(),
        duration=duration,
        retrig=util.clamp((mods.x or 1)-1,0,30) or 0,
        watch=smp:watch_id(),
        gate=V("gate")/100,
      }
    end,
  }
  -- clip: the loop starts when its slot launches (track:clip_launch). Any note restarts it from the
  -- loop's start, with that note's shortcodes (v for its volume).
  self.play_fn[TYPE_CLIP]={
    note_on=function(d,mods)
      self.clip_pending=false -- a note on the slot's first pulse is the start
      self:clip_start(mods.v or 0)
    end,
  }
  -- mx.samples
  self.play_fn[TYPE_MXSAMPLES]={
    note_on=function(d,mods)
      if V("mx_sample")==1 or mx_sample_options==nil or mx_sample_options[V("mx_sample")]==nil then
        do return end
      end
      local folder=_path.audio.."mx.samples/"..mx_sample_options[V("mx_sample")]
      local note=d.note_to_emit+self:pitch()
      local velocity=util.clamp(util.linlin(-48,12,0,127,self:db()+(mods.v or 0)),1,127)
      local amp=util.dbamp(mods.v or 0) -- the track's volume goes live as vol
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      engine.mx(folder,note,velocity,amp,V("pan"),V("attack")/1000,V("release")/1000,duration,
        V("compressible"),V("compressing"),V("send_reverb"),V("send_flanger"),V("send_delay"),tostring(self.id),self:vol(),self.locked)
    end,
  }
  -- mx.synths
  self.play_fn[TYPE_MXSYNTHS]={
    note_off=function(d)
      local note=d.note_to_emit+self:pitch()
      engine.note_off(self.id,note)
    end,
    note_on=function(d,mods)
      local synth=schema.mx_synths[V("mx_synths")] or schema.mx_synths[1]
      local note=d.note_to_emit+self:pitch()
      if self.last_note==0 then
        self.last_note=note
      end
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      local retrig=util.clamp((mods.x or 1)-1,0,30) or 0
      self.held_notes[math.floor(note)]=true
      engine.mx_synths(synth,note,0,V("db_sub"),V("pan"),V("attack")/1000,V("release")/1000,
        V("mod1"),V("mod2"),V("mod3"),V("mod4"),
        duration,V("compressible"),V("compressing"),V("send_reverb"),V("filter"),V("monophonic_release")/1000,self.id,0,retrig,(mods.v or 0),V("send_delay"),self.last_note,V("glide")/1000,V("bend"),
        self:vol(),self.locked)
      self.last_note=note
    end,
  }

  -- Passersby
  self.play_fn[TYPE_ZASSERSBY]={
    note_off=function(d)
      local note=d.note_to_emit+self:pitch()
      engine.note_off(self.id,note)
    end,
    note_on=function(d,mods)
      local note=d.note_to_emit+self:pitch()
      if self.last_note==0 then
        self.last_note=note
      end
      local aux_dest=V("aux_dest")
      local fold_dest=aux_dest==1 and 1 or 0
      local fm1_dest=aux_dest==2 and 1 or 0
      local fm2_dest=aux_dest==3 and 1 or 0
      local hz_dest=aux_dest==4 and 1 or 0
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      local retrig=util.clamp((mods.x or 1)-1,0,30) or 0
      self.held_notes[math.floor(note)]=true
      engine.passersby_note_on(V("envelope_type"),note,(mods.v or 0),V("peak"),V("pan"),V("pb_attack")/1000,V("release")/1000,0,
        V("wavefold"),V("fm_low_ratio"),V("fm_high_ratio"),V("fm_low"),V("fm_high"),V("glide")/1000,
        duration,V("compressible"),V("compressing"),V("send_reverb"),V("filter"),V("monophonic_release")/1000,self.id,0,retrig,V("send_delay"),
        V("aux_env"),V("aux_release")/1000,fold_dest,fm1_dest,fm2_dest,hz_dest,self.last_note,ratio(V("bend")),self:vol(),self.locked)
      self.last_note=note
    end,
  }

  -- einradda: range shifts the note by octaves (8' = as written)
  local function einradda_note(d)
    return d.note_to_emit+self:pitch()+(V("ein_range")-2)*12
  end
  self.play_fn[TYPE_EINRADDA]={
    note_off=function(d)
      engine.note_off(self.id,einradda_note(d))
    end,
    note_on=function(d,mods)
      local note=einradda_note(d)
      if self.last_note==0 then
        self.last_note=note
      end
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      local retrig=util.clamp((mods.x or 1)-1,0,30) or 0
      self.held_notes[math.floor(note)]=true
      engine.einradda_note_on(self.id,note,self.last_note,(mods.v or 0),V("glide")/1000,V("bend"),duration,
        V("ein_saw"),V("ein_pulse"),V("ein_pw"),V("ein_sub"),V("ein_sub_type")-1,V("ein_noise"),
        V("filter"),V("ein_res"),V("ein_env"),V("ein_keyfollow"),V("drive"),
        V("attack")/1000,V("ein_decay")/1000,V("ein_sustain"),V("release")/1000,V("pan"),
        V("compressible"),V("compressing"),V("send_reverb"),V("send_delay"),V("monophonic_release")/1000,retrig,
        self:vol(),self.locked)
      self.last_note=note
    end,
  }

  -- thrir: a TB-303-style mono bass. M<slide>:<accent> on a note (M1:1, M1, M0:1), like the 303's
  -- step switches. slide (or the instrument's slide): the note glides in from the one before over
  -- the slide time, without starting the envelopes again, as long as that one still sounds.
  -- accent: louder, with a brighter, snappier filter envelope, by the accent level.
  self.play_fn[TYPE_THRIR]={
    note_off=function(d)
      engine.note_off(self.id,d.note_to_emit+self:pitch())
    end,
    note_on=function(d,mods)
      local note=d.note_to_emit+self:pitch()
      if self.last_note==0 then
        self.last_note=note
      end
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      -- the next note slides into this one: held until it comes (and 30 ms more, so the gate is still
      -- open when it does), whatever the hold
      local gap=self:thrir_slide_gap(d,self.step_ptn)
      if gap~=nil then
        duration=math.max(duration,gap/24*clock.get_beat_sec()+0.03)
      end
      self.held_notes[math.floor(note)]=true
      engine.thrir_note_on(self.id,note,self.last_note,(mods.v or 0),V("thrir_slide"),V("thrir_slidetime")/1000,
        V("thrir_wave")-1,V("filter"),V("thrir_res"),V("thrir_envmod"),V("thrir_decay")/1000,V("thrir_acc"),V("thrir_accent"),
        V("drive"),duration,V("pan"),V("compressible"),V("compressing"),V("send_reverb"),V("send_delay"),
        self:vol(),self.locked)
      self.last_note=note
    end,
  }

  -- trom: one hit at the note's pitch. It ends by itself (decay), so it isn't a held note.
  -- v (dB) is how hard the hit is: its level, and in mode D its pitch drop (v0 = 0.75, v6 = full).
  self.play_fn[TYPE_TROM]={
    note_on=function(d,mods)
      local note=d.note_to_emit+self:pitch()
      local db=mods.v or 0
      local retrig=util.clamp((mods.x or 1)-1,0,30) or 0
      engine.trom_note_on(self.id,note,db,util.clamp((db+18)/24,0,1),V("bend"),V("trom_mode")-1,V("trom_width"),
        V("trom_sweep"),V("trom_sweep_dir")-1,V("trom_sweep_speed")/1000,V("trom_decay")/1000,
        V("trom_lfo"),V("trom_lfo_speed"),V("trom_lfo_shape")-1,V("trom_sh"),V("pan"),
        V("compressible"),V("compressing"),V("send_reverb"),V("send_delay"),V("monophonic_release")/1000,
        retrig,d.duration_scaled,self:vol(),self.locked)
    end,
  }

  -- oilcan: timbre p (1-7) is chosen by the note
  local function oilcan_note(p,level,amp_db,duration,retrig)
    local T=function(id) return V(id.."_"..p) end
    local freq=util.clamp(T("freq")+self:pitch(),5,10000)
    local car_rel=T("car_rel")*V("oil_release")
    local amp=T("gain")*util.dbamp(amp_db)
    engine.oilcan_note_on(freq,T("atk"),T("fb"),T("sweep_time"),T("sweep_ix"),T("mod_ratio"),T("mod_rel"),T("mod_ix"),car_rel,T("fold"),amp,T("routing"),V("pan"),T("headroom"),level,
      duration,V("compressible"),V("compressing"),V("send_reverb"),V("filter"),V("monophonic_release")/1000,self.id,0,retrig,V("send_delay"),p,V("decimate"),
      self:vol(),self.locked)
  end
  self.play_fn[TYPE_OILCAN]={
    note_off=function(d)
      local note=d.note_to_emit+self:pitch()
      engine.note_off(self.id,note)
    end,
    note_on=function(d,mods)
      if d.note_to_emit==nil then
        do return end
      end
      local p=util.clamp((d.note_to_emit-1)%7+1,1,7)
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      local retrig=util.clamp((mods.x or 1)-1,0,30) or 0
      self.held_notes[math.floor(d.note_to_emit+self:pitch())]=true
      oilcan_note(p,1,(mods.v or 0),duration,retrig) -- the track's volume goes live as vol
    end,
    preview=function(p)
      if p==nil then
        do return end
      end
      oilcan_note(util.clamp(p,1,7),0,0,V("gate_note")/24*clock.get_beat_sec(),0)
    end,
  }

  -- infinite pad
  self.play_fn[TYPE_INFINITEPAD]={
    note_on=function(d,mods)
      local note=d.note_to_emit+self:pitch()
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      engine.note_on(note,
        -- the track's volume goes live as vol; v here is 0-100 (0-10 dB up), and a beat repeat's
        -- decay (folded into v for the others) comes off after that
        util.clamp(((mods.v or 0)-(self.br_db or 0))/10,0,10)+(self.br_db or 0),
        V("attack")/1000,
        V("release")/1000,
        duration,
        V("swell"),V("send_reverb"),
      V("pan"),V("filter"),V("send_flanger"),self.id,V("send_delay"),
      V("compressible"),V("compressing"),self:vol(),self.locked)
    end,
  }
  -- crow
  self.play_fn[TYPE_CROW]={
    last_note=0,
    note_off=function(d,mods)
      if V("crow_type")==CROW_JF then
        do return end -- Just Friends plays its own envelope
      end
      local note=d.note_to_emit+self:pitch()
      if self.play_fn[TYPE_CROW].last_note~=note then
        do return end
      end
      local i=(V("crow_type")-1)*2+1
      if V("crow_gate")==1 then
        crow.output[i+1].action=string.format("{to(0.001,%3.3f,exponential)}",V("release")/1000)
        crow.output[i+1]()
      else
        crow.output[i+1].volts=0
      end
    end,
    note_on=function(d,mods)
      if V("crow_type")==CROW_JF then
        self:jf_note(d,mods)
        do return end
      end
      local gate_mode=V("crow_gate")
      local i=(V("crow_type")-1)*2+1
      local level=util.linlin(-48,12,0,10,self:db()+(mods.v or 0))
      local note=d.note_to_emit+self:pitch()
      self.play_fn[TYPE_CROW].last_note=note
      local duration=V("gate_note")/24*clock.get_beat_sec()
      duration=duration>0 and duration or d.duration_scaled
      local attack=V("attack")/1000
      local release=V("release")/1000
      local sustain=V("crow_sustain")

      crow.output[i].slew=V("glide")/1000
      if level>0 then
        local crow_asl=string.format("{to(%3.3f,%3.3f,logarithmic), to(%3.3f,%3.3f,exponential), to(0,%3.3f)}",level,attack,sustain,duration,release)
        local crow_trigger=string.format("{to(10,0), to(%1.1f,%3.3f), to(0,0)}",sustain,duration/10)
        crow.output[i+1].action=gate_mode==1 and crow_asl or crow_trigger
        crow.output[i].volts=(note-24)/12
        crow.output[i+1]()
      end

      if mods.x~=nil and mods.x>1 then
        level=util.linlin(-48,12,0,10,self:db()+(mods.v or 0)*(i+1))
        if level>0 then
          crow.output[i+1].volts=0
          local crow_trigger=string.format("times(%1.0f,{to(%3.3f,%3.3f,logarithmic), to(%3.3f,%3.3f,exponential), to(0,%3.3f)})",mods.x,sustain,2/1000,sustain,duration/10,2/1000)
          local crow_asl=string.format("times(%1.0f,{to(%3.3f,%3.3f,logarithmic), to(%3.3f,%3.3f,exponential), to(0,%3.3f)})",mods.x,level,attack,sustain,duration,release)
          crow.output[i+1].action=gate_mode==1 and crow_asl or crow_trigger
          crow.output[i+1]()
        end
      end
    end,
  }



  -- midi device
  self.play_fn[TYPE_MIDI]={
    note_on=function(d,mods)
      local dev=V("midi_dev")
      local ch=V("midi_ch")
      if dev==1 or midi_device[dev]==nil then
        do return end
      end
      -- with audio on, volume is the input's level: the velocity only follows the note's v
      local vel_db=self.ext_input>0 and 0 or self:db()
      local vel=util.linlin(-48,12,0,127,vel_db+(mods.v or 0))
      local note=d.note_to_emit+self:pitch()
      local trigs=mods.x or 1
      local duration=V("gate_note")
      d.duration=duration>0 and duration or d.duration
      local duration_scaled=V("gate_note")/24*clock.get_beat_sec()
      d.duration_scaled=duration_scaled>0 and duration_scaled or d.duration_scaled

      -- the note's j<cc>!<value> codes, in the order written, before the note (send cc on)
      if V("midi_cc_enable")==1 then
        for _,c in ipairs(mods.cc or {}) do
          midi_device[dev].cc(c[1],c[2],ch)
        end
      end
      if vel>0 and self.ext_input>0 then
        engine.lfo_trig(self.id)
      end
      if vel>0 then
        midi_device[dev].note_on(note,vel,ch)
        self.midi_notes[note]={device=dev,ch=ch,duration=util.round(d.duration/trigs)}
      end

      -- TODO use debouncing
      if trigs>1 then
        clock.run(function()
          for i=2,trigs do
            clock.sleep(d.duration_scaled/trigs)
            midi_device[dev].note_off(note,0,ch)
            vel=util.linlin(-48,12,0,127,vel_db+(mods.v or 0)*(i+1))
            if vel>0 then
              midi_device[dev].note_on(d.note_to_emit,vel,ch)
              self.midi_notes[note]={device=dev,ch=ch,duration=util.round(d.duration/trigs)}
            end
          end
        end)
      end
    end,
  }

end

-- the instrument type the track is playing
function track:type()
  return self.v_type
end

-- a value to play with: the note's shortcode value, else track.v, else the schema default
-- (the type doesn't have the field)
function track:val(field)
  local v=self.over~=nil and self.over[field] or nil
  if v==nil then
    v=self.v[field]
  end
  if v==nil then
    local f=schema.field(field)
    v=f~=nil and schema.default(f) or 0
  end
  return self:thrown(field,v)
end

-- FX throws: while one is held, the track's delay or reverb send is at least the throw level
-- (FX screen: "delay throw", "reverb throw"). Never saved; letting go brings the send back.
local THROW_PARAM={send_delay="delay_throw",send_reverb="reverb_throw"}

-- kind "delay" or "reverb"; source: who holds it ("key", "grid"), so two holders don't end each other
function track:throw(kind,source,on)
  local field="send_"..kind
  if THROW_PARAM[field]==nil then
    return
  end
  local held=self.throws[field] or {}
  local was=next(held)~=nil
  held[source]=on and true or nil
  self.throws[field]=next(held)~=nil and held or nil
  if was~=self:throwing(field) then
    self:push_live(field)
    if field=="send_reverb" then
      check_reverb() -- push_live does too, but only once the track has played
    end
  end
end

function track:throwing(field)
  return self.throws[field]~=nil
end

-- the value a send field has with a throw held
function track:thrown(field,v)
  if self.throws[field]==nil or params.lookup[THROW_PARAM[field]]==nil then
    return v
  end
  return math.max(v or 0,params:get(THROW_PARAM[field])/100)
end

-- track.v with the note's shortcode values on top (for sample.lua, which reads a table)
function track:note_values()
  if self.over==nil then
    return self.v
  end
  local v={}
  for k,x in pairs(self.v) do
    v[k]=x
  end
  for k,x in pairs(self.over) do
    v[k]=x
  end
  return v
end

-- loudness: track volume + instrument volume
function track:db()
  return params:get(self.id.."db")+self:val("volume")
end

-- the live track volume the engine multiplies every voice by
function track:vol()
  return util.dbamp(self:db())
end

-- the note shift: the note's n shortcode, else the track's note param
function track:pitch()
  return (self.note_pitch or params:get(self.id.."pitch"))+(self.br_pitch or 0)
end

-- a note is about to play: its shortcodes become values for this note only (self.over), and the
-- engine args those live fields set are locked for it, so knobs and edits leave it alone
function track:begin_note(mods)
  local over=nil
  for letter,x in pairs(mods) do
    if schema.shortcodes[letter]~=nil then
      local v=tonumber(x)
      if v==nil and schema.takes_text(self.v_type,letter) then
        v=tostring(x) -- read whole (thrir's M1:1)
      end
      local ok,targets=pcall(schema.shortcode,self.v_type,letter,v)
      if ok and targets~=nil then
        for _,t in ipairs(targets) do
          over=over or {}
          local f=schema.field(t[1])
          over[t[1]]=f~=nil and schema.clamp(f,t[2]) or t[2]
        end
      end
    end
  end
  self.over=over
  self.note_pitch=tonumber(mods.n)
  local locked={}
  local seen={}
  local map=LIVE[self.v_type] or {}
  for field,_ in pairs(over or {}) do
    if map[field]~=nil then
      for _,kv in ipairs(map[field](self,over[field])) do
        if not seen[kv[1]] then
          seen[kv[1]]=true
          table.insert(locked,kv[1])
        end
      end
    end
    -- per-note args an LFO could move (attack, glide...): the note keeps its own value
    local tg=lfo_.target(self.v_type,field)
    if tg~=nil and not seen[tg.arg] then
      seen[tg.arg]=true
      table.insert(locked,tg.arg)
    end
  end
  self.locked=#locked>0 and table.concat(locked,",") or "-"
  self:lfo_shortcodes(mods.m)
  if over~=nil and (over.send_reverb or 0)>0 and not self.shortcode_reverb then
    self.shortcode_reverb=true
    check_reverb()
  end
end

-- a note's m shortcodes change the track's LFOs; a note without one sets them back. The LFOs are
-- shared by the track, so this moves them under every note still ringing there too.
function track:lfo_shortcodes(list)
  local over=nil
  for _,s in ipairs(list or {}) do
    local n,o=lfo_.parse_shortcode(s)
    if n~=nil then
      over=over or {}
      over[n]=over[n] or {}
      for k,x in pairs(o) do
        over[n][k]=x
      end
    end
  end
  local inst=instruments[self.loaded_inst]
  if inst==nil or (over==nil and self.lfo_over==nil) then
    return
  end
  self.lfo_over=over
  self:apply_lfos(inst)
end

-- remember the note's shortcode values for the Instrument screen, for as long as the note lasts
-- (its hold, else its length in the pattern; at least a quarter second so it can be seen)
function track:show_note(d,mods)
  local shown=nil
  for field,x in pairs(self.over or {}) do
    shown=shown or {}
    shown[field]=x
  end
  if tonumber(mods.v)~=nil then
    shown=shown or {}
    shown.volume=self:val("volume")+tonumber(mods.v)
  end
  self.shown_over=shown
  if shown~=nil then
    local hold=self:val("gate_note")/24*clock.get_beat_sec()
    local length=hold>0 and hold or (d.duration_scaled or 0)
    self.shown_until=util.time()+math.max(length,0.25)
  end
end

-- the value the track is playing a field with, for the Instrument screen: a sounding note's
-- shortcode value, else track.v (knob moves and edits, until the next pattern start)
function track:sounding(field)
  if self.shown_over~=nil and self.shown_over[field]~=nil and util.time()<self.shown_until then
    return self.shown_over[field]
  end
  return self.v[field]
end

function track:end_note()
  self.over=nil
  self.note_pitch=nil
  self.br_pitch=nil
  self.br_db=nil
  self.locked="-"
end

-- change one live value (knobs, instrument edits). Lasts until the next pattern start.
function track:set(field,value)
  local f=schema.field(field)
  if f~=nil then
    value=schema.clamp(f,value)
  end
  self.v[field]=value
  self:push_live(field)
end

-- send a live field to the engine for every voice the track has sounding
function track:push_live(field)
  if self.v==nil then
    return
  end
  if field=="send_reverb" then
    check_reverb()
  elseif field=="send_flanger" then
    check_flanger()
  end
  self:push_args(field)
end

function track:push_args(field)
  local slot=self.lfo_slot_of[field]
  if slot~=nil and lfo_.target(self.v_type,field)~=nil then
    self:send_live(slot,{self:lfo_center(field)})
    return
  end
  if self.v_type==TYPE_MIDI and self.ext_input==0 then
    return
  end
  local map=LIVE[self.v_type]
  if map==nil or map[field]==nil then
    return
  end
  local val=self.v[field]
  if self.throws[field]~=nil then
    val=self:thrown(field,val) -- a send with a throw held, and back without
  end
  if val==nil and field~="volume" then
    return
  end
  for _,kv in ipairs(map[field](self,val)) do
    self:send_live(kv[1],kv[2])
  end
end

-- one engine arg. A send that changes nothing is skipped; sends closer than LIVE_GAP wait, and the
-- newest waiting value goes out with flush_live (called 15 times a second)
local function same(a,b)
  if type(a)=="table" and type(b)=="table" then
    for i=1,#a do
      if a[i]~=b[i] then
        return false
      end
    end
    return #a==#b
  end
  return a==b
end

function track:send_live(k,v)
  if same(self.live_sent[k],v) then
    self.live_pending[k]=nil
    return
  end
  local now=util.time()
  if self.live_time[k]~=nil and now-self.live_time[k]<LIVE_GAP then
    self.live_pending[k]=v
    return
  end
  self.live_pending[k]=nil
  self.live_sent[k]=v
  self.live_time[k]=now
  if type(k)=="number" then
    engine.lfo_center(self.id,k,v[1],v[2],v[3],v[4])
  else
    engine.track_set(self.id,k,v)
  end
end

function track:flush_live()
  if next(self.live_pending)==nil then
    return
  end
  local pending=self.live_pending
  self.live_pending={}
  for k,v in pairs(pending) do
    self.live_time[k]=nil
    self:send_live(k,v)
  end
end

-- the sample of the loaded instrument (drum and melodic)
function track:sample()
  return instrument_.sample(instruments[self.loaded_inst])
end

-- instrument loading ---------------------------------------------------------

-- the pattern's tempo (Pattern settings, CTRL+P), set when the pattern starts playing: launched
-- or reached by a follow action, not again at each repeat. A tempo set by hand stays until the
-- next such start. Two tracks starting patterns on one pulse: the lower track's tempo wins.
function track:apply_tempo(ptn)
  local bpm=ptn.tempo or 0
  if bpm<=0 or pattern_tempo_set then
    return
  end
  pattern_tempo_set=true -- cleared each pulse by the clock loop
  if math.abs(clock.get_tempo()-bpm)>0.001 then
    params:set("clock_tempo",bpm)
  end
end

-- called at pulse 1 of every pattern
function track:pattern_start(ptn)
  if self.tempo_row~=self.CurrentPtn then
    self.tempo_row=self.CurrentPtn
    self:apply_tempo(ptn)
  end
  local n=ptn.instrument or 0
  if n>=1 then
    -- (no instrument: keep whatever the track has loaded)
    local inst=get_instrument(n)
    if n~=self.loaded_inst or inst.type~=self.v_type then
      self:release_notes()
      self.knob_touched={false,false,false,false}
      self.loaded_inst=n
    end
    self:apply_instrument(inst)
    if self.pc_row~=self.CurrentPtn or self.live_pc_row~=nil then
      self.pc_row=self.CurrentPtn
      self.live_pc_row=nil
      if inst.type==TYPE_MIDI then
        self:send_program(ptn)
      end
    end
  end
  -- a clip starts (or restarts) when its slot is launched or reached from another slot; a slot
  -- that plays again (its pattern loops, follow "again") lets it loop on
  if self.clip_row~=self.CurrentPtn then
    self.clip_row=self.CurrentPtn
    if self.v_type==TYPE_CLIP then
      self.clip_pending=true
    end
  end
end

-- the pattern's MIDI program change: bank msb (cc 0), bank lsb (cc 32), then the program,
-- to the instrument's device and channel. Nothing while the program is off.
function track:send_program(ptn)
  local pc=ptn.midi_pc
  if pc==nil or (pc.program or 0)<1 then
    return
  end
  local dev=self:val("midi_dev")
  local ch=self:val("midi_ch")
  if dev==1 or midi_device[dev]==nil then
    return
  end
  if (pc.msb or -1)>=0 then
    midi_device[dev].cc(0,pc.msb,ch)
  end
  if (pc.lsb or -1)>=0 then
    midi_device[dev].cc(32,pc.lsb,ch)
  end
  midi_device[dev].program_change(pc.program-1,ch)
end

-- rebuild track.v: schema defaults for the type, the instrument's values on top, then moved knobs
function track:apply_instrument(inst)
  local old_reverb=self.v.send_reverb
  local old_flanger=self.v.send_flanger
  self.v=instrument_.full_values(inst)
  self.v_type=inst.type
  if not self:jf() then
    self.jf_on=false -- synth mode is set again when Just Friends is next played
  end
  for k=1,KNOB_COUNT do
    if self.knob_touched[k] then
      self:apply_knob(k)
    end
  end
  self.lfo_over=nil
  self:apply_lfos(inst)
  self:ext_update()
  for field,_ in pairs(LIVE[self.v_type] or {}) do
    self:push_args(field)
  end
  if self.v.send_reverb~=old_reverb then
    check_reverb()
  end
  if self.v.send_flanger~=old_flanger then
    check_flanger()
  end
  -- make sure a drum/melodic sample is loaded before its first note
  self:sample()
end

-- a MIDI instrument with audio on: start its external input in the engine (stereo: both inputs), or
-- stop it when the track loads something else or audio goes off. It keeps running while the
-- instrument stays loaded, transport stopped or not, so the synth's tails come through. The Mixer's
-- audio in is off meanwhile (audioin_refresh).
function track:ext_update()
  local input=(self.v_type==TYPE_MIDI and (self.v.midi_audio or 1)>1) and 3 or 0
  if input==self.ext_input then
    return
  end
  self:ext_stop(true) -- the audio in is sent once, below
  self.ext_input=input
  if input>0 then
    -- the engine starts it with these; live changes come with track_set like any voice's
    for _,k in ipairs({"pan","filter","drive","compressible","compressing","sendreverb","senddelay","sendflanger","vol"}) do
      self.live_sent[k]=nil
    end
    local V=function(field) return self:val(field) end
    engine.ext_on(self.id,input,V("pan"),dj(V("djfilter")),V("drive"),V("compressible"),V("compressing"),
      V("send_reverb"),V("send_delay"),V("send_flanger"),self:vol(),params:get(self.id.."mute"))
  end
  if audioin_refresh~=nil then
    audioin_refresh()
  end
end

function track:ext_stop(quiet)
  if self.ext_input==0 then
    return
  end
  engine.ext_off(self.id)
  self.ext_input=0
  if not quiet and audioin_refresh~=nil then
    audioin_refresh()
  end
end

-- the loaded instrument was edited on the Instrument screen: hear it right away
function track:instrument_edited(field)
  local inst=instruments[self.loaded_inst]
  if inst==nil then
    return
  end
  for k=1,KNOB_COUNT do
    local a=self:knob_assign(k)
    if self.knob_touched[k] and a~=nil and a.field==field then
      -- a moved knob keeps control of this field
      return
    end
  end
  self:set(field,instrument_.value(inst,field))
  if field=="midi_audio" then
    self:ext_update()
    for f,_ in pairs(LIVE[self.v_type] or {}) do
      self:push_args(f)
    end
  end
end

-- the loaded instrument changed type or knob assignments: rebuild everything
function track:instrument_reloaded(type_changed)
  local inst=instruments[self.loaded_inst]
  if inst==nil then
    return
  end
  if type_changed then
    self:release_notes()
    self.knob_touched={false,false,false,false}
  end
  self:apply_instrument(inst)
end

-- an LFO's centre, range and factor for a field: the field's live value and range, plus the track
-- volume for volume (the engine's vol carries both)
function track:lfo_center(field)
  local tg=lfo_.target(self.v_type,field)
  local f=schema.field(field)
  local lo,hi=schema.range(f)
  local center=self.v[field]
  if center==nil then
    center=schema.default(f)
  end
  center=self:thrown(field,center) -- an LFO on a send swings around the throw while one is held
  if tg.track_db then
    local d=params:get(self.id.."db")
    center=center+d
    lo=lo+d
    hi=hi+d
  end
  local mul=type(tg.mul)=="function" and tg.mul(self) or tg.mul
  return center,lo,hi,mul
end

-- send the instrument's LFOs to the engine (settings that didn't change aren't sent again). One
-- LFO per field: a second one on the same field stays off.
function track:apply_lfos(inst)
  local old=self.lfo_slot_of
  local new={}
  local adsr=false
  local list=inst~=nil and inst.lfos or {}
  for i=1,lfo_.COUNT do
    local l=list[i]
    local tg=l~=nil and lfo_.target(self.v_type,l.target) or nil
    local msg
    if tg~=nil and new[l.target]==nil then
      new[l.target]=i
      local c,lo,hi,mul=self:lfo_center(l.target)
      -- the last note's m shortcode, over the instrument's settings
      local o=self.lfo_over~=nil and self.lfo_over[i] or {}
      local shape,rate,amount=o.shape or l.shape,o.rate or l.rate,o.amount or l.amount
      local env=lfo_.is_env(l)
      local dec=env and o.rate or l.dec -- an envelope's m rate is its decay
      msg={self.id,i,shape-1,rate,amount/100,l.dir-1,l.mode-1,c,lo,hi,tg.conv,mul,tg.arg,
        l.kind-1,l.atk/1000,l.hld/1000,dec/1000,l.sus/100,l.rel/1000}
      if l.kind==4 then
        adsr=true
      end
      self.live_sent[i]={c,lo,hi,mul}
    else
      msg={self.id,i,0,96,0,0,0,0,0,1,0,1,"-",0,0,0,0,0,0}
      self.live_sent[i]=nil
    end
    self.live_pending[i]=nil
    local key=table.concat(msg," ")
    if self.lfo_sent[i]~=key then
      self.lfo_sent[i]=key
      engine.lfo_set(table.unpack(msg))
    end
  end
  self.lfo_slot_of=new
  self.lfo_adsr=adsr -- an ADSR envelope needs each note's length (play_step)
  -- a field that lost its LFO: its voices got the plain value back, send it as a live value again
  local map=LIVE[self.v_type] or {}
  for field,_ in pairs(old) do
    if new[field]==nil and map[field]~=nil and self.v[field]~=nil then
      for _,kv in ipairs(map[field](self,self.v[field])) do
        self.live_sent[kv[1]]=nil
      end
      self:push_args(field)
    end
  end
end

-- the tempo changed: the drum's rate LFO works in the engine's rate, which follows the tempo
function track:lfo_tempo_changed()
  if self.lfo_slot_of.rate~=nil then
    self:push_args("rate")
  end
  -- a clip's speed: song tempo / its bpm
  if self.v_type==TYPE_CLIP then
    self:push_args("bpm")
  end
end

-- release every note the old instrument is still holding
function track:release_notes()
  for note,_ in pairs(self.held_notes) do
    engine.note_off(self.id,note)
  end
  self.held_notes={}
  for id,kind in pairs(self.held_slices) do
    if kind=="melodic" then
      engine.melodic_off(id)
    else
      engine.slice_off(id)
    end
  end
  self.held_slices={}
  for note,v in pairs(self.midi_notes) do
    if midi_device[v.device]~=nil then
      midi_device[v.device].note_off(note,0,v.ch or 1)
    end
  end
  self.midi_notes={}
  if self.v_type==TYPE_CROW and not self:jf() then
    local i=(self:val("crow_type")-1)*2+1
    crow.output[i+1].volts=0
  end
  self:clip_stop()
end

-- crow with "jf" outputs: notes go to Just Friends over ii
function track:jf()
  return self.v_type==TYPE_CROW and self:val("crow_type")==CROW_JF
end

function track:jf_note(d,mods)
  if not self.jf_on then
    self.jf_on=true
    crow.ii.jf.mode(1) -- synth mode, so play_note sounds a voice
  end
  local level=util.linlin(-48,12,0,10,self:db()+(mods.v or 0))
  local note=(d.note_to_emit+self:pitch()-48)
  if level>0 then
    crow.ii.jf.play_note(note/12,level)
  end
end

-- clip ---------------------------------------------------------------------

-- start the clip's loop from its start (a restart when it's playing: the old one fades out in
-- 20 ms). db: the note's volume offset (v). Nothing without a loaded sample.
function track:clip_start(db)
  local smp=self:sample()
  if self.v_type~=TYPE_CLIP or smp==nil or not smp.loaded or not smp.is_clip then
    return
  end
  local s,e=smp:clip_loop()
  local V=function(field) return self:val(field) end
  self.clip_on=true
  engine.clip_on(self.id,self.id,smp.path,(db or 0)+(smp.norm_db or 0),clock.get_tempo()/V("bpm"),s,e,0,
    V("attack")/1000,V("release")/1000,dj(V("djfilter")),V("decimate"),V("pan"),
    V("compressible"),V("compressing"),V("send_reverb"),V("send_delay"),V("send_flanger"),
    self:vol(),params:get(self.id.."mute"),self.locked,smp.id or 0)
end

-- the clip fades out over its release
function track:clip_stop()
  self.clip_pending=false
  if self.clip_on then
    self.clip_on=false
    engine.clip_off(self.id)
  end
end

-- called on each pulse after the notes: the clip starts on the first pulse of a newly launched slot,
-- unless a note there just started it
function track:clip_launch()
  if self.clip_pending then
    self.clip_pending=false
    self:clip_start(0)
  end
end

-- the clip's loaded sample, or nil when the track isn't playing a clip
function track:clip_sample()
  local smp=self.v_type==TYPE_CLIP and self:sample() or nil
  if smp~=nil and smp.loaded and smp.is_clip then
    return smp
  end
end

-- the clip's loop in pulses at the track's clip bpm (the knob may have moved it), at least one; nil
-- without a clip. An empty pattern is this long (pattern:pulses).
function track:clip_pulses()
  local smp=self:clip_sample()
  if smp==nil then
    return nil
  end
  return math.max(1,math.floor(smp:clip_beats(self:val("bpm"))*24+0.5))
end

-- an empty pattern starting again on a clip whose loop isn't whole 1/16s (markers set before they
-- snapped, or the bpm knob moved): the pattern's length is rounded, so the free-running loop would
-- drift from it. Restart the loop with the pattern instead. A loop on the grid runs on untouched.
function track:clip_resync(ptn)
  if not (ptn.tli~=nil and ptn.tli.empty) or not self.clip_on then
    return
  end
  local smp=self:clip_sample()
  if smp~=nil and not smp:clip_on_grid(self:val("bpm")) then
    self.clip_pending=true
  end
end

-- Instrument screen "preview timbre": play one oilcan timbre of an instrument on this track,
-- without changing what the track has loaded
function track:play_fn_preview_oilcan(inst,timbre)
  local saved_v,saved_type=self.v,self.v_type
  self.v=instrument_.full_values(inst)
  self.v_type=inst.type
  local ok,err=pcall(function() self.play_fn[TYPE_OILCAN].preview(timbre) end)
  self.v,self.v_type=saved_v,saved_type
  if not ok then
    print("preview: "..tostring(err))
  end
end

-- macro knobs ----------------------------------------------------------------

-- which field knob k controls, and over what range: from the loaded instrument, or the type's defaults
function track:knob_assign(k)
  local inst=instruments[self.loaded_inst]
  local knobs=inst~=nil and inst.knobs or schema.default_knobs(self.v_type)
  return knobs[k]
end

function track:knob_value(k,x)
  local a=self:knob_assign(k)
  if a==nil or a.field==nil or a.min==nil or a.max==nil then
    return nil
  end
  return a.min+x*(a.max-a.min)
end

-- once a knob is moved its value replaces the instrument's, until the instrument changes
function track:knob_moved(k)
  if not zyx_ready then
    return
  end
  self.knob_touched[k]=true
  self:apply_knob(k)
end

function track:apply_knob(k)
  local a=self:knob_assign(k)
  local value=self:knob_value(k,params:get(self.id.."knob"..k))
  if value~=nil then
    self:set(a.field,value)
  end
end

-- knob k's field as 0-1 of the knob's range: the live value, which a pattern start, an instrument
-- or an edit moves too (the arc's rings, MIDI feedback). nil when the knob does nothing: none set,
-- or a field this instrument doesn't use.
function track:knob_position(k)
  local a=self:knob_assign(k)
  if a==nil or a.field==nil or a.min==nil or a.max==nil or a.max==a.min then
    return nil
  end
  local get=function(field) return self:val(field) end
  if schema.unused(self.v_type,get,a.field) then
    return nil
  end
  local v=self.v~=nil and self.v[a.field] or nil
  if v==nil then
    v=self:val(a.field)
  end
  if type(v)~="number" then
    return 0
  end
  return util.clamp((v-a.min)/(a.max-a.min),0,1)
end

-- scale ----------------------------------------------------------------------

function track:scale_build()
  if params:get(self.id.."scale_mode")==1 then
    local notes={}
    for i=1,127 do
      table.insert(notes,i)
    end
    self.scale_notes=notes
  else
    self.scale_notes=musicutil.generate_scale_of_length(params:get(self.id.."root_note")%12,params:get(self.id.."scale_mode")-1,127)
  end
end

function track:note_in_scale(note)
  local key=string.format("%d_%d_%d",params:get(self.id.."scale_mode"),params:get(self.id.."root_note"),note)
  if self.note_cache[key]==nil then
    if note>self.scale_notes[#self.scale_notes] then
      note=note%#self.scale_notes
    end
    self.note_cache[key]=musicutil.snap_note_to_array(note,self.scale_notes)
  end
  return self.note_cache[key]
end

function track:description()
  local inst=instruments[self.loaded_inst]
  local s=(self.loaded_inst>0 and ("I"..instrument_.hex(self.loaded_inst).." ") or "")
  if inst~=nil and inst.name~="" then
    s=s..inst.name.." "
  end
  s=s..schema.type_name(self.v_type)
  local t=self.v_type
  if t==TYPE_MXSYNTHS then
    s=s..string.format(" (%s)",schema.mx_synths[self:val("mx_synths")] or "?")
  elseif t==TYPE_DRUM or t==TYPE_MELODIC or t==TYPE_CLIP then
    local smp=inst~=nil and inst.sample_obj or nil
    local fname=(smp~=nil and smp.loaded and smp.filename) or "not loaded"
    if #fname>12 then
      fname=fname:sub(1,12).."..."
    end
    s=s..string.format(" (%s)",fname)
  elseif t==TYPE_MXSAMPLES then
    s=s..string.format(" (%s)",(mx_sample_options or {})[self:val("mx_sample")] or "none")
  elseif t==TYPE_MIDI then
    s=s..string.format(" (%s:%d)",(midi_device_list or {})[self:val("midi_dev")] or "none",self:val("midi_ch"))
    if self.ext_input>0 then
      s=s.." ext in"
    end
  elseif t==TYPE_CROW then
    s=s..string.format(" (%s)",schema.fields.crow_type.options[self:val("crow_type")] or "?")
  elseif t==TYPE_TROM then
    s=s..string.format(" (mode %s)",(schema.fields.trom_mode.options[self:val("trom_mode")] or "?"):sub(1,1))
  end
  return s
end

--midi panic function!
function track:midi_panic()
  local dev=self:val("midi_dev")
  if midi_device[dev]==nil then
    return
  end
  for i=0,127,1 do
    midi_device[dev].note_off(i,0,self:val("midi_ch"))
  end
end

-- playing live (the grid's note page) ----------------------------------------

-- types whose notes last while the pad is held (track:live_off); the others play LIVE_SHORT pulses
-- (drum and oilcan: a hit plays out, like a drum pad)
local LIVE_RELEASE={[TYPE_MXSYNTHS]=true,[TYPE_ZASSERSBY]=true,[TYPE_EINRADDA]=true,[TYPE_THRIR]=true,
  [TYPE_MELODIC]=true,[TYPE_MIDI]=true}
local LIVE_LONG,LIVE_SHORT=768,24

-- the slot live notes take their sound from: nil while the track plays a pattern (it keeps the playing
-- pattern's instrument); else the Project screen's highlighted row, so the instrument heard is the one
-- on the Instrument screen
function track:live_row()
  if params:get("play")==1 and self.CurrentPtn~=nil and patterns[track_patterns[self.id][self.CurrentPtn]]~=nil then
    return nil
  end
  return TP_y
end

-- the instrument number live notes play with (nil: the one loaded)
function track:live_inst()
  local row=self:live_row()
  local n=row~=nil and track_patterns[self.id][row] or 0
  local ptn=(n~=nil and n~=0) and patterns[n] or nil
  local i=ptn~=nil and (ptn.instrument or 0) or 0
  return i>=1 and i or nil,ptn,row
end

-- the type live notes play (the grid lights its pads by it)
function track:live_type()
  local i=self:live_inst()
  if i~=nil and instruments[i]~=nil then
    return instruments[i].type
  end
  return self.v_type
end

-- load the instrument live notes play with, when it isn't loaded; a MIDI pattern's program change
-- goes out once for the slot
function track:live_prepare()
  local i,ptn,row=self:live_inst()
  if i==nil then
    return
  end
  local inst=get_instrument(i)
  if i~=self.loaded_inst or inst.type~=self.v_type then
    self:release_notes()
    self.knob_touched={false,false,false,false}
    self.loaded_inst=i
    self:apply_instrument(inst)
  end
  if self.live_pc_row~=row and inst.type==TYPE_MIDI then
    self:send_program(ptn)
  end
  self.live_pc_row=row
end

-- after a project loads: a stopped track whose highlighted slot has a MIDI instrument with audio on
-- loads it, so its external input runs (and the Mixer's in strip goes) before anything plays
function track:ext_prepare()
  local i=self:live_inst()
  local inst=i~=nil and instruments[i] or nil
  if inst~=nil and inst.type==TYPE_MIDI and (tonumber(inst.values.midi_audio) or 1)>1 then
    self.loaded_inst=0 -- the old project's number may match: load it again all the same
    self:live_prepare()
  end
end

-- a note played live: note as a pattern has it (drum and oilcan: digit+1), with the track's
-- transpose and scale as in a pattern; vel 1-127 plays as v in dB (127 = 0 dB, 63 = -6 dB).
-- Returns what it started, for track:live_off (nil: nothing).
function track:live_on(note,vel)
  self:live_prepare()
  local fn=self.play_fn[self.v_type]
  if fn==nil then
    return nil
  end
  local m=self:note_in_scale(note+params:get(self.id.."transpose"))
  if m==nil then
    return nil
  end
  local dur=LIVE_RELEASE[self.v_type] and LIVE_LONG or LIVE_SHORT
  local d={m=note,note_to_emit=m,duration=dur,duration_scaled=dur*clock.get_beat_sec()/24}
  local mods={v=20*math.log(util.clamp(vel,1,127)/127,10)}
  self:begin_note(mods)
  local key=math.floor(m+self:pitch()) -- the key the play functions keep a sounding note under
  local ok,err=pcall(fn.note_on,d,mods)
  self:end_note()
  if not ok then
    print("track "..self.id..": live note: "..tostring(err))
    return nil
  end
  self.trig_time=util.time()
  self.lfo_note_beat=clock.get_beats()
  local t=self.v_type
  if t==TYPE_MELODIC then
    return {slice=self.id.."_"..m}
  elseif t==TYPE_MIDI then
    return {midi=key}
  elseif LIVE_RELEASE[t] then
    return {note=key}
  end
  return {} -- plays its own length
end

-- the pad was let go: end the note live_on started (h), if it still sounds
function track:live_off(h)
  if h==nil then
    return
  end
  if h.note~=nil and self.held_notes[h.note] then
    engine.note_off(self.id,h.note)
    self.held_notes[h.note]=nil
  end
  if h.slice~=nil and self.held_slices[h.slice]~=nil then
    if self.held_slices[h.slice]=="melodic" then
      engine.melodic_off(h.slice)
    else
      engine.slice_off(h.slice)
    end
    self.held_slices[h.slice]=nil
  end
  local v=h.midi~=nil and self.midi_notes[h.midi] or nil
  if v~=nil then
    if midi_device[v.device]~=nil then
      midi_device[v.device].note_off(h.midi,0,v.ch or 1)
    end
    self.midi_notes[h.midi]=nil
  end
end

-- patterns, track_patterns and instruments are saved separately (see params_action in zyxdrasil.lua),
-- so this only holds what belongs to the track itself.
function track:dumps()
  local data={}
  data.lseq=self.lseq.d
  return json.encode(data)
end

function track:loads(s)
  local data=json.decode(s)
  if data==nil then
    do return end
  end
  if data.lseq~=nil then
    self.lseq.d=data.lseq
  end
end

-- follow actions -------------------------------------------------------------

local function slot_filled(t,row)
  return row>=1 and row<=255 and track_patterns[t][row]~=0 and patterns[track_patterns[t][row]]~=nil
end

-- the run of filled slots around row in this track's column
function track:island(row)
  local s=row
  while slot_filled(self.id,s-1) do
    s=s-1
  end
  local e=row
  while slot_filled(self.id,e+1) do
    e=e+1
  end
  return s,e
end

-- the row to play after the current pattern, or nil to stop the track
function track:follow_target(ptn,row)
  local f=ptn.follow or pattern_.default_follow()
  local after=util.clamp(f.after or 1,1,FOLLOW_AFTER_MAX)
  self.play_count=self.play_count+1
  if self.play_count<after then
    return row
  end
  self.play_count=0
  local use_a=math.random(1,100)<=(f.chance or 100)
  local action=use_a and f.a or f.b
  local jump_row=use_a and f.a_row or f.b_row
  local s,e=self:island(row)
  if action=="prev" then
    return row-1>=s and row-1 or e
  elseif action=="first" then
    return s
  elseif action=="last" then
    return e
  elseif action=="again" then
    return row
  elseif action=="any" then
    return math.random(s,e)
  elseif action=="other" then
    if s==e then
      return row
    end
    local r=math.random(s,e-1)
    return r>=row and r+1 or r
  elseif action=="jump" then
    return slot_filled(self.id,jump_row or 0) and jump_row or nil
  elseif action=="stop" then
    return nil
  end
  -- next, none: next pattern down in the island, then back to its first
  return row+1<=e and row+1 or s
end

-- is this pulse a launch boundary for this track's queued row?
function track:launch_due()
  local mode=params:get("launch_quant")
  local playing=self.CurrentPtn~=nil and patterns[track_patterns[self.id][self.CurrentPtn]]~=nil
  if mode==1 and playing then
    return false -- "pattern end": the pattern-end code in emit launches it
  end
  return transport_pulse%LAUNCH_QUANT_PULSES[mode]==0
end

-- the queued row takes over from the start of its pattern; a queued empty slot stops the track
function track:launch_queued()
  local row=self.queuedRow
  self.pc_row=nil
  self.tempo_row=nil
  self.clip_row=nil -- launching a slot restarts its clip, even the slot already playing
  if slot_filled(self.id,row) then
    self.CurrentPtn=row
    self.PtnStart=row
    self.PlayIndex=0
    self.queuedRow=nil
    self.queuedPtn=nil
    self.play_count=0
    patterns[track_patterns[self.id][row]].play_percent=0
  else
    self:stop_playing()
  end
end

-- a slot in this track was emptied (BACKSPACE on the Project screen): if it was playing, queued
-- or the start slot, forget it. Another pattern queued on this track still launches.
function track:slot_cleared(row)
  if self.CurrentPtn==row then
    self.CurrentPtn=nil
    self.PlayIndex=0
    self.play_count=0
    self.pc_row=nil
    self.tempo_row=nil
  end
  if self.queuedRow==row then
    self.queuedRow=nil
    self.queuedPtn=nil
  end
  if self.PtnStart==row then
    self.PtnStart=self.CurrentPtn or self.queuedRow
  end
end

-- stop this track at the next launch (the grid's stop keys), like a queued empty slot.
-- With the transport stopped, or the track idle: now.
function track:queue_stop()
  local playing=params:get("play")==1 and self.CurrentPtn~=nil and patterns[track_patterns[self.id][self.CurrentPtn]]~=nil
  if playing then
    self.queuedRow=0 -- row 0 holds no slot: launching it stops the track
    self.queuedPtn=nil
  else
    self:stop_playing()
  end
end

function track:stop_playing()
  self.swing_wait={}
  self.br=nil
  self.pc_row=nil
  self.tempo_row=nil
  self.shortcode_reverb=false
  self.PtnStart=nil
  self.CurrentPtn=nil
  self.cfgPtn=nil
  self.queuedPtn=nil
  self.queuedRow=nil
  self.play_count=0
end

--parse tli was here

-- beat repeat: how far back (pulses, a bar) a repeat looks for a note when the slice it's pressed in has none
BEAT_REPEAT_LOOKBACK=96
-- beat repeat decay: at this many dB down a repeated note isn't played
BEAT_REPEAT_SILENT=-60

-- does pulses a..b of the pattern start a note? n: the pattern's length
local function has_note(ptn,a,b,n)
  for p=math.max(a,1),math.min(b,n) do
    for _,d in ipairs(ptn.track[p] or {}) do
      if d.m~=nil then
        return true
      end
    end
  end
  return false
end

-- beat repeat: while on, the track plays a slice of len pulses over and over, on the len grid (a note
-- keeps its place in the slice); pressed mid-slice, it carries on from there. The slice is the one the
-- playhead is in, if a note starts in it; otherwise the last slice with a note, looking back up to a
-- bar (BEAT_REPEAT_LOOKBACK, not past the pattern's start), so a short repeat pressed a moment after
-- the hit still repeats it. No note there either: the slice it's in (silent). The pattern keeps going
-- underneath (its position, follow actions, launches), so turning it off picks up exactly where the
-- track would have been. The repeat keeps the pattern and sound it started with: a pattern that started
-- meanwhile gets its instrument (and tempo) when the repeat ends. len nil: off.
function track:beat_repeat(len)
  if len==nil then
    local br=self.br
    self.br=nil
    if br~=nil and br.missed_start and params:get("play")==1 and self.CurrentPtn~=nil then
      local ptn=patterns[track_patterns[self.id][self.CurrentPtn]]
      if ptn~=nil then
        self:pattern_start(ptn)
      end
    end
    return
  end
  local ptn=self.CurrentPtn~=nil and patterns[track_patterns[self.id][self.CurrentPtn]] or nil
  if params:get("play")==0 or ptn==nil or ptn.tli==nil or ptn.track==nil or ptn:pulses(self)<=0 then
    return -- nothing playing: nothing to repeat
  end
  local n=ptn:pulses(self)
  local nxt=self.PlayIndex%n+1 -- the pulse it plays next
  local here=math.floor((nxt-1)/len)*len+1 -- the slice it's in
  local start=here
  if not has_note(ptn,here,here+len-1,n) then
    -- the last slice before it that starts a note, up to a bar back
    local s=here-len
    while s>=1 and nxt-s<math.max(len,BEAT_REPEAT_LOOKBACK)+len do
      if has_note(ptn,s,math.min(s+len-1,nxt-1),n) then
        start=s
        break
      end
      s=s-len
    end
  end
  local missed=self.br~=nil and self.br.missed_start or false
  self.br={len=len,start=start,phase=nxt-here,ptn=ptn,n=n,missed_start=missed}
end

-- swing: how many pulses the notes on pulse i of a pattern (from 1) wait
function swing_delay(i)
  local s=SWING_STEPS[params:get("swing")] or SWING_STEPS[1]
  if s[2]==0 then
    return 0
  end
  return (i-1)%s[1]==s[1]/2 and s[2] or 0
end

function track:emit()
  -- turn off any midi notes
  if next(self.midi_notes)~=nil then
    local to_remove={}
    for note,v in pairs(self.midi_notes) do
      v.duration=v.duration-1
      if v.duration<=0 then
        -- note off
        if midi_device[v.device]~=nil then
          midi_device[v.device].note_off(note,0,v.ch or 1)
        end
        table.insert(to_remove,note)
      end
    end
    for _,note in ipairs(to_remove) do
      self.midi_notes[note]=nil
    end
  end
  if params:get("play")==1 and self.queuedRow~=nil and self:launch_due() then
    self:launch_queued()
  end
  if params:get("play")==0 or self.CurrentPtn==nil or patterns[track_patterns[self.id][self.CurrentPtn]]==nil then --if we're playing but no pattern is queued. Or if we're not playing.
    -- the transport stopped or the track did: its clip fades out, and starts again with the next start
    self:clip_stop()
    self.clip_row=nil
    self.PlayIndex=0
    if params:get("play")==0 then
      self.pc_row=nil -- transport stopped: send again when it starts
      self.tempo_row=nil
    end
    self.swing_wait={}
    self.br=nil
    do return end
  end
  -- steps held back by swing whose wait is over
  local waiting=self.swing_wait
  if #waiting>0 then
    self.swing_wait={}
    for _,w in ipairs(waiting) do
      w.left=w.left-1
      if w.left<=0 then
        self:play_step(w.t,w.ptn,w.rep)
      else
        table.insert(self.swing_wait,w)
      end
    end
  end
  self.PlayIndex=self.PlayIndex+1
  local ptn=patterns[track_patterns[self.id][self.CurrentPtn]]
  local n=ptn:pulses(self)
  if ptn.tli~=nil and ptn.track~=nil and n>0 then
    local i=(self.PlayIndex-1)%n+1
    if i==1 then
      if self.br~=nil then
        self.br.missed_start=true -- beat repeat: the repeat keeps its sound; applied when it ends
      else
        -- pattern start: apply its instrument before its first notes
        self:pattern_start(ptn)
        n=ptn:pulses(self) -- the instrument may have just changed: a clip's loop sets the length
        self:clip_resync(ptn)
      end
    end
    local t=ptn.track[i]

    if(self.PlayIndex>=n) then
      self.PlayIndex=0
      ptn.play_percent=0
      if self.queuedRow~=nil and params:get("launch_quant")==1 then
        -- launch quantize "pattern end": the queued pattern plays next; the follow action is skipped.
        -- A queued empty slot stops the track here.
        self:launch_queued()
      elseif self.queuedRow~=nil then
        -- waiting for the launch boundary: repeat this pattern rather than follow on
      else
        local nxt=self:follow_target(ptn,self.CurrentPtn)
        if nxt==nil then
          dprint("track "..self.id..": follow action stopped the track")
          self:stop_playing()
        else
          if nxt~=self.CurrentPtn then
            self.play_count=0
          end
          self.CurrentPtn=nxt
        end
      end
    else
      ptn.play_percent=self.PlayIndex/n
    end
    -- beat repeat: the slice plays instead of the pattern, which goes on silently
    local at=i
    local rep=nil
    local br=self.br
    if br~=nil then
      at=br.start+br.phase%br.len
      rep=math.floor(br.phase/br.len) -- 0 the first time through, then 1, 2, ...
      br.phase=br.phase+1
      t=(br.ptn.track~=nil and br.ptn.tli~=nil and at<=br.n) and br.ptn.track[at] or nil
    end
    if t==nil then
      self:clip_launch()
      do return end
    end
    local wait=swing_delay(at)
    -- the pattern the step is from, for a look ahead (thrir's slides); none in a beat repeat
    local from=br==nil and ptn or nil
    if wait>0 then
      table.insert(self.swing_wait,{left=wait,t=t,ptn=from,rep=rep})
    else
      self:play_step(t,from,rep)
    end
    self:clip_launch()
  end
end

-- thrir: the track's next note in the pattern, right after note d (no rest between). If it slides (its
-- M<slide>, or the instrument's slide), the pulses until it plays (with swing); otherwise nil. The pattern
-- wraps: it usually loops (another pattern next, or the note skipped by q: the held note just ends there).
function track:thrir_slide_gap(d,ptn)
  if ptn==nil or ptn.track==nil or ptn.tli==nil or d.start==nil or d.duration==nil then
    return nil
  end
  local n=ptn.tli.pulses
  if n==nil or n<=0 or d.duration<=0 then
    return nil
  end
  local j=(d.start-1+d.duration)%n+1
  local slides=false
  for _,e in ipairs(ptn.track[j] or {}) do
    if e.m~=nil then
      local slide=self.v.thrir_slide or 0 -- the instrument's (not this note's overrides)
      for _,mod in ipairs(e.mods or {}) do
        if mod[1]=="M" then
          local sc=schema.shortcode(TYPE_THRIR,"M",mod[2])
          if sc~=nil then
            slide=sc[1][2]
          end
        end
      end
      if slide>0 then
        slides=true
      end
    end
  end
  if not slides then
    return nil
  end
  return d.duration+swing_delay(j)-swing_delay(d.start)
end

-- the notes of one step of a pattern (ptn.track[i]): shortcodes, scale, mute, probability.
-- ptn: the pattern they're from (nil in a beat repeat), for a look ahead (track:thrir_slide_gap)
-- rep: in a beat repeat, how many times the slice has come round (its decay and pitch)
function track:play_step(t,ptn,rep)
  self.step_ptn=ptn
  local rep_db=0
  local rep_pitch=nil
  if rep~=nil and rep>0 then
    rep_db=-params:get(self.id.."repeat_decay")*rep
    if rep_db<=BEAT_REPEAT_SILENT then
      do return end -- decayed away
    end
    local p=params:get(self.id.."repeat_pitch")*rep
    rep_pitch=p~=0 and util.clamp(p,-48,48) or nil
  end
  for _,d in ipairs(t) do
    -- the note's shortcodes, by letter. They apply to this note only (track:begin_note).
    local mods={}
    for _,vvv in ipairs(d.mods or {}) do
      if vvv[1]=="m" then
        -- m<n>:<rate>:<shape>:<amount> (an LFO): here the colons aren't a random range.
        -- A note can have several, as a list.
        mods.m=mods.m or {}
        table.insert(mods.m,tostring(vvv[2]))
      elseif vvv[1]=="j" and self.v_type==TYPE_MIDI and type(vvv[2])=="string" and vvv[2]:find("!") then
        -- j<cc>!<value>: any CC, several per note. The value takes random ranges and lists like
        -- other codes (j74!20:80, j74!20,40,60, j74!20.40.60)
        local cc,val=vvv[2]:match("^(%d+)!(.+)$")
        local v=val~=nil and (tli.numdashcomr(val) or tonumber(val)) or nil
        if cc~=nil and tonumber(v)~=nil and tonumber(cc)<=127 then
          mods.cc=mods.cc or {}
          table.insert(mods.cc,{tonumber(cc),util.clamp(math.floor(tonumber(v)),0,127)})
        end
      elseif schema.takes_text(self.v_type,vvv[1]) then
        mods[vvv[1]]=vvv[2] -- read whole: thrir's M<slide>:<accent> isn't a random range
      else
        mods[vvv[1]]=tli.numdashcomr(vvv[2]) or vvv[2]
      end
    end
    if rep_db~=0 then
      mods.v=(tonumber(mods.v) or 0)+rep_db -- beat repeat decay, on top of the note's own v
    end
    if self.flag_parsed then
      self.flag_parsed=nil
    end
    d.duration_scaled=d.duration*(clock.get_beat_sec()/24)
    local note_to_emit=d.m
    if note_to_emit~=nil then
      -- add transposition to note before getting scale (y: this note's transpose)
      note_to_emit=self:note_in_scale(note_to_emit+(tonumber(mods.y) or params:get(self.id.."transpose")))
    end
    if note_to_emit==nil or params:get(self.id.."mute")==1 then
      do return end
    end
    -- q: this note's probability
    if math.random(0,100)<=(tonumber(mods.q) or params:get(self.id.."probability")) then
      d.note_to_emit=note_to_emit
      local fn=self.play_fn[self.v_type]
      if fn~=nil then
        self:begin_note(mods)
        self.br_pitch=rep_pitch -- beat repeat pitch and decay, for this note only (end_note)
        self.br_db=rep_db~=0 and rep_db or nil
        if self.lfo_adsr then
          -- before the note: its ADSR envelopes release after its hold, else its length
          local hold=self:val("gate_note")/24*clock.get_beat_sec()
          engine.lfo_len(self.id,hold>0 and hold or (d.duration_scaled or 0))
        end
        self:show_note(d,mods)
        local ok,err=pcall(fn.note_on,d,mods)
        self:end_note()
        if not ok then
          print("track "..self.id..": note: "..tostring(err))
        end
      end
      self.trig_time=util.time() -- the Project screen lights a pixel under the track number
      self.lfo_note_beat=clock.get_beats()
    end
  end
end

function track:set_position(pos)
  local smp=self:sample()
  if smp~=nil then
    smp:set_position(pos)
  end
end

function track:addPtn(ptnNo) --this creates a new pattern in the patterns array.
  if(patterns[ptnNo]==nil) then --if that pattern doesn't exist then we create it.
    patterns[ptnNo]=pattern_:new{id=ptnNo} --dynamically add a pattern to the patterns array (sparse, keyed by pattern number).
    dprint("Pattern created: "..patterns[ptnNo].id)
  end
end

function track:playPtn(y) --this queues a pattern. An empty slot queues a stop.
  local playing=params:get("play")==1 and self.CurrentPtn~=nil and patterns[track_patterns[self.id][self.CurrentPtn]]~=nil
  if(patterns[track_patterns[self.id][y]]==nil) then --an empty slot: stop the track
    if playing then
      -- stop on the next launch boundary, like a queued pattern would start
      self.queuedRow=y
      self.queuedPtn=nil
    else
      self:stop_playing() -- not playing: just forget where it would have started
    end
    do return end
  elseif params:get("play")==1 and not playing and params:get("launch_quant")~=2 then
    -- transport running, track idle: start on the next launch boundary (launch quantize "none" starts now)
    self.PtnStart=y
    self.queuedRow=y
    self.queuedPtn=patterns[track_patterns[self.id][y]]
    do return end
  elseif params:get("play")==0 or not playing then --transport stopped (or quantize "none" on an idle track): start here, don't queue
    self.queuedPtn=nil
    self.PlayIndex=0 --reset playindex to 0
    self.pc_row=nil
    self.tempo_row=nil
    self.clip_row=nil
    self.PtnStart=y
    self.CurrentPtn=y
    self.queuedRow=nil
    self.play_count=0
    patterns[track_patterns[self.id][self.CurrentPtn]].play_percent=0
    do return end
  else --we're queue-ing a new pattern while another is playing.
    self.PtnStart=y
    self.queuedRow=y
    self.queuedPtn=patterns[track_patterns[self.id][y]] --queue next pattern
    do return end
  end
end

-- base functions: the pattern screen shows the pattern in the selected slot

function track:viewed_pattern()
  return patterns[track_patterns[self.id][TP_y]]
end

function track:keyboard(k,v)
  local ptn=self:viewed_pattern()
  if ptn~=nil then
    ptn:keyboard(k,v)
  end
end

function track:enc(k,d)
  local ptn=self:viewed_pattern()
  if ptn~=nil then
    ptn.states[STATE_VTERM]:enc(k,d)
  end
end

function track:key(k,z)
  local ptn=self:viewed_pattern()
  if ptn~=nil then
    ptn.states[STATE_VTERM]:key(k,z)
  end
end

function track:redraw()
  local ptn=self:viewed_pattern()
  if ptn~=nil then
    ptn.states[STATE_VTERM]:redraw()
  end
end
return track
