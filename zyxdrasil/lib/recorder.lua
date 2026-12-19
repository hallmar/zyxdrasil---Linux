-- the record page: CTRL+R on the Instrument screen of a drum or melodic instrument.
-- Records into softcut (voice 1 = left / mono, voice 2 = right), up to MAX_SECONDS, then trims and
-- writes only the kept part to audio/zyxdrasil/recordings/, and loads it as the instrument's sample.
--   setup:  UP/DOWN pick a row, LEFT/RIGHT change it, ENTER records
--   armed / recording: ENTER stops (on the next launch boundary when it started on one);
--           LEFT/RIGHT still change the level
--   level:  gain into softcut, -24 to +12 dB; the meters show the signal after it
--   trim:   CTRL+LEFT/RIGHT start or end marker, LEFT/RIGHT move it (SHIFT: ten steps), like the
--           sample view; SPACE plays the selection,
--           ENTER saves it to the instrument, BACKSPACE throws the take away
-- Sources: the norns inputs, or resample: what the norns plays (the engine's output).
-- Start "next launch": while the transport plays, recording starts and stops on the launch
-- quantize grid (the one queued patterns launch on), so loops come out in time.
-- Metronome (Project settings: metronome, metronome level): a click on each beat of the norns clock
-- while armed and recording, the bar's first beat higher. Count-in: a take that starts now waits 4
-- clicks first (state "counting"); one on the launch grid already waits. None with resample sources,
-- which record what the engine plays.
local Recorder={}

local MAX_SECONDS=60
local WAVE_POINTS=120
Recorder.MAX_SECONDS=MAX_SECONDS
Recorder.SOURCES={"in stereo","in mono L","in mono R","in mono L+R","resample stereo","resample mono"}
Recorder.STARTS={"next launch","now"}
Recorder.LEVEL_MIN=-24
Recorder.LEVEL_MAX=12
local ROWS=3 -- setup: source, start, level
-- for each source: stereo?, resample?, input level per {input channel, voice}
local SOURCE_SETUP={
  {stereo=true,resample=false,route={{1,1,1},{2,2,1}}},
  {stereo=false,resample=false,route={{1,1,1}}},
  {stereo=false,resample=false,route={{2,1,1}}},
  {stereo=false,resample=false,route={{1,1,0.5},{2,1,0.5}}},
  {stereo=true,resample=true,route={{1,1,1},{2,2,1}}},
  {stereo=false,resample=true,route={{1,1,0.5},{2,1,0.5}}},
}

function Recorder:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o:init()
  return o
end

function Recorder:init()
  self.state="setup" -- setup, armed, recording, stopping, trim, saving
  self.source=1
  self.start=1
  self.row=1 -- setup: 1 source, 2 start, 3 level
  self.level_db=0 -- gain into softcut
  self.inst_id=nil -- the instrument the take is for
  self.length=0 -- seconds recorded
  self.trim={0,0}
  self.marker=1 -- trim: 1 start, 2 end
  self.wave={} -- peaks, 0-1, WAVE_POINTS of them
  self.playing=false
  self.vu={0,0,0,0}
  self.vu_fn=function(in1,in2,out1,out2) self.vu={in1,in2,out1,out2} end
  self.synced=false -- this take started on a launch boundary
  self.metro_clock=nil -- the metronome's clock coroutine
  self.count_left=0 -- counting: clicks left before it records
end

local function metro_mode()
  return params.lookup["metronome"]~=nil and params:get("metronome") or 1
end

-- the metronome clicks for this source (never for resample: the click would be in the take)
function Recorder:metro_on()
  return metro_mode()>1 and not self:setup().resample
end

-- clicks on each beat until metro_stop; a count-in (counting) begins the take on the 5th
function Recorder:metro_start(count_in)
  self:metro_stop()
  self.count_left=count_in and 4 or 0
  local beat=0
  self.metro_clock=clock.run(function()
    while true do
      clock.sync(1)
      if self.state=="counting" and self.count_left==0 then
        self:begin()
      end
      local accent
      if count_in then
        accent=beat%4==0 -- the take starts on an accent
      else
        accent=math.floor(clock.get_beats()+0.5)%4==0
      end
      if metro_mode()>1 then
        engine.metro_click(10^(params:get("metronome_level")/20),accent and 1 or 0)
      end
      beat=beat+1
      if self.state=="counting" then
        self.count_left=self.count_left-1
      end
    end
  end)
end

function Recorder:metro_stop()
  if self.metro_clock~=nil then
    clock.cancel(self.metro_clock)
    self.metro_clock=nil
  end
end

local ARMED={armed=true,counting=true,recording=true,stopping=true}

function Recorder:setup()
  return SOURCE_SETUP[self.source]
end

function Recorder:gain()
  return 10^(self.level_db/20)
end

-- the inputs (or the engine) into the softcut voices, at the record level
function Recorder:route()
  local g=self:gain()
  for _,r in ipairs(self:setup().route) do
    softcut.level_input_cut(r[1],r[2],r[3]*g)
  end
end

function Recorder:change_level(d)
  self.level_db=util.clamp(self.level_db+d,Recorder.LEVEL_MIN,Recorder.LEVEL_MAX)
  if ARMED[self.state] then
    self:route()
  end
end

-- the folder recordings go to
function Recorder.folder()
  return _path.audio.."zyxdrasil/recordings/"
end

-- open the page for an instrument
function Recorder:open(inst)
  if ARMED[self.state] or self.state=="saving" then
    return
  end
  self.inst_id=inst.id
  self.state="setup"
end

-- softcut voices 1 and 2: recording into buffers 1 and 2 from 0, nothing heard
local function prepare_voices(stereo)
  softcut.buffer_clear()
  for v=1,2 do
    softcut.enable(v,(v==1 or stereo) and 1 or 0)
    softcut.buffer(v,v)
    softcut.level(v,0)
    softcut.pan(v,0)
    softcut.rate(v,1)
    softcut.rate_slew_time(v,0)
    softcut.loop(v,0)
    softcut.loop_start(v,0)
    softcut.loop_end(v,MAX_SECONDS+1)
    softcut.position(v,0)
    softcut.fade_time(v,0.005)
    softcut.rec_level(v,1)
    softcut.pre_level(v,0)
    softcut.rec(v,0)
    softcut.play(v,0)
    for ch=1,2 do
      softcut.level_input_cut(ch,v,0)
    end
  end
end

-- the norns audio routing the script runs with (zyxdrasil.lua init)
local function restore_routing()
  audio.level_adc_cut(1)
  audio.level_eng_cut(0)
  audio.level_tape_cut(1)
end

function Recorder:arm()
  local st=self:setup()
  prepare_voices(st.stereo)
  self:route()
  -- what softcut hears: the inputs, or the engine (resample); never the tape
  audio.level_adc_cut(st.resample and 0 or 1)
  audio.level_eng_cut(st.resample and 1 or 0)
  audio.level_tape_cut(0)
  self.synced=self.start==1 and params:get("play")==1
  local metro=self:metro_on()
  local count_in=metro and metro_mode()==3 and not self.synced
  if self.synced then
    self.state="armed" -- pulse() starts it on the next launch boundary
  elseif count_in then
    self.state="counting" -- the metronome starts it after 4 clicks
  else
    self:begin()
  end
  if metro then
    self:metro_start(count_in)
  end
end

function Recorder:begin()
  local st=self:setup()
  for v=1,(st.stereo and 2 or 1) do
    softcut.position(v,0)
    softcut.play(v,1)
    softcut.rec(v,1)
  end
  self.started=util.time()
  self.started_pulse=transport_pulse
  self.length=0
  self.state="recording"
end

-- recording stops: the take is kept and the trim page opens
function Recorder:finish()
  self:metro_stop()
  for v=1,2 do
    softcut.rec(v,0)
    softcut.play(v,0)
    softcut.level_input_cut(1,v,0)
    softcut.level_input_cut(2,v,0)
  end
  restore_routing()
  if self.synced and params:get("play")==1 then
    -- on the launch grid: exactly the pulses it ran for, so a loop keeps its length
    self.length=(transport_pulse-self.started_pulse)*clock.get_beat_sec()/24
  else
    self.length=util.time()-(self.started or util.time())
  end
  self.length=util.clamp(self.length,0,MAX_SECONDS)
  if self.length<0.02 then
    show_message("too short")
    self.state="setup"
    return
  end
  self.trim={0,self.length}
  self.marker=1
  self.wave={}
  self.state="trim"
  self:render()
end

-- everything stops, nothing kept (leaving the page, or BACKSPACE on the trim page)
function Recorder:discard()
  self:metro_stop()
  for v=1,2 do
    softcut.rec(v,0)
    softcut.play(v,0)
    softcut.level(v,0)
    softcut.level_input_cut(1,v,0)
    softcut.level_input_cut(2,v,0)
  end
  restore_routing()
  self.playing=false
  self.state="setup"
end

-- the waveform of the take: the louder of the two channels at each point
function Recorder:render()
  local st=self:setup()
  self.wave={}
  softcut.event_render(function(ch,start,sec_per_sample,samples)
    for i,s in ipairs(samples) do
      self.wave[i]=math.max(self.wave[i] or 0,math.abs(s))
    end
  end)
  for ch=1,(st.stereo and 2 or 1) do
    softcut.render_buffer(ch,0,self.length,WAVE_POINTS)
  end
end

-- the clock loop, every pulse (before the pulse counter moves on, like the tracks' launches)
function Recorder:pulse()
  if not (self.state=="armed" or self.state=="stopping") then
    return
  end
  if params:get("play")==0 then
    -- the transport stopped: start or stop right away
    if self.state=="armed" then
      self:begin()
    else
      self:finish()
    end
    return
  end
  if transport_pulse%LAUNCH_QUANT_PULSES[params:get("launch_quant")]==0 then
    if self.state=="armed" then
      self:begin()
    else
      self:finish()
    end
  end
end

-- 15 times a second: the time limit, the end of a preview, and waiting for a written file
function Recorder:tick()
  if self.state=="recording" or self.state=="stopping" then
    if util.time()-self.started>=MAX_SECONDS then
      self:finish()
      show_message("60 s: stopped")
    end
  elseif self.playing and util.time()>=(self.play_until or 0) then
    self:stop_preview()
  elseif self.state=="saving" then
    self:check_written()
  end
end

-- ENTER while recording: stop now, or on the next launch boundary for a take that started on one
function Recorder:stop()
  if self.state=="armed" or self.state=="counting" then
    self:discard()
    show_message("record cancelled")
  elseif self.state=="recording" then
    if self.synced and params:get("play")==1 then
      self.state="stopping"
    else
      self:finish()
    end
  end
end

-- one step: about one pixel of the waveform (SHIFT: ten)
function Recorder:move_marker(d)
  local step=math.max(self.length/WAVE_POINTS,0.001)
  local i=self.marker
  local v=self.trim[i]+d*step
  if i==1 then
    self.trim[1]=util.clamp(v,0,self.trim[2]-step)
  else
    self.trim[2]=util.clamp(v,self.trim[1]+step,self.length)
  end
end

function Recorder:preview()
  if self.playing then
    self:stop_preview()
    return
  end
  local st=self:setup()
  for v=1,(st.stereo and 2 or 1) do
    softcut.enable(v,1)
    softcut.level(v,1)
    softcut.pan(v,st.stereo and (v==1 and -1 or 1) or 0)
    softcut.loop(v,0)
    softcut.loop_start(v,self.trim[1])
    softcut.loop_end(v,self.trim[2])
    softcut.position(v,self.trim[1])
    softcut.play(v,1)
  end
  self.playing=true
  self.play_until=util.time()+(self.trim[2]-self.trim[1])
end

function Recorder:stop_preview()
  for v=1,2 do
    softcut.play(v,0)
    softcut.level(v,0)
  end
  self.playing=false
end

-- the file name: rec-I05-261211-103200.wav; with _120bpm when it was recorded on the launch grid,
-- so a drum instrument takes the project tempo instead of guessing one
function Recorder:file_name()
  local name=string.format("rec-I%s-%s",instrument_.hex(self.inst_id or 0),os.date("%y%m%d-%H%M%S"))
  if self.synced then
    name=name..string.format("_%dbpm",math.floor(clock.get_tempo()+0.5))
  end
  return name..".wav"
end

-- ENTER on the trim page: write the kept part, then load it (check_written)
function Recorder:save()
  self:stop_preview()
  os.execute("mkdir -p "..Recorder.folder())
  self.path=Recorder.folder()..self:file_name()
  local start,dur=self.trim[1],self.trim[2]-self.trim[1]
  if self:setup().stereo then
    softcut.buffer_write_stereo(self.path,start,dur)
  else
    softcut.buffer_write_mono(self.path,start,dur,1)
  end
  self.written_size=nil
  self.save_started=util.time()
  self.state="saving"
  show_message("saving...")
end

-- softcut writes in the background: load the file once its size stops changing
function Recorder:check_written()
  local size=nil
  local f=io.open(self.path,"rb")
  if f~=nil then
    size=f:seek("end")
    f:close()
  end
  if size~=nil and size>44 and size==self.written_size then
    self.state="setup"
    local inst=instruments[self.inst_id]
    if inst~=nil and self.on_saved~=nil then
      self.on_saved(inst,self.path)
    end
    return
  end
  self.written_size=size
  if util.time()-self.save_started>10 then
    show_message("could not save")
    self.state="trim"
  end
end

function Recorder:busy()
  return ARMED[self.state] or self.state=="saving"
end

-- keys; returns true when the page should close
function Recorder:keyboard(k,v)
  if v==0 then
    return false
  end
  if self.state=="setup" then
    if k=="UP" or k=="DOWN" then
      self.row=(self.row-1+(k=="UP" and -1 or 1))%ROWS+1
    elseif k=="LEFT" or k=="RIGHT" or k=="SHIFT+LEFT" or k=="SHIFT+RIGHT" then
      local d=(k=="LEFT" or k=="SHIFT+LEFT") and -1 or 1
      if self.row==1 then
        self.source=util.clamp(self.source+d,1,#Recorder.SOURCES)
      elseif self.row==2 then
        self.start=util.clamp(self.start+d,1,#Recorder.STARTS)
      else
        self:change_level(k:find("SHIFT") and d*6 or d)
      end
    elseif k=="BACKSPACE" and v==1 and self.row==3 then
      self.level_db=0
    elseif k=="ENTER" and v==1 then
      self:arm()
    end
  elseif ARMED[self.state] then
    if k=="LEFT" or k=="RIGHT" then
      self:change_level(k=="LEFT" and -1 or 1)
    elseif k=="SHIFT+LEFT" or k=="SHIFT+RIGHT" then
      self:change_level(k=="SHIFT+LEFT" and -6 or 6)
    elseif k=="ENTER" and v==1 then
      if self.state=="stopping" then
        self:finish() -- a second ENTER doesn't wait for the boundary
      else
        self:stop()
      end
    end
  elseif self.state=="trim" then
    if k=="CTRL+LEFT" and v==1 then
      self.marker=1
    elseif k=="CTRL+RIGHT" and v==1 then
      self.marker=2
    elseif k=="LEFT" or k=="RIGHT" then
      self:move_marker(k=="LEFT" and -1 or 1)
    elseif k=="SHIFT+LEFT" or k=="SHIFT+RIGHT" then
      self:move_marker(k=="SHIFT+LEFT" and -10 or 10)
    elseif k=="SPACE" and v==1 then
      self:preview()
    elseif k=="ENTER" and v==1 then
      self:save()
    elseif k=="BACKSPACE" and v==1 then
      self:discard()
      show_message("take thrown away")
    end
  end
  return false
end

function Recorder:enc(k,d)
  if self.state=="setup" then
    if k==2 then
      self.row=util.clamp(self.row+(d>0 and 1 or -1),1,ROWS)
    elseif k==3 then
      self:keyboard(d>0 and "RIGHT" or "LEFT",1)
    end
  elseif ARMED[self.state] then
    if k==3 then
      self:change_level(d>0 and 1 or -1)
    end
  elseif self.state=="trim" then
    if k==2 then
      self.marker=d>0 and 2 or 1
    elseif k==3 then
      self:move_marker(d)
    end
  end
end

local function seconds(t)
  return string.format("%.2f s",t)
end

-- norns meters: crone's peak amplitude 0-1, looked up in this table (IEC 60268 taper, 32 points
-- evenly spaced in amplitude), times 64
local VU_TABLE={0.0,0.3018581857609061,0.3962114306366651,0.49056467551242405,0.5335667553239385,
  0.5708631501283147,0.6081595449326909,0.645455939737067,0.6827523345414431,0.7200487293458193,
  0.7523227322011328,0.7641168878106025,0.7759110434200724,0.7877051990295422,0.7994993546390121,
  0.8112935102484821,0.8230876658579519,0.8348818214674217,0.8466759770768917,0.8584701326863615,
  0.8702642882958314,0.8820584439053013,0.8938525995147711,0.9056467551242411,0.9174409107337109,
  0.9292350663431808,0.9410292219526505,0.9528233775621207,0.9646175331715904,0.9764116887810603,
  0.9882058443905303,1.0}

local function amp_to_pos(a)
  if a>=1 then
    return 1
  end
  local f=math.max(a,0)*31
  local i=math.floor(f)
  return VU_TABLE[i+1]+(VU_TABLE[i+2]-VU_TABLE[i+1])*(f-i)
end

local function pos_to_amp(p)
  if p<=0 then
    return 0
  end
  for i=1,31 do
    if p<=VU_TABLE[i+1] then
      return (i-1+(p-VU_TABLE[i])/(VU_TABLE[i+1]-VU_TABLE[i]))/31
    end
  end
  return 1
end
Recorder.amp_to_pos=amp_to_pos
Recorder.pos_to_amp=pos_to_amp

-- how far a meter goes for a norns meter value (0-64) once the record level is applied,
-- and whether that is at or over full scale
function Recorder:meter(vu)
  local a=pos_to_amp(util.clamp((vu or 0)/64,0,1))*self:gain()
  return amp_to_pos(a),a>=0.99
end

-- what goes into the recording: two bars, the inputs (or, resampling, the output) after the level
function Recorder:draw_meters(y)
  local st=self:setup()
  local base=st.resample and 2 or 0
  for c=1,2 do
    local frac,over=self:meter(self.vu[base+c])
    local yy=y+(c-1)*4
    screen.level(2)
    screen.rect(10,yy,108,2)
    screen.fill()
    screen.level(over and 15 or 10)
    screen.rect(10,yy,math.floor(108*frac+0.5),2)
    screen.fill()
    screen.level(look.text)
    screen.move(2,yy+3)
    screen.text(c==1 and "L" or "R")
    if over then
      screen.level(15)
      screen.move(127,yy+3)
      screen.text_right("!")
    end
  end
end

function Recorder:level_text()
  if self.level_db==0 then
    return "0 dB"
  end
  return string.format("%+d dB",self.level_db)
end

function Recorder:redraw(inst)
  if _norns~=nil and _norns.vu~=self.vu_fn then
    _norns.vu=self.vu_fn
  end
  -- header
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text("REC I"..instrument_.hex(self.inst_id or inst.id)..((inst.name or "")~="" and " "..inst.name or ""))
  screen.move(127,6)
  local status={setup="ready",armed="waiting",counting="count-in",recording="recording",stopping="stopping",
    trim="trim",saving="saving"}
  screen.text_right(self.playing and "playing" or status[self.state])

  if self.state=="setup" then
    local rows={{"source",Recorder.SOURCES[self.source]},{"start",Recorder.STARTS[self.start]},
      {"level",self:level_text()}}
    for i,r in ipairs(rows) do
      local y=8*i+9
      if i==self.row then
        screen.level(look.row_bg)
        screen.rect(0,y-6,128,8)
        screen.fill()
      end
      screen.level(i==self.row and look.selected or look.text)
      screen.move(4,y)
      screen.text(r[1])
      screen.move(127,y)
      screen.text_right(r[2])
    end
    self:draw_meters(36)
    screen.level(look.text)
    screen.move(64,60)
    local click=""
    if metro_mode()>1 then
      click=self:setup().resample and ", no click" or (metro_mode()==3 and ", count-in" or ", click")
    end
    screen.text_center("ENTER: record, 60 s"..click)
  elseif ARMED[self.state] then
    local big
    if self.state=="counting" then
      big=tostring(math.max(self.count_left,1))
    elseif self.state=="armed" then
      big="--.-"
    else
      big=string.format("%.1f",util.time()-self.started)
    end
    screen.level(look.content)
    screen.font_size(16)
    screen.move(64,28)
    screen.text_center(big)
    screen.font_size(8)
    screen.level(look.text)
    screen.move(127,34)
    screen.text_right("level "..self:level_text())
    self:draw_meters(36)
    screen.level(look.text)
    screen.move(64,60)
    if self.state=="armed" then
      screen.text_center("starts on the next launch")
    elseif self.state=="counting" then
      screen.text_center("count-in, ENTER: cancel")
    elseif self.state=="stopping" then
      screen.text_center("stops on the next launch")
    else
      screen.text_center("ENTER: stop")
    end
  else
    -- trim: the waveform, kept part bright, the two markers
    local x0,top,h=4,10,36
    local mid=top+h/2
    local n=#self.wave
    for i=1,n do
      local t=(i-0.5)/n*self.length
      local kept=t>=self.trim[1] and t<=self.trim[2]
      local a=util.clamp(self.wave[i],0,1)*h/2
      screen.level(kept and 10 or 2)
      screen.move(x0+i-1,mid-a)
      screen.line(x0+i-1,mid+a+1)
      screen.stroke()
    end
    for m=1,2 do
      local x=x0+math.floor(self.trim[m]/math.max(self.length,0.001)*WAVE_POINTS+0.5)
      screen.level(m==self.marker and look.selected or look.text)
      screen.move(x,top-1)
      screen.line(x,top+h+1)
      screen.stroke()
    end
    screen.level(self.marker==1 and look.selected or look.text)
    screen.move(1,54)
    screen.text("s "..seconds(self.trim[1]))
    screen.level(self.marker==2 and look.selected or look.text)
    screen.move(127,54)
    screen.text_right("e "..seconds(self.trim[2]))
    screen.level(look.text)
    screen.move(64,54)
    screen.text_center(seconds(self.trim[2]-self.trim[1]))
    screen.move(64,62)
    screen.text_center(self.state=="saving" and "saving..." or "ENTER: use it  BKSP: again")
  end
end

-- leaving the page: an unsaved take is lost, and the level meter goes back to norns
function Recorder:close()
  if self.state~="saving" then
    self:discard()
  end
  if _norns~=nil and _norns.vu==self.vu_fn then
    _norns.vu=norns.none
  end
end

return Recorder
