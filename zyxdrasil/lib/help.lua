-- the help page: shown only while CTRL+H is held, on the screens that have one (help_rows).
-- Pattern screen: the shortcodes for the pattern's instrument (from schema.shortcodes, so it follows
-- the code) and a short summary of the pattern syntax. Project and Mixer: their key combinations.
-- Keep the key lists in step with the keyboard code of those screens and of zyxdrasil.lua.
local Help={}

local VISIBLE_ROWS=7

function Help:new(o)
  o=o or {}
  setmetatable(o,self)
  self.__index=self
  o.on=false
  o.h_down=false -- H is still down after opening: its repeats and release must not reach the editor
  o.top=1
  o.rows={}
  return o
end

local function heading(t,text)
  table.insert(t,{heading=text})
end

local function item(t,key,label,range)
  table.insert(t,{key=key,label=label,range=range or ""})
end

local function note(t,text)
  table.insert(t,{note=text})
end

-- the keys that work on every screen (zyxdrasil.lua keyboard.code): the pages, then the rest
local function screen_keys(rows)
  heading(rows,"screens")
  item(rows,"CTRL+K","project")
  note(rows,"again: fx (reverb, delay)")
  item(rows,"CTRL+P","pattern")
  item(rows,"CTRL+I","instrument")
  item(rows,"CTRL+J","track")
  item(rows,"CTRL+U","project settings")
  item(rows,"CTRL+L","mixer")
  note(rows,"again: master fx, mixer")
end

local function everywhere_keys(rows)
  heading(rows,"everywhere")
  item(rows,"CTRL+ENTER","play / stop")
  item(rows,"CTRL+SHIFT+ENTER","silence")
  item(rows,"CTRL+1-8","select track")
  item(rows,"ALT+1-9,0","mute group 1-10")
  item(rows,"CTRL+H","this help (hold)")
end

local function global_keys(rows)
  screen_keys(rows)
  everywhere_keys(rows)
end

-- the rows for an instrument (nil: none assigned)
function Help.pattern_rows(inst)
  local rows={}
  local ty=inst~=nil and schema.types[inst.type] or nil
  local hex=inst~=nil and (inst.type==TYPE_DRUM or inst.type==TYPE_OILCAN or inst.type==TYPE_CLIP)

  heading(rows,ty~=nil and ty.name or "no instrument")
  local has={}
  for _,f in ipairs(ty~=nil and ty.fields or {}) do
    has[f]=true
  end
  local any=false
  for _,letter in ipairs(schema.shortcode_order) do
    -- mx.synths: j picks mod 1-4 by range, named for the chosen synth
    local mx_j=letter=="j" and inst~=nil and inst.type==TYPE_MXSYNTHS
    if mx_j then
      local get=function(field) return inst.values~=nil and instrument_.value(inst,field) or nil end
      for m=1,4 do
        if not schema.unused(inst.type,get,"mod"..m) then
          item(rows,"j",schema.label_for(inst.type,get,"mod"..m),string.format("%d-%d",(m-1)*100+1,m*100))
          any=true
        end
      end
    end
    for _,target in ipairs(mx_j and {} or schema.shortcode(inst~=nil and inst.type or -1,letter,0) or {}) do
      local field=target[1]
      -- midi: the external input's fields are the instrument's, no note changes them
      if has[field] and not (inst.type==TYPE_MIDI and MIDI_AUDIO_FIELDS[field]) then
        local hint=schema.shortcode_hints[letter.."."..field] or {}
        local f=schema.field(field)
        item(rows,letter,hint.label or (f~=nil and f.label or field),hint.range)
        if hint.note~=nil then
          note(rows,hint.note)
        end
        any=true
      end
    end
  end
  if inst~=nil and inst.type==TYPE_MIDI then
    item(rows,"j74!40","cc 74, value 40")
    note(rows,"any cc, several per note")
    note(rows,"j74!20:80 random value")
    note(rows,"sent when send cc is on")
  end
  if not any then
    note(rows,"no instrument codes")
  end

  if lfo_.has_lfos(inst~=nil and inst.type or -1) then
    heading(rows,"lfo")
    item(rows,"m","LFO n:rate:shape:amt")
    note(rows,"m1:48:sin:50  m2::sqr")
    note(rows,"empty: the instrument's")
    note(rows,"rate pls, amount 0-100 %")
    note(rows,"sin tri up dn sqr rnd")
    note(rows,"smt eup edn: smooth, exp")
    note(rows,"until the next note")
  end

  heading(rows,"track")
  note(rows,"each sets its note only")
  item(rows,"v","volume +/-","dB")
  item(rows,"q","probability","0-100 %")
  item(rows,"n","note","-24..24")
  item(rows,"y","transpose","-127..127")

  heading(rows,"note")
  item(rows,"x","retrig","x3 = 3 hits")
  item(rows,"o","shift line","pls")
  if not hex then
    item(rows,"r","arp shape","u d ud du")
    note(rows,"also co di codi")
    item(rows,"s","arp length","notes")
    item(rows,"t","arp step","pls")
  end

  heading(rows,"syntax")
  item(rows,"c e g","split the line evenly")
  item(rows,"( )","group into one step")
  item(rows,".","rest")
  item(rows,"-","hold the previous")
  if inst~=nil and inst.type==TYPE_DRUM then
    item(rows,"0-F","slice 1-16")
    item(rows,"03","slices together")
  elseif inst~=nil and inst.type==TYPE_OILCAN then
    item(rows,"0-6","timbre 1-7")
    item(rows,"03","timbres together")
  elseif inst~=nil and inst.type==TYPE_CLIP then
    note(rows,"plays from the slot launch,")
    note(rows,"looping by itself")
    item(rows,"0","restart the loop")
    note(rows,"any note restarts it")
    note(rows,"empty pattern: the loop's")
    note(rows,"length (no clip: one bar)")
  else
    item(rows,"c4 f#","note, octave")
    item(rows,"ceg","notes together")
    item(rows,"Cmaj7","chord")
    note(rows,"Am/e;5: over e, octave 5")
  end
  item(rows,"c x3 v-6","codes after a note")
  item(rows,"p48","pulses per line")
  note(rows,"m96 h48 q24 s12 e6, p2*q")
  item(rows,"#","comment")
  item(rows,"phrase a","start phrase a")
  item(rows,"chain a b","phrase order")

  heading(rows,"editor")
  item(rows,"CTRL+S","apply the text")
  note(rows,"before: the old text plays")
  item(rows,"CTRL+Z","undo")
  item(rows,"CTRL+Y","redo")
  note(rows,"replaces the text: CTRL+Z")
  item(rows,"CTRL+C","copy the line")
  item(rows,"CTRL+V","paste above")
  item(rows,"CTRL+X","delete the line")
  item(rows,"CTRL+SHIFT+C","copy all")
  item(rows,"CTRL+SHIFT+V","paste all")
  note(rows,"replaces the whole text")
  item(rows,"CTRL+Q","clear the text")
  item(rows,"CTRL+UP DOWN","line octave")
  item(rows,"CTRL+SHIFT+UP","line semitone up")
  item(rows,"CTRL+SHIFT+DOWN","semitone down")
  note(rows,"drum, oilcan: digit +-1")
  item(rows,"HOME END","line start, end")
  item(rows,"PAGE UP DOWN","4 rows")
  item(rows,"TAB","sample view")
  item(rows,"CTRL+O","import a MIDI file")
  note(rows,"replaces the text: CTRL+Z")
  item(rows,"CTRL+M","mute track")
  heading(rows,"norns keys")
  item(rows,"E1","track volume")
  item(rows,"E2 E3","knob 1, 2")
  item(rows,"K2 K3","previous, next track")
  item(rows,"K1+K2","mute track")
  item(rows,"K1+K3","play/stop")
  global_keys(rows)
  return rows
end

function Help.project_rows()
  local rows={}
  screen_keys(rows) -- the main help page: the pages first
  heading(rows,"project")
  item(rows,"arrows","move")
  note(rows,"hold UP, DOWN: keeps going")
  item(rows,"SHIFT+arrows","select slots")
  note(rows,"arrows, ESC: drop it")
  item(rows,"CTRL+C","copy")
  item(rows,"CTRL+X","cut")
  item(rows,"CTRL+V","paste at the cursor")
  note(rows,"over what's there")
  item(rows,"CTRL+SHIFT+V","paste copies")
  note(rows,"new pattern numbers")
  note(rows,"all 8 tracks: names too")
  item(rows,"BACKSPACE","clear slots")
  item(rows,"CTRL+Z","undo")
  note(rows,"cut, paste, BACKSPACE")
  item(rows,"CTRL+LEFT","previous pattern")
  item(rows,"CTRL+RIGHT","next pattern")
  note(rows,"existing ones only")
  note(rows,"empty slot: last used")
  item(rows,"CTRL+SHIFT+RIGHT","")
  note(rows,"new empty pattern")
  note(rows,"again: next free number")
  item(rows,"CTRL+SHIFT+LEFT","")
  note(rows,"on an empty one: the")
  note(rows,"free number below")
  item(rows,"CTRL+SHIFT+BKSP","")
  note(rows,"delete pattern: press twice")
  note(rows,"leaves every slot")
  item(rows,"CTRL+SHIFT+C","clone pattern")
  item(rows,"CTRL+N","name the row")
  note(rows,"4 characters, shown right")
  note(rows,"ENTER or ESC: done")
  item(rows,"SPACE","mark slot")
  note(rows,"empty slot: mark a stop")
  item(rows,"CTRL+SPACE","queue marked")
  note(rows,"no marks: this slot")
  item(rows,"CTRL+SHIFT+SPACE","")
  note(rows,"queue the whole row")
  item(rows,"CTRL+M","mute track")
  item(rows,"SHIFT+M","solo track")
  item(rows,"CTRL+S","quick save")
  note(rows,"first time: asks a name")
  item(rows,"CTRL+U","project settings")
  note(rows,"save as, load, bundles,")
  note(rows,"merge, quantize, swing")
  heading(rows,"placing a merge")
  note(rows,"CTRL+U > merge: the song")
  note(rows,"is a box over the slots")
  item(rows,"UP DOWN","move it")
  item(rows,"SHIFT+UP DOWN","next fit")
  item(rows,"PAGE UP DOWN","6 rows")
  item(rows,"ENTER","put it in")
  item(rows,"ESC","cancel")
  note(rows,"fits: its rows empty, and")
  note(rows,"a free row above, below")
  note(rows,"elsewhere the box blinks")
  item(rows,"E2 E3","move it")
  item(rows,"K3","put it in")
  item(rows,"K2","cancel")
  heading(rows,"norns keys")
  item(rows,"hold K2","delay throw")
  item(rows,"hold K3","reverb throw")
  note(rows,"selected track; levels on")
  note(rows,"the FX screen (CTRL+K x2)")
  item(rows,"K1+K2","mute track")
  item(rows,"K1+K3","play/stop")
  heading(rows,"arc")
  note(rows,"rings 1-4 = knobs 1-4 of")
  note(rows,"the selected track")
  item(rows,"turn","move the knob")
  note(rows,"one turn: the whole range")
  item(rows,"press","what it controls")
  note(rows,"T3 K2 cutoff: 1.2 kHz")
  note(rows,"dotted ring: does nothing")
  everywhere_keys(rows)
  return rows
end

-- the Project settings page (CTRL+U; lib/projectmenu.lua)
function Help.project_menu_rows()
  local rows={}
  heading(rows,"project settings")
  item(rows,"UP DOWN","pick")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"ENTER","do it")
  item(rows,"RIGHT","same as ENTER")
  note(rows,"not while typing a name")
  item(rows,"LEFT RIGHT","change a setting")
  item(rows,"SHIFT+L/R","tempo: 10 BPM")
  item(rows,"ESC","back from a name, a list")
  item(rows,"CTRL+K","back to project")
  heading(rows,"rows")
  item(rows,"quick save","same name")
  note(rows,"first time: asks a name")
  item(rows,"save as","type a name")
  note(rows,"letters, 0-9, - and _")
  note(rows,"SPACE types _")
  note(rows,"a taken name: ENTER twice")
  item(rows,"load","pick, ENTER twice")
  note(rows,"what isn't saved is lost")
  heading(rows,"bundles")
  item(rows,"make bundle","saves, zips")
  note(rows,"project, samples and")
  note(rows,".cursors files, in the")
  note(rows,"background")
  item(rows,"load bundle","pick, ENTER twice")
  note(rows,"unzips into the project's")
  note(rows,"folder, samples included")
  note(rows,"same name, other project:")
  note(rows,"loads as name-2")
  note(rows,"data/zyxdrasil/bundles")
  note(rows,"copy zips there by hand")
  heading(rows,"live sets")
  item(rows,"merge","pick, ENTER")
  note(rows,"a project or a zxcvbn PSET")
  note(rows,"into this one: its patterns,")
  note(rows,"instruments, row names,")
  note(rows,"new numbers. Not settings:")
  note(rows,"tempo, mixer, fx, tracks")
  note(rows,"then place it on the")
  note(rows,"project screen")
  note(rows,"zxcvbn: data/zxcvbn, its")
  note(rows,"tracks 1-8 in one row")
  item(rows,"new project","ENTER twice")
  note(rows,"empty, settings kept")
  heading(rows,"tidy")
  item(rows,"save all inst.","ENTER twice")
  note(rows,"every instrument to the")
  note(rows,"library; no name: named")
  note(rows,"<project>-NN")
  item(rows,"clean up","ENTER twice")
  note(rows,"deletes patterns in no")
  note(rows,"slot, then instruments no")
  note(rows,"pattern or track uses")
  note(rows,"no undo; CTRL+S makes it")
  note(rows,"stick (load brings back)")
  heading(rows,"playback")
  item(rows,"tempo","norns BPM, 1-300")
  note(rows,"same as PARAMS > CLOCK")
  note(rows,"a pattern's tempo at start")
  note(rows,"changes it when it plays")
  item(rows,"launch quantize","")
  note(rows,"when queued ones start")
  item(rows,"swing","off, 16th or 8th")
  note(rows,"the 2nd of each pair late")
  note(rows,"all saved with the project")
  heading(rows,"recording")
  item(rows,"metronome","off, on, count-in")
  note(rows,"record page (CTRL+R): a")
  note(rows,"click each beat, armed")
  note(rows,"and recording; count-in:")
  note(rows,"4 clicks, then it records")
  note(rows,"(start now). Not resample")
  item(rows,"metronome level","-40..+6 dB")
  heading(rows,"controllers")
  item(rows,"MIDI feedback","off, on")
  note(rows,"knobs 1-4 mapped in")
  note(rows,"PARAMS > MAP: the knob's")
  note(rows,"live value goes back")
  note(rows,"(motor faders, LED rings)")
  note(rows,"saved with the project")
  heading(rows,"files")
  note(rows,"data/zyxdrasil/projects/")
  note(rows,"NAME/: project.json,")
  note(rows,"patterns/, instruments/")
  note(rows,"samples aren't copied:")
  note(rows,"it keeps their paths")
  note(rows,"missing ones are looked")
  note(rows,"for by name in audio/,")
  note(rows,"data/zxcvbn/ and the")
  note(rows,"projects (load, merge)")
  note(rows,"found: save to keep them")
  item(rows,"E2","pick")
  item(rows,"E3","change a setting")
  item(rows,"K3","do it")
  item(rows,"K2","back from a name, a list")
  global_keys(rows)
  return rows
end

function Help.mixer_rows()
  local rows={}
  heading(rows,"mixer")
  item(rows,"LEFT RIGHT","select strip")
  note(rows,"tracks 1-8, in, out")
  item(rows,"UP DOWN","change value")
  item(rows,"1-8","raise track 1-8")
  item(rows,"Q-I","lower track 1-8")
  item(rows,"9 O","raise / lower in")
  item(rows,"0 P","raise / lower out")
  item(rows,"SHIFT+","big steps")
  note(rows,"UP DOWN and quick keys")
  item(rows,"TAB","page: VOL K1-K4")
  item(rows,"M CTRL+M","mute track")
  item(rows,"SHIFT+M","solo track")
  item(rows,"E2","select strip")
  item(rows,"E3","change value")
  note(rows,"in, out: -60..+6 dB")
  item(rows,"ENTER","on in / out:")
  note(rows,"audio in / out settings")
  item(rows,"CTRL+L","master fx")
  item(rows,"ESC","back")
  global_keys(rows)
  return rows
end

-- the keys of the screens made from the FX screen's code (AUDIO IN, AUDIO OUT)
local function setting_keys(rows)
  item(rows,"UP DOWN","select setting")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"LEFT RIGHT","change it")
  item(rows,"SHIFT+L/R","ten steps")
  note(rows,"levels: 3 dB")
  item(rows,"+ _","one step")
  item(rows,"BACKSPACE","back to default")
  item(rows,"ENTER ESC","back to mixer")
  item(rows,"CTRL+L","back to mixer")
  item(rows,"E2","select setting")
  item(rows,"E3","change it")
end

-- the AUDIO IN screen (ENTER on the Mixer's in strip; lib/audiopages.lua)
function Help.audio_in_rows()
  local rows={}
  heading(rows,"audio in")
  setting_keys(rows)
  heading(rows,"settings")
  item(rows,"level","-60..+6 dB, then off")
  item(rows,"width","stereo: 100% L/R,")
  note(rows,"0% both center")
  item(rows,"ducks the mix","as sidechain")
  item(rows,"ducked by","the sidechain")
  note(rows,"turns it down")
  item(rows,"sends","reverb, delay, flanger")
  note(rows,"run while stopped too")
  global_keys(rows)
  return rows
end

-- the AUDIO OUT screen (ENTER on the Mixer's out strip; lib/audiopages.lua)
function Help.audio_out_rows()
  local rows={}
  heading(rows,"audio out")
  setting_keys(rows)
  heading(rows,"settings")
  item(rows,"level","norns output")
  note(rows,"system level, not saved")
  item(rows,"sidechain","ducks what's")
  note(rows,"ducked by the sidechain")
  item(rows,"amount","sidechain input gain")
  item(rows,"threshold","ducking starts")
  item(rows,"level","gain above threshold")
  item(rows,"attack release","how fast")
  item(rows,"low boost","low shelf")
  item(rows,"tape slow","slows the tape")
  note(rows,"delay: fx (CTRL+K)")
  global_keys(rows)
  return rows
end

-- the FX screen (CTRL+K on the Project screen; lib/fxview.lua)
function Help.fx_rows()
  local rows={}
  heading(rows,"fx")
  item(rows,"UP DOWN","select setting")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"LEFT RIGHT","change it")
  item(rows,"SHIFT+L/R","ten steps")
  item(rows,"+ _","one step")
  item(rows,"BACKSPACE","back to default")
  item(rows,"CTRL+K","back to project")
  item(rows,"E2","select setting")
  item(rows,"E3","change it")
  heading(rows,"reverb")
  item(rows,"decay","time to fade out")
  item(rows,"predelay","gap before the tail")
  item(rows,"shimmer","octaves up in it")
  item(rows,"damping","tail darkens above")
  item(rows,"input lowpass","cuts highs")
  item(rows,"input highpass","cuts lows")
  item(rows,"diffusion","smears the attack")
  item(rows,"tail density","thicker tail")
  item(rows,"mod","chorus in the tail")
  item(rows,"throw","send while K3 held")
  note(rows,"runs while a track sends:")
  note(rows,"its instrument's reverb")
  note(rows,"send, or z on a note")
  heading(rows,"delay")
  item(rows,"time","delay time")
  note(rows,"steps of 1/16 beat")
  item(rows,"feedback time","fade-out")
  item(rows,"throw","send while K2 held")
  note(rows,"its instrument's delay")
  note(rows,"send, or Z on a note")
  heading(rows,"flanger")
  item(rows,"rate","sweep speed")
  item(rows,"depth","how far it sweeps")
  item(rows,"delay","centre of the sweep")
  item(rows,"feedback","ring; <0 hollow")
  item(rows,"stereo width","L/R apart")
  item(rows,"level","flanger return")
  note(rows,"runs while a track sends:")
  note(rows,"its instrument's flanger")
  note(rows,"send")
  global_keys(rows)
  return rows
end

-- the MASTER FX screen (CTRL+L on the Mixer; lib/masterfx.lua)
function Help.master_fx_rows()
  local rows={}
  heading(rows,"master fx")
  item(rows,"UP DOWN","select setting")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"LEFT RIGHT","change it")
  item(rows,"SHIFT+L/R","ten steps")
  item(rows,"+ _","one step")
  item(rows,"BACKSPACE","back to default")
  item(rows,"CTRL+SHIFT+L/R","jump cutoff")
  note(rows,"full LP, off, full HP")
  item(rows,"CTRL+L","back to mixer")
  item(rows,"ESC","back")
  item(rows,"E2","select setting")
  item(rows,"E3","change it")
  heading(rows,"dj filter")
  note(rows,"the whole mix, after all fx")
  item(rows,"cutoff","below 0 low-pass")
  note(rows,"above 0 high-pass, 0 off")
  item(rows,"resonance","peak at cutoff")
  note(rows,"notch: narrower")
  item(rows,"type","lp/hp, lp/notch,")
  note(rows,"notch/hp")
  global_keys(rows)
  return rows
end

-- the Instrument screen (lib/clade.lua), editing fields
function Help.instrument_rows(inst)
  local rows={}
  local ty=inst~=nil and schema.types[inst.type] or {}
  heading(rows,"instrument")
  item(rows,"UP DOWN","select row")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"LEFT RIGHT","change value")
  item(rows,"SHIFT+LEFT","big step down")
  item(rows,"SHIFT+RIGHT","big step up")
  item(rows,"+ _","one step")
  note(rows,"or keypad + -")
  item(rows,"CTRL+LEFT","prev instrument")
  item(rows,"CTRL+RIGHT","next instrument")
  item(rows,"CTRL+SHIFT+L/R","new instrument")
  note(rows,"RIGHT: lowest free, then the")
  note(rows,"next free up; LEFT: next down")
  item(rows,"ENTER","assign to pattern")
  item(rows,"library","top row: save, load")
  note(rows,"LEFT RIGHT pick, ENTER")
  note(rows,"save: under its name")
  note(rows,"load: into this number")
  item(rows,"CTRL+SHIFT+C","clone")
  note(rows,"to the next free number")
  item(rows,"letters","type the name")
  note(rows,"name row: BACKSPACE")
  note(rows,"deletes a letter")
  item(rows,"type","")
  note(rows,"back to an earlier type:")
  note(rows,"its settings come back")
  note(rows,"(until restart, not saved)")
  if ty.sample then
    item(rows,"TAB","sample view")
    item(rows,"CTRL+O","load a sample")
    item(rows,"CTRL+R","record a sample")
  elseif inst~=nil and inst.type==TYPE_OILCAN then
    item(rows,"CTRL+O","kits: load, save")
    item(rows,"CTRL+C","copy timbre")
    item(rows,"CTRL+V","paste timbre")
    note(rows,"into the shown timbre,")
    note(rows,"any oilcan instrument")
  end
  if lfo_.has_lfos(inst~=nil and inst.type or -1) then
    item(rows,"CTRL+I","LFO page")
    note(rows,"~ after a label: an LFO")
    note(rows,"moves that field")
  end
  item(rows,"CTRL+M","mute track")
  item(rows,"E2","select row")
  item(rows,"E3","change value")
  global_keys(rows)
  return rows
end

-- the LFO page (CTRL+I on the Instrument screen; lib/lfopage.lua)
function Help.lfo_rows()
  local rows={}
  heading(rows,"lfo")
  item(rows,"UP DOWN","select setting")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"LEFT RIGHT","change it")
  item(rows,"SHIFT+L/R","big step")
  note(rows,"rate: 1 2 3 4 6 8 12 16 24..")
  item(rows,"CTRL+L/R","prev / next LFO")
  item(rows,"1-4","LFO 1-4")
  item(rows,"CTRL+SHIFT+C","clone")
  item(rows,"CTRL+I","back to fields")
  item(rows,"CTRL+M","mute track")
  item(rows,"E2","select setting")
  item(rows,"E3","change it")
  heading(rows,"settings")
  item(rows,"target","what it moves")
  note(rows,"one LFO per field")
  item(rows,"rate","pulses per cycle")
  note(rows,"24 pulses = 1 beat")
  item(rows,"amount","% of the range")
  note(rows,"below 0: turned over")
  item(rows,"dir","both ways or up")
  item(rows,"free","keeps running")
  item(rows,"retrig","restarts each note")
  item(rows,"hold","once, keeps the end")
  item(rows,"once","once, then rests")
  note(rows,"restarts: transport start")
  heading(rows,"envelopes")
  note(rows,"shape, past the LFO shapes:")
  item(rows,"AD AHD ADSR","restart each note")
  note(rows,"times in ms, sustain in %")
  note(rows,"ADSR lets go at note end")
  note(rows,"amount below 0: down")
  note(rows,"m2:120: decay 120 ms")
  note(rows,"a note's shortcode keeps")
  note(rows,"its own value: no LFO")
  note(rows,"m1:48:sin:50 on a note")
  note(rows,"sets LFO 1 till next note")
  global_keys(rows)
  return rows
end

-- the sample view (TAB on the Instrument screen; lib/sample.lua). kind: "drum", "melodic" or
-- "clip" (true and false: melodic and drum)
function Help.sample_rows(kind)
  if kind==true then
    kind="melodic"
  elseif kind==false or kind==nil then
    kind="drum"
  end
  local melodic=kind~="drum" -- markers, not slices
  local rows={}
  heading(rows,kind.." sample")
  item(rows,"CTRL+L/R","which cursor")
  item(rows,"LEFT RIGHT","move it")
  if kind=="clip" then
    note(rows,"on a 1/16 grid at its bpm")
    item(rows,"SHIFT+L/R","a beat")
  else
    item(rows,"SHIFT+L/R","big steps")
  end
  item(rows,"UP DOWN","zoom")
  note(rows,"or = and -")
  if kind=="clip" then
    item(rows,"SPACE","loop on/off")
    note(rows,"stops when you leave")
  else
    item(rows,"SPACE","listen")
  end
  if not melodic then
    item(rows,"ENTER","split here")
    item(rows,"BACKSPACE","delete cursor")
    item(rows,"CTRL+G","grid of slices")
    note(rows,"as many as the slices field")
    item(rows,"CTRL+D","detect onsets")
    item(rows,"CTRL+S","save cursors")
  elseif kind=="clip" then
    item(rows,"ENTER","loop on/off")
  else
    item(rows,"ENTER","listen")
  end
  item(rows,"CTRL+N","normalize on/off")
  note(rows,"peak to 0 dB, file kept")
  note(rows,"header: n/ when on")
  item(rows,"TAB","back to fields")
  item(rows,"CTRL+R","record a new one")
  if not melodic then
    item(rows,"E1","kick under slice")
  end
  item(rows,"E2","move cursor")
  item(rows,"E3","zoom")
  item(rows,"K2","next cursor")
  item(rows,"K3",kind=="clip" and "loop on/off" or "listen")
  if not melodic then
    item(rows,"K1+K3","detect onsets")
  end
  if kind=="clip" then
    heading(rows,"markers")
    item(rows,"s","start","loop start")
    item(rows,"e","end","loop end")
    note(rows,"header: loop length in")
    note(rows,"beats at the clip's bpm")
    note(rows,"moves are heard at once")
  elseif melodic then
    heading(rows,"markers")
    item(rows,"s","start","note starts")
    item(rows,"p","ping","loop start")
    item(rows,"P","pong","loop end")
    note(rows,"loops back and forth")
    item(rows,"e","end")
  end
  global_keys(rows)
  return rows
end

-- the record page (CTRL+R on the Instrument screen; lib/recorder.lua)
function Help.record_rows()
  local rows={}
  heading(rows,"record")
  item(rows,"UP DOWN","source/start/level")
  item(rows,"LEFT RIGHT","change it")
  item(rows,"ENTER","record, stop")
  note(rows,"up to 60 s")
  heading(rows,"level")
  item(rows,"LEFT RIGHT","1 dB, SHIFT: 6 dB")
  note(rows,"-24 to +12 dB, also")
  note(rows,"while recording (E3 too)")
  item(rows,"BACKSPACE","back to 0 dB")
  note(rows,"meters show the take:")
  note(rows,"! = full scale, turn down")
  item(rows,"CTRL+R","back: a take")
  note(rows,"not saved is lost")
  heading(rows,"source")
  item(rows,"in","the norns inputs")
  item(rows,"resample","norns output")
  heading(rows,"start")
  item(rows,"next launch","quantized")
  note(rows,"while playing: starts and")
  note(rows,"stops like queued patterns")
  note(rows,"ENTER twice: stop now")
  item(rows,"now","right away")
  heading(rows,"trim")
  item(rows,"CTRL+L/R","start/end marker")
  item(rows,"LEFT RIGHT","move it")
  item(rows,"SHIFT+L/R","big steps")
  item(rows,"SPACE","play the part kept")
  item(rows,"ENTER","use it: saved to")
  note(rows,"audio/zyxdrasil/recordings")
  item(rows,"BACKSPACE","discard: twice")
  item(rows,"E2","marker")
  item(rows,"E3","move it")
  global_keys(rows)
  return rows
end

-- the file picker (CTRL+O on the Instrument screen; lib/viewselect.lua)
function Help.files_rows()
  local rows={}
  heading(rows,"load a sample")
  item(rows,"UP DOWN","choose")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"RIGHT","open folder / listen")
  item(rows,"LEFT","up a folder")
  note(rows,"or BACKSPACE")
  item(rows,"ENTER","open folder / listen")
  item(rows,"hold ENTER","load the sample")
  item(rows,"CTRL+O","back to fields")
  item(rows,"project samples","")
  note(rows,"top of audio: samples a")
  note(rows,"bundle brought with it")
  global_keys(rows)
  return rows
end

-- the oilcan kit list (CTRL+O on an oilcan instrument; lib/kitlist.lua)
-- the instrument library's load list (Instrument screen, library row, load; lib/instlib.lua)
function Help.instlib_rows()
  local rows={}
  heading(rows,"library")
  item(rows,"UP DOWN","pick")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"ENTER","load")
  note(rows,"into the shown number:")
  note(rows,"its patterns play it")
  note(rows,"in use or edited:")
  note(rows,"ENTER again")
  item(rows,"ESC","back")
  note(rows,"norns: E2 pick, K3 load,")
  note(rows,"K2 back")
  heading(rows,"saving")
  note(rows,"library row, save:")
  note(rows,"under the instrument's")
  note(rows,"name, in data/zyxdrasil/")
  note(rows,"instruments; a name saved")
  note(rows,"before: ENTER again")
  return rows
end

function Help.kits_rows()
  local rows={}
  heading(rows,"oilcan kits")
  item(rows,"UP DOWN","choose")
  item(rows,"PAGE UP DOWN","4 at a time")
  item(rows,"ENTER","load the kit")
  note(rows,"top row: save as a new kit")
  item(rows,"CTRL+S","overwrite the kit")
  note(rows,"press twice to confirm")
  item(rows,"CTRL+O TAB","back to fields")
  item(rows,"E2","choose")
  item(rows,"K3","load / save new")
  item(rows,"K2","back to fields")
  global_keys(rows)
  return rows
end

function Help:open(rows,title)
  self.rows=rows
  self.title=title or "HELP"
  self.top=1
  self.on=true
  self.h_down=true
end

function Help:close()
  self.on=false
end

-- changing screens: forget the held H too
function Help:reset()
  self.on=false
  self.h_down=false
end

function Help:scroll(d)
  self.top=util.clamp(self.top+d,1,math.max(1,#self.rows-VISIBLE_ROWS+1))
end

-- keys while the page is up or H is still down. Returns true if the key was used here.
function Help:keyboard(k,v)
  local is_h=k=="H" or k:sub(-2)=="+H"
  if is_h and v==0 then
    self.h_down=false
    self:close()
    return true
  end
  if is_h and self.h_down then
    return true -- key repeat of the H that opened the page
  end
  if not self.on then
    return false
  end
  if v>0 and (k=="CTRL+UP" or k=="CTRL+DOWN") then
    self:scroll(k=="CTRL+UP" and -1 or 1)
  end
  return true -- nothing reaches the screen while the page is up
end

function Help:redraw()
  screen.level(0)
  screen.rect(0,0,128,64)
  screen.fill()
  screen.level(look.bar)
  screen.rect(0,0,128,7)
  screen.fill()
  screen.level(look.bar_text)
  screen.move(1,6)
  screen.text(self.title or "HELP")
  screen.move(127,6)
  screen.text_right("E2 scroll")

  for i=self.top,math.min(#self.rows,self.top+VISIBLE_ROWS-1) do
    local r=self.rows[i]
    local y=8*(i-self.top+1)+7
    if r.heading~=nil then
      screen.level(look.label)
      screen.move(1,y)
      screen.text(r.heading)
      local x=screen.text_extents(r.heading)+4
      screen.rect(x,y-3,127-x,1)
      screen.fill()
    elseif r.note~=nil then
      screen.level(look.label)
      screen.move(8,y)
      screen.text(r.note)
    else
      screen.level(look.content)
      screen.move(2,y)
      screen.text(r.key)
      screen.level(look.text)
      screen.move(2+math.max(10,screen.text_extents(r.key)+5),y)
      screen.text(r.label)
      screen.move(125,y)
      screen.text_right(r.range)
    end
  end

  -- scroll position, when the list is longer than the screen
  if #self.rows>VISIBLE_ROWS then
    local h=math.max(3,math.floor(56*VISIBLE_ROWS/#self.rows))
    local y=8+math.floor((56-h)*(self.top-1)/(#self.rows-VISIBLE_ROWS))
    screen.level(look.off)
    screen.rect(127,y,1,h)
    screen.fill()
  end
end

return Help
