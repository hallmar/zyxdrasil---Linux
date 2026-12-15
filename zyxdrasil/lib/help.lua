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
      if has[field] then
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
  note(rows,"each sets its own note only")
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
    note(rows,"empty pattern: one bar")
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
  return rows
end

-- the keys that work on every screen (zyxdrasil.lua keyboard.code)
local function global_keys(rows)
  heading(rows,"screens")
  item(rows,"CTRL+K","project")
  note(rows,"again: fx (reverb, delay)")
  item(rows,"CTRL+P","pattern")
  item(rows,"CTRL+I","instrument")
  item(rows,"CTRL+J","track")
  item(rows,"CTRL+U","project settings")
  item(rows,"CTRL+L","mixer")
  note(rows,"again: master fx, mixer")
  heading(rows,"everywhere")
  item(rows,"CTRL+ENTER","play / stop")
  item(rows,"CTRL+SHIFT+ENTER","stop all sound")
  item(rows,"CTRL+1-8","select track")
  item(rows,"ALT+1-9,0","mute group 1-10")
  item(rows,"CTRL+H","this help (hold)")
end

function Help.project_rows()
  local rows={}
  heading(rows,"project")
  item(rows,"arrows","move")
  note(rows,"hold UP, DOWN: keeps going")
  item(rows,"CTRL+LEFT","previous pattern")
  item(rows,"CTRL+RIGHT","next pattern")
  note(rows,"existing ones only")
  note(rows,"on an empty slot: last used")
  item(rows,"CTRL+SHIFT+RIGHT","")
  note(rows,"new empty pattern")
  item(rows,"BACKSPACE","clear slot")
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
  note(rows,"launch quantize, swing")
  heading(rows,"grid 16x8")
  note(rows,"cols 1-8 = tracks 1-8")
  note(rows,"rows 1-6 = rows on screen")
  item(rows,"slot","queue, select")
  note(rows,"empty slot: queue a stop")
  note(rows,"hold MARK: mark it")
  item(rows,"col 9","queue the row")
  item(rows,"row 7 L","mute, lit = on")
  item(rows,"row 8 L","solo")
  item(rows,"row 7 R","stop track")
  item(rows,"row 8 R","retrig hold")
  item(rows,"col 16","UP, DOWN,")
  note(rows,"PLAY, GO")
  note(rows,"hold UP, DOWN: keeps going")
  item(rows,"col 15","SHIFT (row 3),")
  note(rows,"MARK (row 4)")
  item(rows,"SHIFT+PLAY","play/stop")
  item(rows,"GO","queue marked")
  item(rows,"hold SHIFT","slots: beat repeat")
  note(rows,"col = track, row = repeat")
  note(rows,"1-6 (Track screen, CTRL+J)")
  note(rows,"hold a pad: it repeats")
  note(rows,"let go: back in place")
  heading(rows,"arc")
  note(rows,"rings 1-4 = knobs 1-4 of")
  note(rows,"the selected track")
  item(rows,"turn","move the knob")
  note(rows,"one turn: the whole range")
  item(rows,"press","what it controls")
  note(rows,"T3 K2 cutoff: 1.2 kHz")
  note(rows,"dotted ring: does nothing")
  global_keys(rows)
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
  item(rows,"SHIFT+LEFT RIGHT","tempo: 10 BPM")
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
  item(rows,"make bundle","saves, then zips")
  note(rows,"the project, its samples and")
  note(rows,".cursors files, in the")
  note(rows,"background")
  item(rows,"load bundle","pick, ENTER twice")
  note(rows,"unzips into the project's")
  note(rows,"folder, samples included")
  note(rows,"same name, other project:")
  note(rows,"loads as name-2")
  note(rows,"data/zyxdrasil/bundles")
  note(rows,"copy zips there by hand")
  heading(rows,"playback")
  item(rows,"tempo","norns BPM, 1-300")
  note(rows,"same as PARAMS > CLOCK")
  note(rows,"a pattern's tempo at start")
  note(rows,"changes it when it plays")
  item(rows,"launch quantize","")
  note(rows,"when queued patterns start")
  item(rows,"swing","off, 16th or 8th")
  note(rows,"the 2nd of each pair late")
  note(rows,"all saved with the project")
  heading(rows,"controllers")
  item(rows,"MIDI feedback","off, on")
  note(rows,"knobs 1-4 mapped in PARAMS")
  note(rows,"> MAP: the controller gets")
  note(rows,"their live value back")
  note(rows,"(motor faders, LED rings)")
  note(rows,"saved with the project")
  heading(rows,"files")
  note(rows,"data/zyxdrasil/projects/NAME")
  note(rows,"project.json, patterns/,")
  note(rows,"instruments/, samples/")
  note(rows,"samples stay where they are:")
  note(rows,"the project keeps their path")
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
  note(rows,"with UP DOWN and quick keys")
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
  item(rows,"mode","stereo: one set,")
  note(rows,"mono+mono: one per side")
  item(rows,"level","-60..+6 dB, then off")
  item(rows,"width","stereo: 100% L/R,")
  note(rows,"0% both center")
  item(rows,"ducks the mix","drives sidechain")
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
  item(rows,"input lowpass","cuts highs going in")
  item(rows,"input highpass","cuts lows going in")
  item(rows,"diffusion","smears the attack")
  item(rows,"tail density","thickness of the tail")
  item(rows,"mod","chorus in the tail")
  note(rows,"runs while a track sends")
  note(rows,"send: instrument reverb send")
  note(rows,"or z on a note")
  heading(rows,"delay")
  item(rows,"time","delay time")
  note(rows,"steps of 1/16 beat")
  item(rows,"feedback time","time to fade out")
  note(rows,"send: instrument delay send")
  note(rows,"or Z on a note")
  heading(rows,"flanger")
  item(rows,"rate","sweep speed")
  item(rows,"depth","how far it sweeps")
  item(rows,"delay","centre of the sweep")
  item(rows,"feedback","ring; below 0 hollow")
  item(rows,"stereo width","L/R sweep apart")
  item(rows,"level","flanger return")
  note(rows,"runs while a track sends")
  note(rows,"send: instrument flanger send")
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
  note(rows,"on the whole mix, after all fx")
  item(rows,"cutoff","below 0 low-pass")
  note(rows,"above 0 high-pass, 0 off")
  item(rows,"resonance","peak at the cutoff")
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
  item(rows,"CTRL+LEFT","previous instrument")
  item(rows,"CTRL+RIGHT","next instrument")
  item(rows,"ENTER","assign to pattern")
  item(rows,"CTRL+SHIFT+C","clone instrument")
  note(rows,"to the next free number")
  item(rows,"letters","type the name")
  note(rows,"on the name row, BACKSPACE")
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
  item(rows,"CTRL+L/R","previous / next LFO")
  item(rows,"1-4","LFO 1-4")
  item(rows,"CTRL+SHIFT+C","clone instrument")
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
  item(rows,"dir","both ways or up")
  item(rows,"free","keeps running")
  item(rows,"retrig","restarts each note")
  item(rows,"hold","once, keeps the end")
  item(rows,"once","once, then rests")
  note(rows,"restarts: transport start")
  note(rows,"a shortcode on a note keeps")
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
  item(rows,"SHIFT+L/R","big steps")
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
  item(rows,"resample","what the norns plays")
  heading(rows,"start")
  item(rows,"next launch","on the launch grid")
  note(rows,"while playing: starts and")
  note(rows,"stops like queued patterns")
  note(rows,"ENTER twice: stop now")
  item(rows,"now","right away")
  heading(rows,"trim")
  item(rows,"CTRL+L/R","start or end marker")
  item(rows,"LEFT RIGHT","move it")
  item(rows,"SHIFT+L/R","big steps")
  item(rows,"SPACE","play the part kept")
  item(rows,"ENTER","use it: saved to")
  note(rows,"audio/zyxdrasil/recordings")
  item(rows,"BACKSPACE","throw away, again")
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
  note(rows,"top of audio: the samples a")
  note(rows,"bundle brought with it")
  global_keys(rows)
  return rows
end

-- the oilcan kit list (CTRL+O on an oilcan instrument; lib/kitlist.lua)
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
