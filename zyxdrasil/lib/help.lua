-- the help page: CTRL+H opens it and it stays, on the screens that have one (help_rows); CTRL+H
-- again or ESC closes it, and a key that goes to a screen (CTRL+K, P, I, J, L, U) closes it and goes there.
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
  note(rows,"again: audio out, mixer")
end

local function everywhere_keys(rows)
  heading(rows,"everywhere")
  item(rows,"CTRL+ENTER","play / stop")
  item(rows,"CTRL+SHIFT+ENTER","silence")
  item(rows,"CTRL+1-8","select track")
  item(rows,"ALT+1-9,0","mute group 1-10")
  item(rows,"ALT+SHIFT+1-8","reverb throw")
  item(rows,"ALT+SHIFT+Q-I","delay throw")
  note(rows,"track 1-8, while held")
  item(rows,"CTRL+SHIFT+M","MIDI learn")
  note(rows,"on a row of FX, audio in or")
  note(rows,"out, track, a mixer strip,")
  note(rows,"an instrument's knob row")
  item(rows,"CTRL+H","this help; again: close")
  note(rows,"UP DOWN scroll, ESC closes;")
  note(rows,"a screen's key goes there")
end

local function global_keys(rows)
  screen_keys(rows)
  everywhere_keys(rows)
end

-- the list of CTRL+F (lib/uses.lua)
function Help.uses_rows()
  local rows={}
  heading(rows,"where used")
  item(rows,"UP DOWN","pick")
  item(rows,"ENTER","go to the slot")
  item(rows,"ESC","back (CTRL+F too)")
  item(rows,"E2","pick")
  item(rows,"K3","go to the slot")
  item(rows,"K2","back")
  return rows
end

-- the rows for an instrument (nil: none assigned)
function Help.pattern_rows(inst)
  local rows={}
  local ty=inst~=nil and schema.types[inst.type] or nil
  local kit=inst~=nil and schema.is_kit(inst.type,function(f) return instrument_.value(inst,f) end)
  local hex=inst~=nil and (inst.type==TYPE_DRUM or inst.type==TYPE_OILCAN or inst.type==TYPE_CLIP or kit)

  heading(rows,ty~=nil and ty.name or "no instrument")
  local has={}
  for _,f in ipairs(ty~=nil and ty.fields or {}) do
    has[f]=true
  end
  local any=false
  for _,letter in ipairs(schema.shortcode_order) do
    -- mx.synths: j<mod>!<value> for mod 1-4, named for the chosen synth
    local mx_j=letter=="j" and inst~=nil and inst.type==TYPE_MXSYNTHS
    if mx_j then
      local get=function(field) return inst.values~=nil and instrument_.value(inst,field) or nil end
      for m=1,4 do
        if not schema.unused(inst.type,get,"mod"..m) then
          item(rows,"j"..m.."!",schema.label_for(inst.type,get,"mod"..m),"0-100")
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
          for line in hint.note:gmatch("[^\n]+") do -- a hint wider than the screen is written as lines
            note(rows,line)
          end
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
    note(rows,"m1!48!sin!50  m2!!sqr")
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
  elseif kit then
    item(rows,"0-7","slot 1-8")
    item(rows,"03","slots together")
    note(rows,"j i k l M on a note go")
    note(rows,"to the slot it plays")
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
  item(rows,'"',"the note before, again")
  note(rows,'c4 c5 " . plays c4 c5 c5')
  item(rows,"c x3 v-6","codes after a note")
  item(rows,"q50!2","chance, each 2nd time")
  note(rows,"the 1st round first; !2-!255")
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
  item(rows,"SHIFT+UP DOWN","mark lines")
  note(rows,"ESC, typing: no marks")
  item(rows,"CTRL+C","copy the line")
  item(rows,"CTRL+X","cut the line")
  item(rows,"CTRL+V","paste above")
  item(rows,"CTRL+D","duplicate the line")
  item(rows,"ALT+UP DOWN","move the line")
  note(rows,"these, octave, semitone:")
  note(rows,"the marked lines, if any")
  item(rows,"CTRL+B","rewrite the line")
  note(rows,"invert, reverse, rotate,")
  note(rows,"shuffle, strip codes, mirror")
  note(rows,"octave fold and scatter,")
  note(rows,"chords and arp to notes,")
  note(rows,"euclid, to scale, ramp code")
  note(rows,"ENTER: the line or marks")
  note(rows,"SHIFT+ENTER: every line")
  note(rows,"L/R: a setting  ESC: close")
  note(rows,"E2 E3 K3 K2 do the same")
  item(rows,"CTRL+F","where the pattern is")
  item(rows,"CTRL+SHIFT+C","copy all")
  item(rows,"CTRL+SHIFT+V","paste all")
  note(rows,"replaces the whole text")
  item(rows,"CTRL+Q","clear the text")
  item(rows,"CTRL+UP DOWN","line octave")
  item(rows,"CTRL+SHIFT+UP","semitone up")
  item(rows,"CTRL+SHIFT+DOWN","and down")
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
  note(rows,"cut, paste, clear, clone,")
  note(rows,"row moves")
  item(rows,"CTRL+Y","redo (CTRL+SHIFT+Z)")
  item(rows,"INSERT","an empty row")
  note(rows,"the rest moves down")
  item(rows,"CTRL+DELETE","delete the row")
  note(rows,"the rest moves up")
  item(rows,"ALT+UP DOWN","move the row")
  item(rows,"CTRL+D","duplicate the row")
  note(rows,"right below, over what's")
  note(rows,"there")
  item(rows,"CTRL+SHIFT+D","as new ptns")
  note(rows,"these four: selected rows")
  note(rows,"too. Names, what plays and")
  note(rows,"jump rows go along")
  item(rows,"HOME END","first, last filled")
  item(rows,"CTRL+HOME","the playing row")
  item(rows,"PAGE UP DOWN","6 rows")
  item(rows,"CTRL+F","where the pattern is")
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
  item(rows,"CTRL+SHIFT+N","name the track")
  note(rows,"3 letters, for its number")
  note(rows,"lap timer (CTRL+U): top right")
  note(rows,"the time since a named row")
  note(rows,"started; stop all: zero")
  item(rows,"SPACE","mark slot")
  note(rows,"empty slot: mark a stop")
  item(rows,"CTRL+SPACE","queue marked")
  note(rows,"no marks: this slot")
  note(rows,"on a slot that waits:")
  note(rows,"its launch is taken back")
  item(rows,"TAB","the slot's sample")
  item(rows,"CTRL+SHIFT+SPACE","")
  note(rows,"queue the whole row")
  item(rows,"CTRL+M","mute track")
  item(rows,"SHIFT+M","solo track")
  item(rows,"CTRL+S","quick save")
  note(rows,"first time: asks a name")
  note(rows,"a dot by the play mark:")
  note(rows,"there is unsaved work")
  item(rows,"CTRL+UP DOWN","tempo")
  note(rows,"with SHIFT: by 10")
  item(rows,"CTRL+Q","launch quantize")
  note(rows,"with SHIFT: the one before")
  item(rows,"CTRL+B","bounce the slot")
  note(rows,"a menu: UP DOWN the row,")
  note(rows,"L/R the choice, ENTER goes")
  note(rows,"clip: plays once, recorded")
  note(rows,"dry; a clip with it takes")
  note(rows,"the slot; CTRL+Z: back")
  note(rows,"file: the file only")
  note(rows,"end: cut on the last pulse")
  note(rows,"(loops), or ring out: the")
  note(rows,"track stops, the tail is in")
  note(rows,"60 s at most; ESC ends it")
  note(rows,"a MIDI slot: a .mid file in")
  note(rows,"data/zyxdrasil/midi; with")
  note(rows,"audio in: .mid is a choice")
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
  heading(rows,"launchpad pro")
  note(rows,"8 tracks x the screen's 6")
  note(rows,"rows; row 7 mutes, row 8")
  note(rows,"solos the track")
  item(rows,"pad","launch the slot")
  item(rows,"> (right)","launch the row")
  item(rows,"up / down","scroll the rows")
  item(rows,"Shift+PLAY","play/stop")
  item(rows,"Shift+pad","mark; Click: go")
  item(rows,"Undo","take back launches")
  item(rows,"Quantise","launch quantize")
  item(rows,"Double+pad","beat repeat")
  note(rows,"rows 1-6: repeat 1-6")
  item(rows,"Sends+pad","throws, punches")
  note(rows,"row 1 delay, 2 reverb")
  note(rows,"throw; rows 3-6 punch")
  note(rows,"knobs 1-4; harder: more")
  item(rows,"Arm+pad","retrig hold (drums)")
  item(rows,"Track+pad","pick the track")
  item(rows,"Mute+pad","mute the track")
  item(rows,"Solo+pad","solo the track")
  item(rows,"Stop+pad","stop the track")
  item(rows,"Shift+Stop","stop every track")
  item(rows,"Note","play the track's notes")
  item(rows,"Device","knobs, volume, sends")
  item(rows,"Volume","the 8 track volumes")
  item(rows,"User","mix effects, a column")
  note(rows,"each; Shift: while held")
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
  note(rows,"the last used first")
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
  item(rows,"template","ENTER: pick one")
  note(rows,"new project is then a copy")
  note(rows,"of it, with no name")
  note(rows,"BACKSPACE: none")
  heading(rows,"tidy")
  item(rows,"save all inst.","ENTER twice")
  note(rows,"every instrument to the")
  note(rows,"library; no name: named")
  note(rows,"<project>-NN")
  item(rows,"recover","ENTER twice: the")
  note(rows,"work that autosave kept")
  item(rows,"autosave","a recovery copy")
  note(rows,"while stopped, every 30 s")
  note(rows,"at most; never while it")
  note(rows,"plays, never over a project")
  item(rows,"load last at start","the")
  note(rows,"last project, when the")
  note(rows,"script starts")
  item(rows,"update zyxdrasil","ENTER:")
  note(rows,"the script's newest, as")
  note(rows,"maiden's update does it;")
  note(rows,"then load the script again")
  item(rows,"MIDI programs from","1 or 0:")
  note(rows,"how a pattern's program is")
  note(rows,"counted (pattern settings)")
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
  item(rows,"lap timer","on project screen")
  note(rows,"its value here: the total")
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
  heading(rows,"launchpad")
  note(rows,"LP note velocity - a harder")
  note(rows,"hit is louder, or not")
  note(rows,"LP throw velocity - harder")
  note(rows,"hit throws, punches more")
  note(rows,"dj filter - its column on")
  note(rows,"the User page: both, the")
  note(rows,"low-pass or the high-pass")
  note(rows,"port - which of its USB")
  note(rows,"ports (2, if it stays dark")
  note(rows,"try another)")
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
  item(rows,"CTRL+SHIFT+M","MIDI learn")
  note(rows,"move a controller: the strip")
  note(rows,"shown; again: off")
  item(rows,"ENTER","on in / out:")
  note(rows,"audio in / out settings")
  item(rows,"CTRL+L","audio out: dj filter,")
  note(rows,"limiter, sidechain, eq")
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
  item(rows,"CTRL+Z","undo a row's change")
  item(rows,"CTRL+Y","redo (CTRL+SHIFT+Z)")
  item(rows,"CTRL+SHIFT+M","MIDI learn")
  note(rows,"move a control; again: off")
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
  item(rows,"CTRL+SHIFT+L/R","jump cutoff")
  note(rows,"full LP, off, full HP")
  heading(rows,"dj filter")
  note(rows,"the whole mix, after all fx")
  item(rows,"cutoff","below 0 low-pass")
  note(rows,"above 0 high-pass, 0 off")
  item(rows,"resonance","peak at cutoff")
  note(rows,"notch: narrower")
  item(rows,"type","lp/hp, lp/notch,")
  note(rows,"notch/hp")
  heading(rows,"eq")
  note(rows,"low under 100 Hz, high")
  note(rows,"over 8 kHz, mid a bell at")
  note(rows,"'mid freq'; 0 dB: nothing")
  heading(rows,"limiter")
  note(rows,"last of all, off unless")
  note(rows,"turned on: nothing gets")
  note(rows,"past the ceiling")
  item(rows,"release","how fast it lets go")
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
  item(rows,"CTRL+Z","undo a row's change")
  item(rows,"CTRL+Y","redo (CTRL+SHIFT+Z)")
  item(rows,"CTRL+SHIFT+M","MIDI learn")
  note(rows,"move a control; again: off")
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
  item(rows,"mode","stereo, or ping pong:")
  note(rows,"repeats left, right, left")
  item(rows,"type","tape, or pitch: each")
  note(rows,"repeat moved once more by")
  note(rows,"'repeat pitch'")
  item(rows,"wow and flutter","wavers")
  item(rows,"saturation","tames repeats")
  item(rows,"repeat tone","lower: each one")
  note(rows,"darker")
  heading(rows,"flanger")
  item(rows,"type","flanger, chorus or")
  note(rows,"ensemble (each: depth)")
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
  item(rows,"CTRL+SHIFT+L/R","a new one")
  note(rows,"RIGHT: lowest free, then")
  note(rows,"next free up; LEFT: down")
  item(rows,"ENTER","assign to pattern")
  item(rows,"library","top row: save, load")
  note(rows,"LEFT RIGHT pick, ENTER")
  note(rows,"save: under its name")
  note(rows,"load: into this number")
  item(rows,"CTRL+SHIFT+C","clone")
  note(rows,"to the next free number")
  item(rows,"CTRL+ALT+C","copy all of it")
  item(rows,"CTRL+ALT+V","paste over this")
  note(rows,"kept between projects")
  item(rows,"CTRL+Z","undo")
  item(rows,"CTRL+Y","redo (CTRL+SHIFT+Z)")
  note(rows,"here and on the LFO page")
  note(rows,"after a value, what the")
  note(rows,"track plays: (a note's code)")
  note(rows,"{a knob} [the track's own]")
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
    item(rows,"CTRL+R","a sound at random")
    note(rows,"for the timbre shown;")
    note(rows,"CTRL+Z: the old one")
    item(rows,"CTRL+C","copy timbre")
    item(rows,"CTRL+V","paste timbre")
    note(rows,"into the shown timbre,")
    note(rows,"any oilcan instrument")
  elseif ty.slots then
    item(rows,"kit","on: digits 0-7 play")
    note(rows,"eight slots, each a sound;")
    note(rows,"off: one sound, by notes")
    item(rows,"CTRL+R","a sound at random")
    note(rows,"for the slot shown (kit")
    note(rows,"off: the one sound);")
    note(rows,"CTRL+Z: the old one")
    item(rows,"CTRL+C","copy slot")
    item(rows,"CTRL+V","paste slot")
    note(rows,"into the shown slot")
  end
  if inst~=nil and inst.type==TYPE_SYNK then
    item(rows,"model","16 oscillators;")
    note(rows,"timbre and color do in")
    note(rows,"each what suits it:")
    note(rows,"sync: tuning, balance")
    note(rows,"sub: shape, sub level")
    note(rows,"3 ...: two intervals")
    note(rows,"fm: amount, interval")
    note(rows,"swarm: spread, low cut")
    note(rows,"fold: amount, sine/tri")
    note(rows,"buzz: harmonics, detune")
    note(rows,"one voice: a new note")
    note(rows,"cuts the one before")
  end
  if inst~=nil and inst.type==TYPE_HRINGIR then
    note(rows,"a struck resonator:")
    item(rows,"structure","harmonic to bell")
    item(rows,"brightness","the tone")
    item(rows,"damping","how long it rings")
    item(rows,"position","where it is struck")
  end
  if inst~=nil and inst.type==TYPE_MIDI then
    item(rows,"cc 1-4","a controller's number")
    note(rows,"past 127: pitch bend, then")
    note(rows,"aftertouch. Under it the")
    note(rows,"value: sent as it changes;")
    note(rows,"a knob or an LFO moves it")
    note(rows,"bend: 64 is none")
    item(rows,"timing","its MIDI comes later")
  end
  if lfo_.has_lfos(inst~=nil and inst.type or -1) then
    item(rows,"CTRL+I","LFO page")
    note(rows,"~ after a label: an LFO")
    note(rows,"moves that field")
  end
  item(rows,"CTRL+F","its patterns, slots")
  note(rows,"spread: each note has its")
  note(rows,"own place left or right of")
  note(rows,"the pan (order: in turn or")
  note(rows,"random); voice detune: and")
  note(rows,"is tuned a little by it.")
  note(rows,"Not with a mono release")
  note(rows,"knob 1-4, punch: where the")
  note(rows,"field jumps while the knob")
  note(rows,"is punched (grid: THROW +")
  note(rows,"rows 3-6; PARAMS: punch)")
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
  item(rows,"CTRL+Z, CTRL+Y","undo, redo")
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
  note(rows,"shape, past LFO shapes:")
  item(rows,"AD AHD ADSR","once a note")
  note(rows,"times in ms, sustain in %")
  note(rows,"ADSR lets go at note end")
  note(rows,"amount below 0: down")
  note(rows,"m2!120: decay 120 ms")
  note(rows,"a note's shortcode keeps")
  note(rows,"its own value: no LFO")
  note(rows,"m1!48!sin!50 on a note")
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
  elseif kind=="clip" then
    item(rows,"ENTER","loop on/off")
  else
    item(rows,"ENTER","listen")
  end
  item(rows,"CTRL+B","list: do to the sample")
  note(rows,"UP DOWN pick, ENTER does")
  note(rows,"ESC closes (E2, K3, K2)")
  item(rows,"CTRL+Z","undo: cursors, kick,")
  note(rows,"normalize, detected onsets")
  item(rows,"CTRL+Y","redo (CTRL+SHIFT+Z)")
  note(rows,"normalize: peak to 0 dB,")
  note(rows,"file kept, header n/")
  note(rows,"mono: a copy, about half")
  note(rows,"the CPU; again: stereo")
  if not melodic then
    note(rows,"detect onsets, grid of")
    note(rows,"slices (as many as the")
    note(rows,"slices field), save cursors")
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
    heading(rows,"mode (instrument)")
    note(rows,"wavetable: the file is a row")
    note(rows,"of cycles, position picks")
    note(rows,"marks on top: the cycles")
    note(rows,"granular: grains around the")
    note(rows,"position, from start to end")
    note(rows,"dotted line: the position")
    note(rows,"j on a note sets it (0-100)")
  end
  global_keys(rows)
  return rows
end

-- the record page (CTRL+R on the Instrument screen; lib/recorder.lua)
function Help.record_rows()
  local rows={}
  heading(rows,"record")
  item(rows,"UP DOWN","source/start/level")
  note(rows,"a track source: and track")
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
  item(rows,"track","one track alone")
  note(rows,"at its volume, no sends")
  heading(rows,"start")
  item(rows,"next launch","quantized")
  note(rows,"while playing: starts and")
  note(rows,"stops like queued patterns")
  note(rows,"ENTER twice: stop now")
  item(rows,"now","right away")
  item(rows,"pattern end","where its")
  note(rows,"pattern starts again: the")
  note(rows,"recorded or selected track")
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
  heading(rows,"chain")
  item(rows,"M","mark / unmark a file")
  item(rows,"CTRL+A","mark all here")
  item(rows,"ESC","no marks")
  item(rows,"hold ENTER","marked: one file")
  note(rows,"of them, in the order")
  note(rows,"marked, then loaded")
  note(rows,"drum: each is a slice")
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
end

function Help:close()
  self.on=false
end

-- changing screens: the page goes
function Help:reset()
  self.on=false
end

function Help:scroll(d)
  self.top=util.clamp(self.top+d,1,math.max(1,#self.rows-VISIBLE_ROWS+1))
end

-- the keys that go to a screen: with the page up they close it and do what they always do
local PAGE_KEYS={["CTRL+K"]=true,["CTRL+P"]=true,["CTRL+I"]=true,["CTRL+J"]=true,["CTRL+L"]=true,["CTRL+U"]=true}
local SCROLL={UP=-1,DOWN=1,["CTRL+UP"]=-1,["CTRL+DOWN"]=1,PAGEUP=-VISIBLE_ROWS,PAGEDOWN=VISIBLE_ROWS}

-- keys while the page is up (it stays until CTRL+H again, ESC or a screen's key). Returns true if
-- the key was used here: nothing else reaches the screen under the page.
function Help:keyboard(k,v)
  if not self.on then
    return false
  end
  if PAGE_KEYS[k] then
    if v==1 then
      self:close()
      return false -- on to the screen it names
    end
    return true
  end
  if v==1 and (k=="CTRL+H" or k=="ESC") then
    self:close()
  elseif v>0 and SCROLL[k]~=nil then
    self:scroll(SCROLL[k])
  elseif v>0 and k=="HOME" then
    self.top=1
  elseif v>0 and k=="END" then
    self:scroll(#self.rows)
  end
  return true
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
  screen.text_right("CTRL+H closes")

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
