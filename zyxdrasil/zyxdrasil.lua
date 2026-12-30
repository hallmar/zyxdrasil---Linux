-- zyxdrasil 1.0.0
-- based on zyxdrasil 3.0.1
--
--
-- zyxdrasil.norns.online
--
--
--
--    ▼ instructions below ▼
--
-- E1/E2/E3 change parameters
-- K2/K3 change clade
-- K1+K2 mutes
-- K1+K3 plays
--
-- keyboard quickstart
--
-- ctrl+p plays
-- ctrl+<num> change clade
-- tab toggles sample mode
-- ctrl+s saves and parses
--
-- see zyxdrasil.norns.online
--    for further help.
--
if not string.find(package.cpath,"/home/we/dust/code/zyxdrasil/lib/") then
  package.cpath=package.cpath..";/home/we/dust/code/zyxdrasil/lib/?.so"
end
json=require("cjson")
look=include("lib/look") -- the screen levels every page shares
PAGE_ROWS=4 -- PAGE UP/DOWN: rows per press, on the Pattern screen and in the menus (once per press, no repeat)
parse_chain=include("lib/parse_chain")
schema=include("lib/instrument_schema") -- instrument types, fields, defaults, shortcodes, default knobs
lfo_=include("lib/lfo") -- the 4 LFOs of an instrument: shapes, modes, what they can move
lfopage_=include("lib/lfopage") -- the LFO page (CTRL+I on the Instrument screen)
instrument_=include("lib/instrument") -- instruments table, get_instrument(n), load/save of one instrument
kitlist_=include("lib/kitlist") -- the oilcan kit list of the Instrument screen
instlib_=include("lib/instlib") -- the instrument library: save and load on the Instrument screen's top row
recorder_=include("lib/recorder") -- the record page (CTRL+R on the Instrument screen): softcut takes into samples
clade_= include("lib/clade") -- the Instrument screen (CTRL+I)
trackview_=include("lib/trackview") -- the Track screen (CTRL+J)
track_= include("lib/track") -- this is the new track, it's only 8 of them. This is the container for Patterns/TLI and a chosen clade.
pattern_= include("lib/pattern") -- this is the new pattern file, this contains a link to what vterm is used and what clade is used. They can be changed individually per pattern.
fxview_=include("lib/fxview") -- the FX screen (CTRL+K on the Project screen): reverb, delay and flanger
audiopages_=include("lib/audiopages") -- the AUDIO IN and AUDIO OUT screens (ENTER on the Mixer's in / out)
patternview_=include("lib/patternview") -- the Pattern settings screen (CTRL+P on the Pattern screen); after pattern: uses FOLLOW_ACTIONS
scales_=include("lib/scales") -- the scales "to scale" brings a line's notes to, in norns' order
patternops_=include("lib/patternops") -- the rewrite list (CTRL+B on the Pattern screen) and the '"' repeat
instundo_=include("lib/instundo") -- undo and redo on the Instrument screen
bounce_=include("lib/bounce") -- CTRL+B on a slot of the Project screen: its audio as a clip, or a .mid file
midilearn_=include("lib/midilearn") -- CTRL+SHIFT+M: map the next controller to the row under the cursor
lap_=include("lib/lap") -- the lap timer of the Project screen
launchpad_=include("lib/launchpad") -- a Launchpad Pro: the grid's pages on 8 by 8 pads
uses_=include("lib/uses") -- where a pattern or an instrument is used (CTRL+F)
vterm_=include("lib/vterm")
sample_=include("lib/sample")
viewselect_=include("lib/viewselect")
installer_=include("lib/installer")
project_=include("lib/project")
ggrid_=include("lib/ggrid") -- the grid (16x8): pattern launching, mute, solo, retrig hold, transport, note page
garc_=include("lib/garc") -- the arc: rings 1-4 are the selected track's knobs 1-4; a press names it
midifb_=include("lib/midifb") -- MIDI feedback: mapped knob 1-4 params send their live value back
help_=include("lib/help") -- the help page (CTRL+H; again closes it) of the screens
help_page=help_:new()
midifile_=include("lib/midifile") -- .mid files read, and turned into pattern text
midiimport_=include("lib/midiimport") -- the MIDI import page (CTRL+O on the Pattern screen)
tracker_=include("lib/tracker")
mixer_=include("lib/mixer")
lseq_=include("lib/lseq")
tli_=include("lib/tli")
projectfile_=include("lib/projectfile") -- project save and load: data/zyxdrasil/projects/<name>/
merge_=include("lib/merge") -- merging another project or a zxcvbn PSET into the open one (Project settings)
bundle_=include("lib/bundle") -- a project zipped with its samples, to move it to another norns
projectmenu_=include("lib/projectmenu") -- the project menu (CTRL+S on the Project screen)
tli=tli_:new()
lattice=require("lattice")
musicutil=require("musicutil")
UI=require("ui")

test = 0 --test flag
-- the debug switch (PARAMETERS > debug log): per-note and per-change messages in the log, Lua and engine
DEBUG=false
function dprint(...)
  if DEBUG then
    print(...)
  end
end
FOLLOW_AFTER_MAX=64 -- most plays before a follow action (follow_after)
zyx_ready=false -- set once params are banged, so knob params don't count as "moved" at startup
shown_sample=nil -- the sample object on screen right now (the engine watches its playhead)
shown_clip=nil -- the last clip sample shown on its sample screen (its listen loop stops when it's left)
-- globals
engine.name="zyxdrasil" or nil

vterm_clipboard = {} --add general clipboard to enable copy paste between patterns
vterm_clipboard_all ={} --add clipboard for all of the text for a clade

debounce_fn={}
osc_fun={}
cpu_usage={}
screen_fade_in=0
norns_keyboard=0

function init()
  -- check if engine file exists
  Needs_Restart=false
  -- rest of init()
  
  recorder=recorder_:new() -- one, shared: a take carries on while you look at other screens

  -- setup screens
  screens={}
  screen_ind=1
  table.insert(screens,installer_:new())
  table.insert(screens,project_:new())
  table.insert(screens,tracker_:new())
  table.insert(screens,mixer_:new())
  table.insert(screens,clade_:new()) -- 5: Instrument screen
  table.insert(screens,trackview_:new()) -- 6: Track screen
  table.insert(screens,patternview_:new()) -- 7: Pattern settings screen
  table.insert(screens,fxview_:new({build=fxview_.fx_rows,ROWS={}})) -- 8: FX screen
  table.insert(screens,projectmenu_:new()) -- 9: project menu (save, load)
  table.insert(screens,audiopages_.new_in()) -- 10: AUDIO IN screen (ENTER on the Mixer's in strip)
  table.insert(screens,audiopages_.new_out()) -- 11: AUDIO OUT screen (ENTER on the Mixer's out strip, or CTRL+L there)
  table.insert(screens,uses_:new()) -- 12: where it is used (CTRL+F on the Project, Pattern and Instrument screens)

  clock.run(function()
    while true do
      clock.sleep(5)
      autosave_tick()
    end
  end)

  -- the LFOs on MIDI instruments' cc rows run in Lua, 50 times a second (track:cc_tick)
  clock.run(function()
    while true do
      clock.sleep(0.02)
      for _,t in ipairs(tracks or {}) do
        local ok,err=pcall(t.cc_tick,t)
        if not ok then
          print("cc lfo: "..tostring(err))
        end
      end
    end
  end)

  -- startupclock
  clock.run(function()
    while true do
      debounce_params()
      refresh_midi_names()
      lfo_.check_tempo() -- the engine's LFOs follow the tempo
      for _,t in ipairs(tracks or {}) do
        t:flush_live() -- live values that waited for the rate cap
      end
      recorder:tick() -- the 60 s limit, previews, files being written
      midifb_.tick() -- MIDI feedback: knob values back to the controller
      bundle_.tick() -- a bundle being zipped or unzipped
      lap_.tick() -- the lap timer
      clock.sleep(1/15)
      redraw()
    end
  end)

  screens[1]:check_install()
end

function init2()
  -- setup keyboard stuff
  ctrl_on=false
  shift_on=false
  alt_on=false
  meta_on=false

  codes_keyboard={}
  for i,v in pairs(keyboard.codes) do
    codes_keyboard[v]=tonumber(i)
  end

  screen_ind=2
  show_message("zyxdrasil ready.",2)
  osc.event=osc_received
  -- make the default pages
  os.execute("mkdir -p ".._path.data.."zyxdrasil/meta")
  os.execute("mkdir -p "..projectfile_.folder())
  os.execute("mkdir -p "..bundle_.folder())
  os.execute("mkdir -p "..midiimport_.start_dir()) -- .mid files to import (CTRL+O on the Pattern screen)
  -- waveform data and pictures, and the slices: the file browser makes waveforms before any
  -- sample is loaded (which made these too)
  for _,d in ipairs({"dats","cursors","pngs"}) do
    os.execute("mkdir -p ".._path.data.."zyxdrasil/"..d)
  end
  os.execute(_path.code.."zyxdrasil/lib/oscconnect/run.sh &")
  os.execute(_path.code.."zyxdrasil/lib/osccpu/run.sh &")

  -- choose audiowaveform binary
  audiowaveform="audiowaveform"
  local foo=util.os_capture(audiowaveform.." --help")
  if not string.find(foo,"Options") then
    audiowaveform="/home/we/dust/code/zyxdrasil/lib/audiowaveform"
  end

  -- get the mx.samples availability
  local foo=util.os_capture("find ".._path.audio.."mx.samples/ -mindepth 1 -maxdepth 1 -type d -printf '%f\n'")
  mx_sample_options={"none"}
  for _,v in ipairs(tli.string_split(foo)) do
    table.insert(mx_sample_options,v)
  end

  -- add major parameters
  params:add_separator("zyxdrasil","zyxdrasil") --add separator if some mod is adding menu items
  params:add{type="binary",name="play",id="play",behavior="toggle",action=function(v) -- TODO: make this just one global param
    -- reset the clocks if this is the first thing to play
    if v==1 then
      reset_clocks()
      transport_pulse=0
      lfo_.transport_start() -- every LFO restarts
    end
    for i=1,8 do 
      -- reset tracks playing.
      tracks[i].PlayIndex = 0 --start at the beginning of pattern!
      tracks[i].CurrentPtn = tracks[i].PtnStart -- reset to start of island
      if v==0 then
        tracks[i].shortcode_reverb=false -- a reverb shortcode only keeps the reverb on while playing
      end
      if v==1 then
        -- a fresh start: nothing left queued from before, the play count starts over
        tracks[i].queuedRow=nil
        tracks[i].queuedPtn=nil
        tracks[i].play_count=0
        tracks[i].round_row=nil -- and so do the rounds of its pattern (q100!2)
      end
    end
    check_reverb()
    check_flanger()
  end} 
  params:add_option("launch_quant","launch quantize",LAUNCH_QUANT_OPTIONS,LAUNCH_QUANT_DEFAULT)
  params:add_option("swing","swing",SWING_OPTIONS,1)
  params:add_option("autosave","autosave",{"on","off"},1) -- a recovery copy, while stopped (autosave_tick)
  params:add_option("midi_feedback","MIDI feedback",{"off","on"},1)
  params:set_action("midi_feedback",function(v) midifb_.reset() end) -- on: send all of it
  -- the record page's metronome (lib/recorder.lua): a click on each beat while armed and recording;
  -- count-in: a bar of clicks before a take that starts now. Never with resample (it would be recorded)
  -- the lap timer (lib/lap.lua): the time since a named row started to play, on the Project screen
  params:add_option("lap_timer","lap timer",{"off","on"},1)
  params:hide("lap_timer")
  params:add_option("metronome","metronome",{"off","on","count-in"},1)
  params:add_control("metronome_level","metronome level",controlspec.new(-40,6,"lin",0.5,-12,"dB"))
  -- on the Project settings page (CTRL+U) only; still saved with the project and PSETs
  params:hide("launch_quant")
  params:hide("swing")
  params:hide("midi_feedback")
  params:hide("metronome")
  params:hide("metronome_level")
  params:add_binary("debug_log","debug log","toggle",0)
  params:set_action("debug_log",function(v)
    DEBUG=v==1
    engine.debug(v)
  end)

  params_meta()
  add_midi_devs()
  params_midi()
  params_audioin()
  ggrid_.add_params()
  launchpad_.add_params()
  params_sidechain()
  params_reverb()
  params_flanger()
  params_throws()
  params_djfilter()
  params_mixfx()
  params_kick()
  params_mixer()

  local charset={} do -- [0-9a-zA-Z]
    for c=48,57 do table.insert(charset,string.char(c)) end
    for c=65,90 do table.insert(charset,string.char(c)) end
    for c=97,122 do table.insert(charset,string.char(c)) end
  end

  random_string=function (length)
    if not length or length<=0 then return '' end
    math.randomseed(os.clock()^5)
    return random_string(length-1)..charset[math.random(1,#charset)]
  end
  params:add_text("random_string","random_string",random_string(8))
  params:hide("random_string")
  dprint("RANDOM STRING",params:string("random_string"))

  -- tracks. Instruments are created on demand (get_instrument), never up front.
  track_count = 8
  params:add_number("track","track",1,track_count,1)
  params:set_action("track",function(x)
    TP_x=x -- CTRL+1..8 and the Project screen select the same track
  end)
  pattern_count = 256 -- init patterns before tracks since tracks requires the patterns global var 
  patterns={} --initiate patterns table. 
  -- the patterns table is a dynamically updating table with patterns. Each time the user presses ctrl+right then
  -- I check if the pattern no. in the track_patterns array exists in this table, if it does then do nothing. If it
  -- doesn't then create a new pattern object in the patterns array. (see addPtn in track.lua)
  TP_x = 1 --indicator positions for 2D array for knowing which pattern and track is selected.
  TP_y = 1 --indicator positions for 2D array for knowing which pattern and track is selected.
  tracks={} -- new track definition, reduce to 8. Immutable number!!!
 
  for i=1,track_count do
    table.insert(tracks,track_:new{id=i})
  end
if (test == 1) then
    track_patterns[1][1] = 1
    track_patterns[1][2] = 2
    track_patterns[1][4] = 3
    tracks[1]:addPtn(1) --add test patterns
    tracks[1]:addPtn(2) --add test patterns
    tracks[1]:addPtn(3)
    patterns[track_patterns[1][1]]:load_text([[c d e f
    ]])
    patterns[track_patterns[1][2]]:load_text([[g g f e
    ]])
    patterns[track_patterns[1][4]]:load_text([[Cmaj7;3
    ]])
  end
  -- define param actions
  params_action()

  -- add lookups
  params.id_to_name={}
  params.name_to_id={}
  for i,p in ipairs(params.params) do
    -- matrix_depth_1_cell  nil
    if p.name~=nil then
      params.id_to_name[p.id]=p.name
      params.name_to_id[p.name]=p.id
    end
  end

  -- bang params
  params:bang()
  monitor_hold(true) -- the inputs through the engine only, while the script runs
  zyx_ready=true
  if projectfile_.recovery_info()~=nil then
    -- the script ended last time with work that was not saved
    clock.run(function()
      clock.sleep(2)
      show_message("unsaved work found: CTRL+U, recover",6)
    end)
  end

  local last_project=util.file_exists(_path.data.."zyxdrasil/meta/load_default") and projectfile_.last() or nil
  if last_project~=nil then
    -- the last project saved or loaded
    print("zyxdrasil: loading project "..last_project)
    local ok,why=projectfile_.load(last_project)
    if not ok then
      print("zyxdrasil: "..tostring(why))
    end
    autosave_saved()
    params:set("load_default",2)
  elseif util.file_exists(_path.data.."zyxdrasil/meta/load_default") then
    -- no project yet: the last PSET, as before projects
    dprint(_path.data.."zyxdrasil/pset-last.txt")
    local f=io.open(_path.data.."zyxdrasil/pset-last.txt","rb")
    local content=f:read("*all")
    f:close()
    dprint(content)
    if content~=nil and tonumber(content)~=nil then
      print("zyxdrasil: loading default")
      local default_file=string.format("%zyxdrasil/zyxdrasil-%02d.pset",_path.data,tonumber(content))
      print("default loading: "..default_file)
      params:read(default_file)
      params:set("load_default",2)
    end
  end
  autosave_saved() -- what the script starts with counts as saved (the Project screen's hollow mark)

  -- setup clock
   clock_pulse=0
   new_clock_pulse=-1
  -- start lattice
  current_tempo=clock.get_tempo()
  clock_pulse_sync=math.random(24*12,24*48)
  clock.run(function()
    while true do
      pattern_tempo_set=nil -- one pattern tempo per pulse: the lowest track's (track:apply_tempo)
      for _,track in ipairs(tracks) do
        track:emit() --call the emit function that outputs notes for the tracks pattern that is playing.
      end
      recorder:pulse() -- a take armed for the next launch starts (or stops) on the same pulse
      bounce_.pulse() -- a bounce ends with its pattern, or with the transport
      if params:get("play")==1 then
        transport_pulse=transport_pulse+1 -- the shared grid queued patterns launch on
      end
          clock_pulse_sync=math.random(24*12,24*48)
      clock.sync(1/24)
    end
  end)

  -- setup polls
  pitch_polls={}
  pitch_poll_on=false
  pitch_polls_sma={sma(20),sma(20)}
  for i,v in ipairs({"pitch_in_l","pitch_in_r"}) do
    pitch_polls[i]=poll.set(v)
    pitch_polls[i].callback=function(val)
      if val>10 then
        val=pitch_polls_sma[i](val)
        if debounce_fn[v]==nil then
          debounce_fn[v]={1,function() return val end}
        else
          debounce_fn[v]={debounce_fn[v][1]>=15 and 15 or (debounce_fn[v][1]+1),function() return val end}
        end
      end
    end
    pitch_polls[i].time=0.05
    pitch_polls[i]:stop()
  end

  -- softcut removed
  audio.level_adc_cut(1)
  audio.level_eng_cut(0)
  audio.level_tape_cut(1)

  if util.file_exists(_path.data.."zyxdrasil/first") then
    params:read(_path.data.."zyxdrasil/zyxdrasil-01.pset")
    os.execute("rm ".._path.data.."zyxdrasil/first")
    params:set("clock_tempo",150)
  end

  -- setup grid
  g_=ggrid_:new()
  -- setup arc
  a_=garc_:new()
  -- a Launchpad Pro, when one is plugged in
  launchpad_.init()

  -- DEBUG DEBUG
  -- params:set("1play",1 )
  --   params:set("4track_type",2)
  --   params:set("track",4)
  -- params:set("4play",1)
  -- params:set("audioinpanL",0)
  -- params:set("1scale_mode",2)

  --create oilcan folder and move files if it doesn't exist already
  if (util.file_exists(_path.data.."zyxdrasil/oilcan")) == false then
    util.make_dir(_path.data .. 'zyxdrasil/oilcan')
    print("copying oilcan presets")
    os.execute('cp '.. _path.code .. 'zyxdrasil/lib/oilcan_presets/*.oilkit '.. _path.data .. 'zyxdrasil/oilcan/')
  end
  
end

function sma(period)
  local t={}
  function sum(a,...)
    if a then return a+sum(...) else return 0 end
  end
  function average(n)
    if #t==period then table.remove(t,1) end
    t[#t+1]=n
    return sum(table.unpack(t))/#t
  end
  return average
end

function rerun()
  norns.script.load(norns.state.script)
end

function cleanup()
  launchpad_.cleanup() -- the Launchpad back to its own layout
  for _,t in ipairs(tracks or {}) do
    t:midi_flush() -- MIDI that waited for an instrument's timing
  end
  monitor_hold(false) -- the norns's monitor back as it was set
  os.execute("pkill -f oscconnect")
  os.execute("pkill -f osccpu")
end

function reset_clocks()
  --clock_pulse=0
  tli:reset()
end

-- the keys of the keyboard throws (ALT+SHIFT held): key -> {track, kind}
KBD_THROW_KEYS={}
for i,letter in ipairs({"Q","W","E","R","T","Y","U","I"}) do
  KBD_THROW_KEYS[tostring(i)]={i,"reverb"}
  KBD_THROW_KEYS[letter]={i,"delay"}
end
kbd_throws={} -- key -> {track, kind}: the throws held now

-- autosave: while the transport is stopped and nothing was touched for a few seconds, the project
-- is written to a recovery copy (projectfile_.recovery_save: beside the projects, never over one), at
-- most every AUTOSAVE_EVERY seconds and only when a key, an encoder or a norns key was used since the
-- last one. A write holds the script for a moment, so there is none while it plays: it comes at the
-- next stop. Project settings: "autosave" turns it off, "recover unsaved work" loads the copy.
local AUTOSAVE_EVERY=30
local AUTOSAVE_IDLE=3
local autosave={edits=0,saved=0,last=0,touched=0,project=0}

-- something was pressed or turned: there may be work to keep
function autosave_touch()
  autosave.edits=autosave.edits+1
  autosave.touched=util.time()
end

-- something is played (a pad, a MIDI note): no write right now, and nothing new to keep
function autosave_busy()
  autosave.touched=util.time()
end

-- the project was saved or loaded: nothing to keep until the next touch
-- have_texts: the save itself kept what it wrote; else the project is put into text here, to compare with
function autosave_saved(have_texts)
  autosave.saved=autosave.edits
  autosave.project=autosave.edits
  if not have_texts and projectfile_~=nil and projectfile_.mark_saved~=nil then
    projectfile_.mark_saved()
  end
end

-- is there work the saved project does not have? (the hollow play / stop mark of the Project screen,
-- and the warning before a load or a new project.) Anything pressed or turned since the save counts,
-- until an autosave finds the project the same as the saved one: so moving about is forgiven within
-- half a minute of standing still, while stopped.
function project_unsaved()
  return autosave.edits~=autosave.project
end

function autosave_tick()
  if params.lookup["autosave"]==nil or params:get("autosave")~=1 or autosave.edits==autosave.saved then
    return
  end
  local t=util.time()
  if params:get("play")==1 or t-autosave.touched<AUTOSAVE_IDLE or t-autosave.last<AUTOSAVE_EVERY then
    return
  end
  local n=autosave.edits
  local ok,why,same=projectfile_.recovery_save()
  autosave.last=util.time()
  if ok then
    autosave.saved=n
    if same then
      autosave.project=n -- nothing differs from the saved project: nothing to recover either
      projectfile_.recovery_clear()
    end
  end
  print(string.format("zyxdrasil: autosave %s, %d ms",ok and "written" or ("failed: "..tostring(why)),util.round((autosave.last-t)*1000)))
end

function keyboard.code(k,v) --here lots of stuff happens, for example switching screens!!
  if v>0 then
    autosave_touch()
  end
  -- print(codes_keyboard[k])
  --print(alt_on)
  if string.find(k,"CTRL") then
    ctrl_on=v>0
    -- if norns_keyboard>0 then
    --   osc.send({other_norns[norns_keyboard],10111},"/remote/brd",{codes_keyboard[k],v})
    -- end
    do return end
  elseif string.find(k,"SHIFT") then
    shift_on=v>0
    -- if norns_keyboard>0 then
    --   osc.send({other_norns[norns_keyboard],10111},"/remote/brd",{codes_keyboard[k],v})
    -- end
    do return end
  elseif string.find(k,"ALT") then
    alt_on=v>0
    -- if norns_keyboard>0 then
    --   osc.send({other_norns[norns_keyboard],10111},"/remote/brd",{codes_keyboard[k],v})
    -- end
    do return end
  elseif string.find(k,"META") then
    meta_on=v>0
    do return end
  end
  if meta_on and tonumber(k)~=nil and tonumber(k)>=0 and tonumber(k)<=9 then
    norns_keyboard=tonumber(k)-1
    -- if norns_keyboard==0 then
    --   show_message("keyboard->local",3)
    -- else
    --   if norns_keyboard>#other_norns then
    --     norns_keyboard=0
    --   else
    --     show_message("keyboard->"..other_norns[norns_keyboard],3)
    --   end
    -- end
    do return end
  end
  if norns_keyboard>0 then
    -- osc.send({other_norns[norns_keyboard],10111},"/remote/brd",{codes_keyboard[k],v})
    -- do return end
  end
  -- FX throws from the keyboard: ALT+SHIFT with 1-8 opens that track's reverb send, with Q W E R T Y U I
  -- (the keys under the digits) its delay send, for as long as the key is held; several can be held.
  -- The key's release ends it whatever the modifiers are by then.
  if kbd_throws[k]~=nil then
    if v==0 then
      local th=kbd_throws[k]
      kbd_throws[k]=nil
      tracks[th[1]]:throw(th[2],"kbd",false)
    end
    do return end -- (its repeats do nothing, with the modifiers let go too)
  elseif alt_on and shift_on and not ctrl_on and KBD_THROW_KEYS[k]~=nil and tracks~=nil then
    if v==1 and kbd_throws[k]==nil then
      local th=KBD_THROW_KEYS[k]
      kbd_throws[k]=th
      tracks[th[1]]:throw(th[2],"kbd",true)
    end
    do return end
  end
  if alt_on and tonumber(k)~=nil and tonumber(k)>=0 and tonumber(k)<=9 then
    if v==1 then
      -- mute group
      local mute_group=tonumber(k)
      if mute_group==0 then
        mute_group=10
      end
      local do_mute=-1
      for i,_ in ipairs(tracks) do
        if params:get(i.."mute_group")==mute_group then
          if do_mute<0 then
            do_mute=1-params:get(i.."mute")
            break
          end
        end
      end
      for i,_ in ipairs(tracks) do
        if params:get(i.."mute_group")==mute_group then
          params:set(i.."mute",do_mute)
        end
      end
      dprint("MUTE",alt_on,tonumber(k),mute_group,do_mute)
      if do_mute>-1 then
        show_message((do_mute==1 and "muted" or "unmuted").." group "..mute_group)
      end
    end
    do return end
  end
  k=shift_on and "SHIFT+"..k or k
  k=ctrl_on and "CTRL+"..k or k
  k=alt_on and "ALT+"..k or k
  -- help page: CTRL+H on a screen that has one, and it stays: CTRL+H again or ESC closes it, a
  -- screen's key (CTRL+K, P, I, J, L, U) closes it and goes there. While it is up no other key
  -- reaches the screen (lib/help.lua)
  if help_page.on then
    if help_page:keyboard(k,v) then
      do return end
    end
  elseif k=="CTRL+H" then
    if v==1 and screens[screen_ind].help_rows~=nil then
      help_page:open(screens[screen_ind]:help_rows())
    end
    do return end
  end
  if bounce_.active() and bounce_.keyboard(k,v) then -- a bounce asks, or ESC ends it (lib/bounce.lua)
    do return end
  end
  if k=="CTRL+SHIFT+M" then -- MIDI learn on the row under the cursor (lib/midilearn.lua)
    if v==1 then
      midilearn_.key(screens[screen_ind])
    end
    do return end
  elseif k=="ESC" and midilearn_.active() then
    if v==1 then
      midilearn_.cancel()
    end
    do return end
  end
  if k:sub(1,5)=="CTRL+" and tonumber(k:sub(6))~=nil then
    if v==1 then
      local track=tonumber(k:sub(6))
      if track==0 then
        track=8
      end
      params:set("track",track)
      do return end
    end
    -- I want this to switch from pattern view to Clade view
  -- elseif k=="CTRL+I" then
  --   if v==1 then
  --     for i,k in ipairs({"pitch_in_l","pitch_in_l"}) do
  --       if pitch_poll_on then
  --         print("stopping poll")
  --         pitch_polls[i]:stop()
  --       else
  --         print("starting poll")
  --         pitch_polls[i]:start()
  --       end
  --     end
  --     pitch_poll_on=not pitch_poll_on
  --   end
  --   do return end
  elseif k=="CTRL+K" then -- Project screen; on it, CTRL+K opens the FX screen (reverb, delay)
    if v==1 and screen_ind==2 then
      screens[8]:open()
      goto_screen(8)
    elseif v==1 and screen_ind>=2 then
      goto_screen(2)
    end
    do return end
  elseif k=="CTRL+S" and screen_ind==2 then -- quick save (the first time: a name, on the Project settings page)
    if v==1 then
      screens[9]:quick_save()
    end
    do return end
  elseif k=="CTRL+U" then -- the Project settings page (save, load, launch quantize, swing); again: nothing
    if v==1 and screen_ind>=2 and screen_ind~=9 then
      screens[9]:open()
      goto_screen(9)
    end
    do return end
  elseif k=="CTRL+I" then -- Instrument screen, showing the highlighted pattern's instrument; on it, CTRL+I toggles the LFO page
    if v==1 and screen_ind==5 then
      screens[5]:toggle_lfo()
    elseif v==1 and screen_ind>=2 then
      screens[5]:open()
      goto_screen(5)
    end
    do return end
  elseif k=="CTRL+J" then -- Track screen, showing the highlighted track's params
    if v==1 and screen_ind>=2 and screen_ind~=6 then
      screens[6]:open()
      goto_screen(6)
    end
    do return end
  elseif k=="CTRL+P" then -- Pattern screen, showing the highlighted pattern; on it, CTRL+P toggles its settings
    if v==1 and screen_ind==3 then
      screens[7]:open()
      goto_screen(7)
    elseif v==1 and screen_ind>=2 then
      if track_patterns[TP_x][TP_y]~=0 then
        goto_screen(3)
      else
        show_message("no pattern here")
      end
    end
    do return end
  elseif k=="CTRL+F" then -- where it is used: the pattern under the cursor, or the instrument shown
    if v==1 then
      if screen_ind==12 then
        goto_screen(screens[12].back)
      elseif screen_ind==2 or (screen_ind==3 and screens[3].mode=="vterm") then
        local n=track_patterns[TP_x][TP_y]
        if n==0 or patterns[n]==nil then
          show_message("no pattern here")
        else
          screens[12]:ask("pattern",n,screen_ind)
          goto_screen(12)
        end
      elseif screen_ind==5 and screens[5].mode=="fields" then
        screens[12]:ask("instrument",screens[5]:inst().id,5)
        goto_screen(12)
      end
    end
    do return end
  elseif k=="CTRL+SPACE" then -- queue the slots marked with SPACE, or else queue/unqueue the highlighted pattern
    if v==1 and next(queue_marks)~=nil then
      queue_marked() -- no message: the screen shows the queued slots blinking
    elseif v==1 then
      queue_slot(TP_x,TP_y,true)
    end
    do return end
  elseif k=="CTRL+SHIFT+SPACE" then -- queue the whole row
    if v==1 then
      for i=1,8 do
        tracks[i]:playPtn(TP_y)
      end
      show_message("queueing whole row")
    end
    do return end
  elseif k=="CTRL+ENTER" then -- play or stop everything
    if v==1 then
      if params:get("play")==1 then
        stop()
      else
        play()
      end
    end
    do return end
  elseif k=="CTRL+SHIFT+ENTER" then
    if v==1 then
      stop_all()
    end
    do return end
  elseif k=="CTRL+L" then -- mixer; on it, CTRL+L opens AUDIO OUT (the effects on the whole mix)
    if v==1 then
      if screen_ind==4 then
        screens[11]:open()
        goto_screen(11)
      elseif screen_ind==10 or screen_ind==11 then
        goto_screen(4)
      elseif screen_ind>=2 then
        mixer_came_from=screen_ind
        goto_screen(4)
      end
    end
    do return end
  elseif k=="ESC" and screen_ind==4 then -- Mixer: back to where the Mixer was opened from
    if v==1 then
      goto_screen(mixer_came_from or 2)
    end
    do return end
  elseif k=="ENTER" and screen_ind==4 and (screens[4]:selected()=="in" or screens[4]:selected()=="out") then
    if v==1 and screens[4]:selected()=="in" and audioin_external()~=nil then
      show_message("audio in: T"..audioin_external().." external")
    elseif v==1 then -- the in / out strip: its AUDIO IN / AUDIO OUT screen
      local n=screens[4]:selected()=="in" and 10 or 11
      screens[n]:open()
      goto_screen(n)
    end
    do return end
  elseif (k=="ENTER" or k=="ESC") and (screen_ind==10 or screen_ind==11) then -- AUDIO IN / OUT: back to the Mixer
    if v==1 then
      goto_screen(4)
    end
    do return end
  end
  screens[screen_ind]:keyboard(k,v)
end

-- switch screens. The engine's mixer metering runs only while the Mixer screen is shown.
function goto_screen(n)
  if n==screen_ind then
    return
  end
  midilearn_.cancel(true) -- a wait for a controller was for a row of the screen that goes
  if screen_ind==4 then
    engine.mixer(0)
    screens[4]:vu_off() -- stop listening to the norns in/out levels
  end
  if n==4 then
    engine.mixer(1)
  end
  help_page:reset()
  if screen_ind==2 then
    screens[2]:stop_naming() -- a row name being typed is done when you leave the Project screen
    screens[2]:release_throws() -- and K2/K3 throws end
    screens[2]:cancel_placing() -- and so does placing a merge
  end
  if screen_ind==3 then
    screens[3].sample_from=nil -- the sample view opened from the Project screen: TAB is the Pattern screen's again
  end
  if screen_ind==6 then
    screens[6]:release_hold() -- a retrig hold started on the Track screen ends when you leave it
  end
  screen_ind=n
end

function has_value (tab, val)
  for index, value in ipairs(tab) do
      if value == val then
          return true
      end
  end
  return false
end

-- OSC messages from the helper programs. aubiogo (onset detection for drum samples) sends
-- /progressbar while it works and /aubiodone with the result.
function osc_received(path,args,from)
  if path=="/aubiodone" then
    -- args: the request id (instrument number + 1000 * request number), the result as json
    local id=math.floor(tonumber(args[1]) or 0)
    local inst=instruments[id%1000]
    local smp=inst~=nil and inst.sample_obj or nil
    if smp~=nil then
      smp:got_onsets(args[2],id//1000)
    else
      print("onsets for instrument "..(id%1000)..", which has no sample")
    end
  elseif path=="peak" then
    -- a sample's peak, for normalize: the instrument number, the peak
    local inst=instruments[math.floor(tonumber(args[1]) or 0)]
    if inst~=nil and inst.sample_obj~=nil then
      inst.sample_obj:got_peak(tonumber(args[2]) or 0)
    end
  elseif path=="/osccpu" then
    cpu_usage[args[1]]=tonumber(args[2]) -- from lib/osccpu: process name, CPU %
  elseif path=="amplitude" then
    screens[4]:set_levels(args) -- mixer meters, sent while the Mixer screen is shown
  elseif path=="/progressbar" then
    show_message("determining onsets",2)
    show_progress(tonumber(args[2]) or 0)
  elseif path=="progress" then
    -- a sample voice's position (seconds) and its instrument: the sample screen's playhead
    local id=math.floor(tonumber(args[2]) or 0)
    if shown_sample~=nil and id>0 and shown_sample.id==id then
      shown_sample:set_position(tonumber(args[1]) or 0)
    end
  elseif path=="audition" then
    if file_picker~=nil then
      file_picker:set_pos(tonumber(args[1]) or 0) -- the picker's preview: where it is
    end
  end
end

function show_progress(val)
  show_message_progress=util.clamp(val,0,100)
end

function show_message(message,seconds)
  seconds=seconds or 2
  show_message_clock=10*seconds
  show_message_text=message
end

function play(sync_receive)
  local dev_list_temp = {} --temp array
  local dev_temp = {}
  local nb_check
  local midi_device_name
  params:set("play",1)
  for i=1,8 do
    --tracks[i]:playPtn(TP_y) --start all patterns in row
    if tracks[i]:type()==TYPE_MIDI and sync_receive ~= 1 then
      dev_temp = tracks[i]:val("midi_dev")
      midi_device_name = midi_device[dev_temp] and midi_device[dev_temp].name or "none"
      nb_check = string.find(midi_device_name,"nb")
      if(has_value(dev_list_temp,dev_temp) == false and nb_check == nil and dev_temp ~= params:get("midi_dev_sync") ) then
        dev_list_temp[i] = dev_temp
        midi_device[dev_temp].start()
      end
    end
  end
  dev_list_temp = {} --temp array
  show_message("start")
end

-- stop all (CTRL+SHIFT+ENTER): the transport stops and every sound stops now, long samples too
-- (a 20 ms fade, no click), the file picker's preview as well
function stop_all()
  stop()
  for i=1,8 do
    tracks[i]:release_notes() -- also forgets the notes it holds
  end
  engine.stop_all()
  lap_.reset() -- the lap timer starts over
  if file_picker~=nil and file_picker.is_playing then
    file_picker:audition(false)
  end
  if shown_clip~=nil then
    shown_clip.auditioning=false -- the clip's listen loop was among the voices stopped
  end
  show_message("stop all")
end

function stop(sync_receive)
  local dev_list_temp = {} --temp array
  local dev_temp = {}
  local nb_check
  local midi_device_name
  show_message("stop")
  params:set("play",0)
  for i=1,8 do
    if tracks[i]:type()==TYPE_MIDI and sync_receive ~= 1 then
      dev_temp = tracks[i]:val("midi_dev")
      midi_device_name = midi_device[dev_temp] and midi_device[dev_temp].name or "none"
      nb_check = string.find(midi_device_name,"nb")
      if(has_value(dev_list_temp,dev_temp) == false and nb_check == nil and dev_temp ~= params:get("midi_dev_sync") ) then 
        dev_list_temp[i] = dev_temp
        midi_device[dev_temp].stop()
      end
    end
  end
  dev_list_temp = {} --temp array
end


-- the message box inverts its text with DIFFERENCE, which is blend mode 13 before norns 250530
-- and 12 from then on (norns PR #1809 renumbered the modes; on older norns the name
-- "difference" pointed at the wrong mode, so the number is chosen here)
local BLEND_DIFFERENCE=(tonumber(norns.version.update) or 0)>=250530 and 12 or 13

-- a message as lines that fit the screen: broken between words, and inside a word (a file name)
-- that is wider than the screen by itself. width(s): the text's width in pixels
local MESSAGE_WIDTH=116
function message_lines(text,width,max)
  max=max or MESSAGE_WIDTH
  local lines={}
  local line=""
  local function put(word)
    local try=line=="" and word or (line.." "..word)
    if width(try)<=max then
      line=try
      return
    end
    if line~="" then
      table.insert(lines,line)
      line=""
    end
    while width(word)>max and #word>1 do
      local n=#word-1
      while n>1 and width(word:sub(1,n))>max do
        n=n-1
      end
      table.insert(lines,word:sub(1,n))
      word=word:sub(n+1)
    end
    line=word
  end
  for word in tostring(text):gmatch("%S+") do
    put(word)
  end
  if line~="" or #lines==0 then
    table.insert(lines,line)
  end
  return lines
end

local message_wrapped={text=nil,lines={},w=0}

function draw_message()
  if show_message_clock~=nil and show_message_text~=nil and show_message_clock>0 and show_message_text~="" then
    show_message_clock=show_message_clock-1
    screen.blend_mode(0)
    if message_wrapped.text~=show_message_text then
      local lines=message_lines(show_message_text,screen.text_extents)
      local widest=0
      for _,l in ipairs(lines) do
        widest=math.max(widest,screen.text_extents(l))
      end
      message_wrapped={text=show_message_text,lines=lines,w=widest+8}
    end
    local lines=message_wrapped.lines
    local x=64
    local h=8*#lines+2
    local y=util.clamp(33-math.floor(h/2),0,64-h) -- one line: where it always was
    local w=message_wrapped.w
    screen.rect(x-w/2,y,w+2,h)
    screen.level(0)
    screen.fill()
    screen.rect(x-w/2,y,w+2,h)
    screen.level(screen_fade_in)
    screen.stroke()
    screen.level(math.floor(screen_fade_in*2/3))
    for i,l in ipairs(lines) do
      screen.move(x,y+7+(i-1)*8)
      screen.text_center(l)
    end
    if show_message_progress~=nil and show_message_progress>0 then
      -- screen.update()
      screen.blend_mode(BLEND_DIFFERENCE)
      screen.rect(x-w/2,y,w*(show_message_progress/100)+2,h-1)
      screen.level(math.floor(screen_fade_in*2/3))
      screen.fill()
      screen.blend_mode(0)
    else
      -- screen.update()
      screen.blend_mode(BLEND_DIFFERENCE)
      screen.rect(x-w/2,y,w+2,h-1)
      screen.level(math.floor(screen_fade_in*2/3))
      screen.fill()
      screen.blend_mode(0)
      screen.level(0)
      screen.rect(x-w/2,y,w+2,h)
      screen.stroke()
    end
    if show_message_clock==0 then
      show_message_text=""
      show_message_progress=0
    end
  end
end

function debounce_params()
  for k,v in pairs(debounce_fn) do
    if v~=nil and v[1]~=nil and v[1]>0 then
      v[1]=v[1]-1
      if v[1]~=nil and v[1]==0 then
        if v[2]~=nil then
          local status,err=pcall(v[2])
          if err~=nil then
            print(status,err)
          end
        end
        debounce_fn[k]=nil
      else
        debounce_fn[k]=v
      end
    end
  end
end

function enc(k,d)
  if help_page.on then
    if k==2 then
      help_page:scroll(d)
    end
    return
  end
  if bounce_.menu() then -- the bounce's menu: E2 the row, E3 the choice
    bounce_.enc(k,d)
    return
  end
  autosave_touch()
  screens[screen_ind]:enc(k,d)
end

function key(k,z)
  if bounce_.menu() then -- the bounce's menu: K3 bounces, K2 closes
    bounce_.norns_key(k,z)
    return
  end
  autosave_touch()
  screens[screen_ind]:key(k,z)
end

function redraw()
  if Needs_Restart then
    screen.clear()
    Restart_Message:redraw()
    screen.update()
    return
  end
  screen.clear()
  -- a clip's listen loop stops once its sample screen is off screen (left, another instrument, or
  -- another screen)
  if shown_clip~=nil and shown_clip.auditioning and not (screen_ind==5 and screens[5].mode=="sample" and instrument_.sample(screens[5]:inst())==shown_clip) then
    shown_clip:audition(false)
  end
  shown_sample=nil
  -- the file picker's preview stops once the picker is off screen (left, or another screen)
  if file_picker~=nil and file_picker.is_playing and not (screen_ind==5 and screens[5].mode=="files") then
    file_picker:audition(false)
  end
  if help_page.on then
    help_page:redraw()
  else
    screens[screen_ind]:redraw()
  end
  bounce_.redraw() -- the bounce's menu (CTRL+B on a slot), over the screen
  draw_message()

  if debounce_fn["pitch_in_r"]~=nil then
    local freq=debounce_fn["pitch_in_r"][2]()
    local note_num=musicutil.freq_to_note_num(freq)
    local note_exact=math.log(freq/440)/math.log(2)*12+69
    local note_diff=util.round(100*(note_exact-note_num))
    local note_name=musicutil.note_num_to_name(note_num,true)
    screen.level(debounce_fn["pitch_in_r"][1])
    screen.move(127,62)
    screen.font_size(16)
    screen.text_right(note_name)
    local text_width=screen.text_extents(note_name)
    screen.font_size(8)
    screen.move(127-text_width-3,62)
    screen.text_right((note_diff>0 and "+" or "")..math.floor(note_diff))
  end

  if debounce_fn["pitch_in_l"]~=nil then
    local freq=debounce_fn["pitch_in_l"][2]()
    local note_num=musicutil.freq_to_note_num(freq)
    local note_exact=math.log(freq/440)/math.log(2)*12+69
    local note_diff=util.round(100*(note_exact-note_num))
    local note_name=musicutil.note_num_to_name(note_num,true)
    screen.level(debounce_fn["pitch_in_l"][1])
    screen.move(8,62)
    screen.font_size(16)
    screen.text(note_name)
    local text_width=screen.text_extents(note_name)
    screen.font_size(8)
    screen.move(8+text_width+3,62)
    screen.text((note_diff>0 and "+" or "")..math.floor(note_diff))
  end

  -- screen.level(15)
  -- screen.move(127,62)
  -- screen.font_size(16)
  -- screen.text_right("Fb")
  -- local text_width=screen.text_extents("Fb")
  -- screen.font_size(8)
  -- screen.move(127-text_width-2,62)
  -- screen.text_right("+10")

  -- SuperCollider's CPU use, top-right of the Project screen (the other screens have a header bar there).
  -- Dim while it's low, brightening from 50% to full at 90%.
  -- With the lap timer on (Project settings) the corner is the lap's time, in the small font; the CPU
  -- load takes it back every other beat from 80%.
  local cpu=cpu_usage["scsynth"]
  local show_cpu=cpu~=nil and cpu>0
  if lap_.on() then
    show_cpu=show_cpu and cpu>=80 and clock.get_beats()%2<1
  end
  if screen_ind==2 and show_cpu then
    screen.move(127,6)
    screen.level(math.floor(util.linlin(50,90,4,15,cpu)))
    screen.text_right(string.format("%d%%",cpu))
  elseif screen_ind==2 and lap_.on() then
    screen.font_face(SMALL_FONT[1])
    screen.font_size(SMALL_FONT[2])
    screen.move(128,6)
    screen.level(lap_.lap~=nil and 15 or look.off)
    screen.text_right(lap_.lap~=nil and lap_.text(lap_.lap.time) or "-:--")
    screen.font_face(1)
    screen.font_size(8)
  end
  screen.update()
end

-- PSET save/load (PARAMETERS > PSET), kept so older saves still load. Projects (CTRL+S on the
-- Project screen, lib/projectfile.lua) save the same data. Patterns, slots and instruments ride
-- along in the PSET's .json file.
function params_action()
  params.action_write=function(filename,name)
    print("write",filename,name)
    local file=io.open(filename..".json","w+")
    if file==nil then
      return
    end
    file:write(json.encode(projectfile_.data_dump()))
    file:close()
  end

  params.action_read=function(filename,silent)
    print("read",filename,silent)
    filename=filename..".json"
    if not util.file_exists(filename) then
      do return end
    end
    local f=io.open(filename,"rb")
    local content=f:read("*all")
    f:close()
    if content==nil then
      do return end
    end
    local data=json.decode(content)
    if data==nil then
      do return end
    end
    projectfile_.data_apply(data)
  end
end

-- the one file picker, used by the Instrument screen's CTRL+O
function get_file_picker()
  if file_picker==nil then
    file_picker=viewselect_:new{id=0}
  end
  return file_picker
end

-- the follow summary line at the bottom of the Pattern screen, for all patterns. Saved with the project.
show_follow_summary=true

function params_mixer()
  -- the Mixer screen's page (TAB): volume, knob 1-4
  params:add_option("mixer_param","mixer_param",{"db","knob1","knob2","knob3","knob4"})
  params:hide("mixer_param")
end

-- solo (SHIFT+M on Project and Mixer): mutes every other track.
-- Clearing it restores the mute states from before the solo.
solo_track=nil
local solo_saved=nil
function toggle_solo(i)
  if solo_track==i then
    for j=1,#tracks do
      params:set(j.."mute",solo_saved[j])
    end
    solo_track=nil
    solo_saved=nil
    show_message("solo off")
    return
  end
  if solo_track==nil then
    solo_saved={}
    for j=1,#tracks do
      solo_saved[j]=params:get(j.."mute")
    end
  end
  solo_track=i
  for j=1,#tracks do
    params:set(j.."mute",j==i and 0 or 1)
  end
  show_message("solo track "..i)
end

function params_kick()

  -- kick
  local params_menu={
    {id="db",name="db adj",min=-96,max=16,exp=false,div=1,default=0.0,unit="db"},
    {id="preamp",name="preamp",min=0,max=4,exp=false,div=0.01,default=1,unit="amp"},
    {id="basenote",name="base note",min=10,max=200,exp=false,div=1,default=24,formatter=function(param) return musicutil.note_num_to_name(param:get(),true)end},
    {id="ratio",name="ratio",min=1,max=20,exp=false,div=1,default=6},
    {id="sweeptime",name="sweep time",min=0,max=200,exp=false,div=1,default=50,unit="ms"},
    {id="decay1",name="decay1",min=5,max=2000,exp=false,div=10,default=300,unit="ms"},
    {id="decay1L",name="decay1L",min=5,max=2000,exp=false,div=10,default=800,unit="ms"},
    {id="decay2",name="decay2",min=5,max=2000,exp=false,div=10,default=150,unit="ms"},
    {id="clicky",name="clicky",min=0,max=100,exp=false,div=1,default=0,unit="%"},
    {id="compressing",name="compressing",min=0,max=1,exp=false,div=1,default=1.0,response=1,formatter=function(param) return param:get()==1 and "yes" or "no" end},
    {id="compressible",name="compressible",min=0,max=1,exp=false,div=1,default=0.0,response=1,formatter=function(param) return param:get()==1 and "yes" or "no" end},
  }
  params:add_group("KICK",#params_menu)
  for _,pram in ipairs(params_menu) do
    params:add{
      type="control",
      id="kick_"..pram.id,
      name=pram.name,
      controlspec=controlspec.new(pram.min,pram.max,pram.exp and "exp" or "lin",pram.div,pram.default,pram.unit or "",pram.div/(pram.max-pram.min)),
      formatter=pram.formatter,
    }
  end
end

function params_meta()

  -- this norns' own settings, not a project's (Projectfile.NOT_SAVED): each a file in data/zyxdrasil/meta/.
  -- Also rows of the Project settings (lib/projectmenu.lua).
  local meta=_path.data.."zyxdrasil/meta/"
  params:add_group("META",3) -- must match exactly, or META swallows the MIDI group.
  -- the last project saved or loaded is loaded when the script starts
  params:add_option("load_default","load last project at start",{"no","yes"},util.file_exists(meta.."load_default") and 2 or 1)
  params:set_action("load_default",function(x)
    if x==1 then
      os.remove(meta.."load_default")
    else
      util.make_dir(meta)
      os.execute("touch "..meta.."load_default")
    end
  end)
  -- how a pattern's MIDI program is shown and set: 1-128, or 0-127 as some synths count. What is sent
  -- is the same either way (see program_text)
  params:add_option("midi_program_base","MIDI programs from",{"1","0"},util.file_exists(meta.."programs_from_0") and 2 or 1)
  params:set_action("midi_program_base",function(x)
    if x==2 then
      util.make_dir(meta)
      os.execute("touch "..meta.."programs_from_0")
    else
      os.remove(meta.."programs_from_0")
    end
  end)
  if params.set_save~=nil then -- a PSET doesn't bring another norns' (or an older) answer along
    params:set_save("load_default",false)
    params:set_save("midi_program_base",false)
  end
  -- the script's update, as Maiden's project manager does it (script_update)
  params:add_trigger("update_zyxdrasil","update zyxdrasil")
  params:set_action("update_zyxdrasil",function()
    if zyx_ready then -- (not when the params are banged at the start)
      script_update()
    end
  end)
end

-- update the script: Maiden's own "maiden project update zyxdrasil", the same step as the update
-- button of Maiden's project manager (a git pull of the script's folder from where it was installed).
-- In the background; then one message: up to date, updated (reload the script, or restart when the
-- engine changed), or what Maiden said went wrong. Nothing is reloaded by itself. Not while it plays.
-- The shell line: Maiden's update, and after its words the commit before, the commit after and how
-- many engine files differ between them
function script_update_cmd()
  local dir=_path.code.."zyxdrasil"
  return string.format([[cd '%s' && a=$(git rev-parse HEAD 2>/dev/null); cd ~/maiden && out=$(./maiden project update zyxdrasil 2>&1); ]]
    ..[[cd '%s' && b=$(git rev-parse HEAD 2>/dev/null); echo "$out"; ]]
    ..[[echo "ZYX ${a:-none} ${b:-none} $(git diff --name-only "$a" "$b" 2>/dev/null | grep -c '\.sc$')"]],dir,dir)
end

-- what to say after it: the shell line's output -> the message, and whether anything changed
function script_update_result(out)
  out=tostring(out or "")
  local a,b,sc=out:match("ZYX (%S+) (%S+) (%d+)")
  if a==nil or a=="none" then
    return "update: no answer from maiden",false
  end
  if a~=b then
    return tonumber(sc)>0 and "updated: restart the norns (SYSTEM > RESTART)" or "updated: load the script again",true
  end
  local words=out:gsub("ZYX.*$",""):gsub("%s+"," "):gsub("^ ",""):gsub(" $","")
  local low=words:lower()
  if low:find("error") or low:find("fail") or low:find("cannot") or low:find("unable") or low:find("fatal") then
    return "not updated: "..words:sub(-90),false
  end
  return "zyxdrasil is up to date",false
end

local script_updating=false
function script_update()
  if script_updating then
    return
  end
  if params:get("play")==1 then
    show_message("stop first: then update")
    return
  end
  script_updating=true
  show_message("updating zyxdrasil...",60)
  norns.system_cmd(script_update_cmd(),function(out)
    script_updating=false
    print("zyxdrasil update: "..tostring(out))
    show_message(script_update_result(out),8)
  end)
end

-- a pattern's program (0 off, 1-128 as stored) as the screens show it: counted from 1, or from 0
function program_text(v)
  if v==nil or v<1 then
    return "off"
  end
  return tostring(params.lookup["midi_program_base"]~=nil and params:get("midi_program_base")==2 and v-1 or v)
end

-- the track whose MIDI instrument has its external input on (track:ext_update), or nil. It takes both
-- inputs, so the audio in is off meanwhile: its amp goes to 0 in the engine (the param keeps its
-- value) and the Mixer's in strip can't be changed.
function audioin_external()
  for _,t in ipairs(tracks or {}) do
    if (t.ext_input or 0)>0 then
      return t.id
    end
  end
  return nil
end

local function audioin_send(lr,id,v)
  if id=="amp" and audioin_external()~=nil then
    v=0
  end
  engine.audionin_set(lr,id,v)
end

-- the norns's own monitor (SYSTEM > LEVELS > monitor, 0 dB by default) sends the inputs straight to
-- the output, past the engine. While the script runs it is held silent: the inputs are heard only
-- through the engine, the Mixer's in strip (AUDIO IN) or an external instrument's track, so they are
-- never heard twice and the in strip at -inf is silent. The monitor param keeps its value (moving it
-- does nothing meanwhile) and comes back when the script stops (cleanup).
local monitor_held=false
function monitor_hold(on)
  local p=params.lookup["monitor_level"]~=nil and params:lookup_param("monitor_level") or nil
  if on and p~=nil and not p.zyx_held then
    -- its action (a bang, the LEVELS page) only keeps the value while held; norns makes the param
    -- again at the next script load
    local action=p.action
    p.zyx_held=true
    p.action=function(x)
      if monitor_held then
        norns.state.mix.monitor=x
      else
        action(x)
      end
    end
  end
  monitor_held=on
  if on then
    audio.level_monitor(0)
  elseif p~=nil then
    audio.level_monitor(util.dbamp(params:get("monitor_level")))
  end
end

-- an external input started or stopped: send both amps again
function audioin_refresh()
  for _,lr in ipairs({"L","R"}) do
    if params.lookup["audioinamp"..lr]~=nil then
      audioin_send(lr,"amp",params:get("audioinamp"..lr))
    end
  end
end

function params_audioin()
  local params_menu={
    {id="amp",name="amp",min=0,max=2,exp=false,div=0.01,step=0,default=1.0}, -- step 0: the Mixer sets it in dB
    {id="pan",name="pan",min=-1,max=1,exp=false,div=0.01,default=-1,response=1},
    {id="compressing",name="compressing",min=0,max=1,exp=false,div=1,default=0.0,response=1,formatter=function(param) return param:get()==1 and "yes" or "no" end},
    {id="compressible",name="compressible",min=0,max=1,exp=false,div=1,default=0.0,response=1,formatter=function(param) return param:get()==1 and "yes" or "no" end},
    {id="sendreverb",name="reverb send",min=0,max=1,exp=false,div=0.01,default=0,response=1},
    {id="senddelay",name="delay send",min=0,max=1,exp=false,div=0.01,default=0,response=1},
    {id="sendflanger",name="flanger send",min=0,max=1,exp=false,div=0.01,default=0,response=1},
  }
  -- stereo only: R follows L, its pan mirrored (width); R's params are hidden
  params:add_group("AUDIO IN",#params_menu*2)
  local lrs={"L","R"}
  for _,pram in ipairs(params_menu) do
    for lri,lr in ipairs(lrs) do
      params:add{
        type="control",
        id="audioin"..pram.id..lr,
        name=pram.name.." "..lr,
        controlspec=controlspec.new(pram.min,pram.max,pram.exp and "exp" or "lin",pram.step or pram.div,pram.default,pram.unit or "",pram.div/(pram.max-pram.min)),
        formatter=pram.formatter,
      }
      params:set_action("audioin"..pram.id..lr,function(v)
        audioin_send(lr,pram.id,v)
        local other=pram.id=="pan" and -v or v
        params:set("audioin"..pram.id..lrs[3-lri],other,true)
        audioin_send(lrs[3-lri],pram.id,other)
        if pram.id=="sendreverb" then
          check_reverb() -- the reverb and flanger run while something sends to them
        elseif pram.id=="sendflanger" then
          check_flanger()
        end
      end)
    end
  end
  params:set("audioinpanR",1)
  params:set("audioinpanL",-1)
  for _,pram in ipairs(params_menu) do
    params:hide("audioin"..pram.id.."R")
  end
end

-- the audio in sends to an effect (key: "sendreverb" or "sendflanger"). The input plays whether or
-- not the transport does, so its sends keep the effect running when stopped too.
function audioin_sends(key)
  for _,lr in ipairs({"L","R"}) do
    local id="audioin"..key..lr
    if params.lookup[id]~=nil and params:get(id)>0 then
      return true
    end
  end
  return false
end

function check_reverb()
  if tracks==nil or params.lookup["play"]==nil or params.lookup["reverb_on"]==nil then
    return
  end
  local reverb_should_be_on=audioin_sends("sendreverb")
  for i=1,8 do
    if reverb_should_be_on then
      break
    end
    if params:get("play")==1 and tracks[i]~=nil and ((tracks[i].v.send_reverb or 0)>0 or tracks[i].shortcode_reverb or tracks[i]:throwing("send_reverb")) then
      reverb_should_be_on=true
      break
    end
  end
  dprint("reverb_should_be_on",reverb_should_be_on)
  if params:get("reverb_on")==0 and reverb_should_be_on then
    dprint("check_reverb on")
    params:set("reverb_on",1)
  elseif params:get("reverb_on")==1 and not reverb_should_be_on then
    dprint("check_reverb off")
    params:set("reverb_on",0)
  end
end

-- the flanger runs while the transport plays and a track's instrument sends to it, or while the
-- audio in sends to it
function check_flanger()
  if tracks==nil or params.lookup["play"]==nil or params.lookup["flanger_on"]==nil then
    return
  end
  local on=audioin_sends("sendflanger")
  for i=1,8 do
    if params:get("play")==1 and tracks[i]~=nil and tracks[i].v~=nil and (tracks[i].v.send_flanger or 0)>0 then
      on=true
      break
    end
  end
  if params:get("flanger_on")~=(on and 1 or 0) then
    dprint("check_flanger",on)
    params:set("flanger_on",on and 1 or 0)
  end
end

-- FX throws (K2/K3 on the Project screen, THROW on the grid): how far a held throw opens a track's
-- delay or reverb send. The reverb send is wet/dry, so the reverb throw stays below 100% to keep
-- the dry sound in. Saved with the project; rows on the FX screen.
function params_throws()
  params:add_group("FX THROWS",2)
  for _,p in ipairs({{"delay_throw","delay throw",100},{"reverb_throw","reverb throw",50}}) do
    params:add_control(p[1],p[2],controlspec.new(0,100,"lin",1,p[3],"%",1/100))
    params:set_action(p[1],function()
      for _,t in ipairs(tracks or {}) do -- a throw held now follows the new level
        local field=p[1]=="delay_throw" and "send_delay" or "send_reverb"
        if t:throwing(field) then
          t:push_live(field)
        end
      end
    end)
  end
end

-- the flanger: a send effect (each instrument's "flanger send"). Its rows are on the FX screen.
FLANGER_TYPES={"flanger","chorus","ensemble"}
function params_flanger()
  local function pct(param) return string.format("%d%%",math.floor(param:get()+0.5)) end
  local function div100(v) return v/100 end
  local params_menu={
    {id="flanger_rate",key="rate",name="rate",spec=controlspec.new(0.01,10,"exp",0,0.25,"Hz",0.01),
      formatter=function(param) return string.format("%.2f Hz",param:get()) end},
    {id="flanger_depth",key="depth",name="depth",spec=controlspec.new(0,100,"lin",1,70,"%",0.01),formatter=pct,conv=div100},
    {id="flanger_delay",key="delay",name="delay",spec=controlspec.new(0.1,12,"lin",0.1,3,"ms",0.1/11.9),
      formatter=function(param) return string.format("%.1f ms",param:get()) end},
    {id="flanger_feedback",key="feedback",name="feedback",spec=controlspec.new(-95,95,"lin",1,50,"%",1/190),
      formatter=function(param) return string.format("%+d%%",math.floor(param:get()+0.5)) end,conv=div100},
    {id="flanger_width",key="width",name="stereo width",spec=controlspec.new(0,100,"lin",1,50,"%",0.01),formatter=pct,conv=div100},
    {id="flanger_level",key="level",name="level",spec=controlspec.new(0,200,"lin",1,100,"%",1/200),formatter=pct,conv=div100},
    -- the send's other types (flanger_type): a chorus and an ensemble, each with one depth
    {id="chorus_depth",key="chorus_depth",name="chorus depth",spec=controlspec.new(0,100,"lin",1,50,"%",0.01),formatter=pct,conv=div100},
    {id="ensemble_depth",key="ensemble_depth",name="ensemble depth",spec=controlspec.new(0,100,"lin",1,50,"%",0.01),formatter=pct,conv=div100},
  }
  params:add_group("FLANGER",#params_menu+2)
  params:add_option("flanger_type","type",FLANGER_TYPES,1)
  params:set_action("flanger_type",function(v) engine.flanger_set("type",v) end)
  -- on while a track sends to it (check_flanger); not saved with a project
  params:add{type="control",id="flanger_on",name="flanger",controlspec=controlspec.new(0,1,"lin",1,0,"",1),
    formatter=function(param) return param:get()==1 and "ON" or "OFF" end}
  if params.set_save~=nil then
    params:set_save("flanger_on",false)
  end
  local function send(pram,v)
    engine.flanger_set(pram.key,pram.conv~=nil and pram.conv(v) or v)
  end
  params:set_action("flanger_on",function(v)
    engine.flanger(v)
    if v==1 then
      for _,pram in ipairs(params_menu) do
        send(pram,params:get(pram.id))
      end
      engine.flanger_set("type",params:get("flanger_type"))
    end
  end)
  for _,pram in ipairs(params_menu) do
    params:add{type="control",id=pram.id,name=pram.name,controlspec=pram.spec,formatter=pram.formatter}
    params:set_action(pram.id,function(v) send(pram,v) end)
  end
end

-- more on the delay (FX screen) and on the whole mix (AUDIO OUT): the delay's mode, type, wow and
-- flutter, saturation and repeat tone; an EQ of three bands; a limiter, last of all. The engine's
-- main synth takes each by its id.
function params_mixfx()
  local function pct(param) return string.format("%d%%",math.floor(param:get()+0.5)) end
  local function db1(param) return string.format("%+.1f dB",param:get()) end
  local list={
    {id="delay_mode",name="delay mode",options={"stereo","ping pong"}},
    {id="delay_type",name="delay type",options={"tape","pitch"}},
    {id="delay_pitch",name="delay repeat pitch",spec=controlspec.new(-24,24,"lin",1,12,"st",1/48),
      formatter=function(param) return string.format("%+d st",math.floor(param:get()+0.5)) end},
    {id="delay_wow",name="delay wow and flutter",spec=controlspec.new(0,100,"lin",1,0,"%",0.01),formatter=pct},
    {id="delay_saturation",name="delay saturation",spec=controlspec.new(0,100,"lin",1,0,"%",0.01),formatter=pct},
    {id="delay_tone",name="delay repeat tone",spec=controlspec.new(0,100,"lin",1,100,"%",0.01),formatter=pct},
    {id="eq_low",name="eq low",spec=controlspec.new(-18,18,"lin",0.5,0,"dB",0.5/36),formatter=db1},
    {id="eq_mid",name="eq mid",spec=controlspec.new(-18,18,"lin",0.5,0,"dB",0.5/36),formatter=db1},
    {id="eq_mid_freq",name="eq mid freq",spec=controlspec.new(100,10000,"exp",0,1000,"Hz",0.01),
      formatter=function(param)
        local v=param:get()
        return v>=1000 and string.format("%.1f kHz",v/1000) or string.format("%d Hz",math.floor(v+0.5))
      end},
    {id="eq_high",name="eq high",spec=controlspec.new(-18,18,"lin",0.5,0,"dB",0.5/36),formatter=db1},
    {id="limiter",name="limiter",options={"off","on"}},
    {id="limiter_ceiling",name="limiter ceiling",spec=controlspec.new(-12,0,"lin",0.1,-0.3,"dB",0.1/12),
      formatter=function(param) return string.format("%.1f dB",param:get()) end},
    {id="limiter_release",name="limiter release",spec=controlspec.new(10,500,"lin",10,100,"ms",10/490),
      formatter=function(param) return string.format("%d ms",math.floor(param:get()+0.5)) end,conv=function(v) return v/1000 end},
  }
  params:add_group("DELAY EQ LIMITER",#list)
  for _,p in ipairs(list) do
    if p.options~=nil then
      params:add_option(p.id,p.name,p.options,1)
    else
      params:add{type="control",id=p.id,name=p.name,controlspec=p.spec,formatter=p.formatter}
    end
    params:set_action(p.id,function(v) engine.main_set(p.id,p.conv~=nil and p.conv(v) or v) end)
  end
end

-- the master DJ filter, as on the M8: one knob from low-pass (below 0) through off (0) to high-pass
-- (above 0). Last in the main chain, so the reverb, delay and flanger go through it. On the AUDIO OUT
-- screen (CTRL+L on the Mixer).
DJ_TYPES={"lp/hp","lp/notch","notch/hp"}
function dj_filter_text(v,t)
  v=math.floor(v+0.5)
  if v==0 then
    return "off"
  end
  local names=({{"LP","HP"},{"LP","NOTCH"},{"NOTCH","HP"}})[t or 1]
  return string.format("%s %d",v<0 and names[1] or names[2],math.abs(v))
end
function params_djfilter()
  params:add_group("DJ FILTER",3)
  params:add{type="control",id="djf",name="dj filter",controlspec=controlspec.new(-100,100,"lin",1,0,"",1/200),
    formatter=function(param) return dj_filter_text(param:get(),params:get("djtype")) end}
  params:set_action("djf",function(v) engine.main_set("djf",v/100) end)
  params:add{type="control",id="djres",name="dj resonance",controlspec=controlspec.new(0,100,"lin",1,0,"%",0.01),
    formatter=function(param) return string.format("%d%%",math.floor(param:get()+0.5)) end}
  params:set_action("djres",function(v) engine.main_set("djres",v/100) end)
  params:add_option("djtype","dj filter type",DJ_TYPES,1)
  params:set_action("djtype",function(v) engine.main_set("djtype",v-1) end)
end

function params_reverb()

  -- predelay: 0,
  -- input_amount: 100,
  -- input_lowpass_cutoff: 10000,
  -- input_highpass_cutoff: 100,
  -- input_diffusion_1: 75,
  -- input_diffusion_2: 62.5,
  -- tail_density: 70,
  -- decay: 50,
  -- damping: 5500,
  -- modulator_frequency: 1,
  -- modulator_depth: 0.1,
  local params_menu={
    {id="reverb_on",name="reverb",min=0,max=1,exp=false,div=1,default=0,formatter=function(param) return param:get()==1 and "ON" or "OFF" end},
    {id="decay",name="decay time",min=0.4,max=100,exp=false,div=0.1,default=4,unit="s"},
    {id="shimmer",name="shimmer",min=0,max=2,exp=false,div=0.01,default=0.15,formatter=function(param) return string.format("%2.0f%%",param:get()*100) end},
    {id="predelay",name="predelay",min=0,max=1000,exp=false,div=1,default=0,unit="ms"},
    {id="input_amount",name="input amount",min=0,max=100,exp=false,div=1,default=100.0,unit="%"},
    {id="input_lowpass_cutoff",name="lpf",min=10,max=18000,exp=true,div=10,default=10000,unit="Hz"},
    {id="input_highpass_cutoff",name="hpf",min=10,max=5000,exp=true,div=5,default=100,unit="Hz"},
    {id="input_diffusion_1",name="diffuser 1",min=0,max=100,exp=false,div=0.5,default=75,unit="%"},
    {id="input_diffusion_2",name="diffuser 2",min=0,max=100,exp=false,div=0.5,default=62.5,unit="%"},
    {id="tail_density",name="tail density",min=0,max=100,exp=false,div=0.5,default=70,unit="%"},
    {id="damping",name="damping",min=10,max=15000,exp=true,div=100,default=5500,unit="Hz"},
    {id="modulator_frequency",name="mod freq",min=0.01,max=4.0,exp=false,div=0.01,default=1.0,unit="Hz"},
    {id="modulator_depth",name="mod depth",min=0.0,max=10.0,exp=false,div=0.01,default=1.2,unit="ms"},
    {id="compressible",name="compressible",min=0,max=1,exp=false,div=1,default=0.0,response=1,formatter=function(param) return param:get()==1 and "yes" or "no" end},
  }
  params:add_group("ZYXVERB",#params_menu)
  for _,pram in ipairs(params_menu) do
    params:add{
      type="control",
      id=pram.id,
      name=pram.name,
      controlspec=controlspec.new(pram.min,pram.max,pram.exp and "exp" or "lin",pram.div,pram.default,pram.unit or "",pram.div/(pram.max-pram.min)),
      formatter=pram.formatter,
    }
    params:set_action(pram.id,function(v)
      if pram.id=="reverb_on" then
        engine.reverb(v)
        if v==1 then
          for _,ppram in ipairs(params_menu) do
            engine.reverb_set(ppram.id,params:get(ppram.id)) -- decay in seconds: the engine makes it FVerb's percent
          end
        end
        do return end
      elseif params:get("reverb_on")==1 then
        engine.reverb_set(pram.id,v)
      end
    end)
  end
  -- on while something sends to it (check_reverb), like the flanger: not saved with a project, or a
  -- project saved while stopped would load with the reverb off under the audio in's send
  if params.set_save~=nil then
    params:set_save("reverb_on",false)
  end
end

function params_sidechain()
  local params_menu={
    {id="sidechain_mult",name="amount",min=0,max=8,exp=false,div=0.1,default=2.0},
    {id="compress_thresh",name="threshold",min=0,max=1,exp=false,div=0.01,default=0.1},
    {id="compress_level",name="level",min=0,max=1,exp=false,div=0.01,default=0.1},
    {id="compress_attack",name="attack",min=0,max=1,exp=false,div=0.001,default=0.01,formatter=function(param) return (param:get()*1000).." ms" end},
    {id="compress_release",name="release",min=0,max=2,exp=false,div=0.01,default=0.2,formatter=function(param) return (param:get()*1000).." ms" end},
    {id="lpshelf",name="lp boost freq",min=12,max=127,exp=false,div=1,default=23,formatter=function(param) return musicutil.note_num_to_name(math.floor(param:get()),true)end,fn=function(x) return musicutil.note_num_to_freq(x) end},
    {id="lpgain",name="lp boost db",min=-48,max=36,exp=false,div=1,default=0,unit="dB"},
    {id="delay_feedback",name="tape feedback time",min=0.001,max=12,exp=false,div=0.1,default=1,unit="s"},
    {id="delay_time",name="tape delay time",min=0.01,max=4,exp=false,div=clock.get_beat_sec()/16,default=clock.get_beat_sec(),unit="s"},
    {id="tape_slow",name="tape slow",min=0,max=2,exp=false,div=0.01,default=0.0,formatter=function(param) return string.format("%2.0f%%",param:get()*100) end},
  }
  params:add_group("AUDIO OUT",#params_menu)
  for _,pram in ipairs(params_menu) do
    params:add{
      type="control",
      id=pram.id,
      name=pram.name,
      controlspec=controlspec.new(pram.min,pram.max,pram.exp and "exp" or "lin",pram.div,pram.default,pram.unit or "",pram.div/(pram.max-pram.min)),
      formatter=pram.formatter,
    }
    params:set_action(pram.id,function(v)
      engine.main_set(pram.id,pram.fn~=nil and pram.fn(v) or v)
    end)
  end
end


function params_midi()
  params:add_group("MIDI",4)
  params:add_separator("midi_sync_sep","midi start stop receive")
  params:add_option("midi_dev_sync","",midi_device_list,1)
  params:add_separator("midi_sync_sep2","midi note receive")
  params:add_option("midi_dev_note","",midi_device_list,1)
end

-- midi devices are the 16 norns port slots (SYSTEM > DEVICES > MIDI).
-- list entry 1 is "none", entry k+1 is slot k. a slot follows whatever
-- device is assigned to it, so devices plugged in later just work.
MIDI_SLOTS=16

function midi_slot_name(k)
  local name=midi.vports[k] and midi.vports[k].name or "none"
  if name=="none" then return tostring(k) end
  return k.." "..string.lower(name)
end

-- rename list entries after a device is plugged, unplugged or reassigned.
-- runs on the redraw clock, so it also catches changes made in the menu.
function refresh_midi_names()
  if midi_device_list==nil then return end
  for k=1,MIDI_SLOTS do
    local name=midi_slot_name(k)
    if midi_device_list[k+1]~=name then
      midi_device_list[k+1]=name
      midi_device[k+1].name=name
      for _,id in ipairs({"midi_dev_sync","midi_dev_note"}) do
        local p=params.lookup[id] and params:lookup_param(id)
        if p~=nil and p.options~=nil then p.options[k+1]=name end
      end
    end
  end
end

function midi_receive(k,data)
  autosave_busy()
  if launchpad_.slot==k then
    return -- the Launchpad's pads and buttons (lib/launchpad.lua hears them): not notes
  end
  local msg=midi.to_msg(data)
  if msg.type=="cc" then
    midilearn_.heard(k,msg.ch or 1,msg.cc) -- CTRL+SHIFT+M waits for one: mapped, and norns then sets the value
    midifb_.heard(k,msg.ch or 1,msg.cc,msg.val) -- the controller shows it already
  end
  local msg_ch=msg.ch or 1
  local note=msg.note
  local d={["duration"]=96,["duration_scaled"]=1.6,["start"]=193,["mods"]={},["note_to_emit"]=note,["m"]=note,}
  local mods={}
  d.duration_scaled=d.duration*(clock.get_beat_sec()/24)
  if msg.type=="clock" then
    return
  end
  if msg.type=='start' or msg.type=='continue' then
    if params:get("midi_dev_sync")==k+1 then
      play(1)
    end
    -- OP-1 fix for transport
    --why reset()? produces error
    --reset()
  elseif msg.type=="stop" then
    if params:get("midi_dev_sync")==k+1 then
      stop(1)
    end
  elseif msg.type=="note_on" then
    if params:get("midi_dev_note")==k+1 then
      local i=util.clamp(msg_ch,1,8)
      tracks[i]:live_prepare() -- stopped: the highlighted slot's instrument, as on the grid
      local fn=tracks[i].play_fn[tracks[i]:type()]
      if fn~=nil then
        fn.note_on(d,mods)
      end
    end
  elseif msg.type=="note_off" then
    if params:get("midi_dev_note")==k+1 then
      local i=util.clamp(msg_ch,1,8)
      note=note+params:get(i.."pitch")
      engine.note_off(i,note)
    end
  end
end

function add_midi_devs()
  midi_device={{name="none",note_on=function()end,note_off=function()end,start=function()end,stop=function()end,cc=function()end,program_change=function()end,pitchbend=function()end,channel_pressure=function()end,}}
  midi_device_list={"none"}
  for k=1,MIDI_SLOTS do
    local connection=midi.connect(k)
    local name=midi_slot_name(k)
    table.insert(midi_device_list,name)
    table.insert(midi_device,{
      name=name,
      note_on=function(note,vel,ch) connection:note_on(math.floor(note),math.floor(vel),ch) end,
      note_off=function(note,vel,ch) connection:note_off(math.floor(note),math.floor(vel),ch) end,
      start=function() connection:start() end,
      stop=function() connection:stop() end,
      cc=function(cc,val,ch) connection:cc(math.floor(cc),math.floor(val),ch) end,
      pitchbend=function(val,ch) connection:pitchbend(math.floor(val),ch) end,
      channel_pressure=function(val,ch) connection:channel_pressure(math.floor(val),ch) end,
      program_change=function(val,ch) connection:program_change(math.floor(val),ch) end,
    })
    connection.event=function(data) midi_receive(k,data) end
  end
end


