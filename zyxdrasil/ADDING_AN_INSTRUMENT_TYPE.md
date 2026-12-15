# Adding an instrument type

How to add a new kind of instrument (a "clade") to zyxdrasil.

The worked example is a 303-style acid voice called `TYPE_ACID`. Notes marked **Percussion** cover a drum voice. Trom (`TYPE_TROM`, one channel of a Syncussion-style drum) is a finished percussion type to copy from. Thrir (`TYPE_THRIR`) is a finished 303-style type, with per-note slide and accent.

Places in the code are named by table or function, not by line number, so they stay correct as the files change.

## Overview

| Step | File | What |
|---|---|---|
| 1 | `lib/instrument_schema.lua` | the type number |
| 2 | `lib/instrument_schema.lua` | new fields, in `Schema.fields` |
| 3 | `lib/instrument_schema.lua` | the type, in `Schema.types` and `Schema.type_order` |
| 4 | `lib/track.lua` | the play function, in `self.play_fn` |
| 5 | `lib/Engine_zyxdrasil.sc` | the SynthDef |
| 6 | `lib/Engine_zyxdrasil.sc` | the engine command that plays a note |
| 7 | several | optional extras: live edits, shortcodes, hex notes, description |

The schema covers a lot on its own: saving and loading, the Instrument screen, the macro knobs and MIDI mapping all read it. You don't need to change them.

## 1. The type number

At the top of `lib/instrument_schema.lua`, after `TYPE_CLIP=14`:

```lua
TYPE_ACID=15
```

Take the next free number. Never renumber or reuse a number, because saved instruments store it. (Number 2 was dx7's, number 8 was tonic's and number 13 was wsyn's. Einradda, trom and thrir took them over on purpose, so old dx7, tonic and wsyn instruments load as einradda, trom and thrir. Number 12 was jf's: it stays unused, and `Instrument.loads` turns an old jf instrument into crow with its "jf" outputs.)

## 2. Fields

Fields live in `Schema.fields` in `lib/instrument_schema.lua`.

Reuse an existing field when it means the same thing: `volume`, `filter`, `glide`, `gate_note`, `attack`, `release`, `pan`, `compressing`, `compressible`, `send_reverb`, `send_delay`, `send_flanger` and others.

Field names are shared by every type, so give new ones a prefix:

```lua
acid_wave={label="wave",kind="option",options={"saw","square"},default=1},
acid_res={label="resonance",min=0,max=1,step=0.01,default=0.5,fmt=pct},
acid_envmod={label="env mod",min=0,max=1,step=0.01,default=0.5,fmt=pct},
acid_decay={label="decay",min=30,max=3000,step=10,default=300,exp=true,fmt=ms},
acid_accent={label="accent",min=0,max=1,step=0.01,default=0.5,fmt=pct},
```

| Key | Meaning |
|---|---|
| `label` | the name shown on the Instrument screen |
| `min`, `max` | the range. LEFT/RIGHT, `+` and `_`, and the knobs all stay inside it. |
| `step` | one LEFT/RIGHT step. SHIFT gives a coarse step. |
| `default` | a value, or a function that returns one |
| `exp=true` | steps grow with the value (fine at the low end). Use it for times and Hz. |
| `fmt(v)` | the text shown for the value. `pct`, `ms`, `num2` and `note_name` are defined at the top of the file. |
| `kind` | `"num"` (the default); `"option"` (stores the index, 1 = first; `options` is a list or a function that returns one); or `"toggle"` (stores 0 or 1) |

You can add a field to a type later without breaking anything: old saves get the field's default.

## 3. The type

Add the type to `Schema.types` in `lib/instrument_schema.lua`:

```lua
[TYPE_ACID]={name="acid",
  fields={"volume","acid_wave","filter","acid_res","acid_envmod","acid_decay",
    "acid_accent","glide","gate_note","pan","compressing","compressible",
    "send_reverb","send_delay","send_flanger"},
  knobs={"filter","acid_res","acid_envmod","acid_decay"}},
```

| Key | Meaning |
|---|---|
| `name` | shown on the Instrument screen |
| `fields` | in screen order. Always start with `"volume"`. The instrument's dB is added to the track's own volume, and `self:db()` in step 4 gives the sum. |
| `knobs` | the default fields for macro knobs 1–4 (up to four). Each instrument can reassign them on the Instrument screen. |
| `sample=true` | the type plays a sample. This adds the sample row, TAB and CTRL+O. `Schema.sample_kind` says how its sample screen works (drum slices, melodic markers or a clip's loop). |
| `timbres=true` | oilcan only (per-timbre fields) |

Then add `TYPE_ACID` to `Schema.type_order`, at the place it should come when you cycle through the types.

## 4. The play function

In `lib/track.lua`, add the play function next to `self.play_fn[TYPE_ZASSERSBY]`:

```lua
self.play_fn[TYPE_ACID]={
  note_on=function(d,mods)
    -- d.note_to_emit is the midi note after transpose and scale
    -- self:pitch() is the track's note param, or this note's n shortcode
    local note=d.note_to_emit+self:pitch()
    -- length: the "hold" field (in pulses) when set, else the note's length in the pattern
    local duration=V("gate_note")/24*clock.get_beat_sec()
    duration=duration>0 and duration or d.duration_scaled
    -- mods holds the note's modifiers from the pattern text, e.g. mods.v (dB) and
    -- mods.x (retrigs). Here a note louder than 0 dB gets the accent.
    local accent=(mods.v or 0)>0 and V("acid_accent") or 0
    if self.last_note==0 then
      self.last_note=note
    end
    self.held_notes[math.floor(note)]=true -- so a stop or instrument change releases it
    -- the note's own volume offset as db; the track's volume goes separately as vol (live),
    -- and self.locked names the engine args a shortcode set for this note only
    engine.acid_note_on(self.id,note,self.last_note,(mods.v or 0),
      V("acid_wave")-1,musicutil.note_num_to_freq(V("filter")),V("acid_res"),
      V("acid_envmod"),V("acid_decay")/1000,accent,V("glide")/1000,duration,V("pan"),
      V("compressible"),V("compressing"),V("send_reverb"),V("send_delay"),
      self:vol(),self.locked)
    self.last_note=note -- for glide from this note to the next
  end,
}
```

- `V(field)` reads the track's live copy of the instrument (`track.v`: the instrument's values, then any moved knobs), with the note's shortcode values on top. Don't read instrument values from params.
- Option fields are 1-based in Lua. Send `index-1` if the SynthDef picks with `Select` (0-based).
- The `held_notes` line lets a stop or an instrument change release the note: `track:release_notes` sends `engine.note_off` for each held note. Leave it out only for one-shot sounds that end by themselves.
- The `HELD_TYPES` table at the top of `track.lua` isn't used anywhere, so there's nothing to add there.

## 5. The SynthDef

In `lib/Engine_zyxdrasil.sc`, add the SynthDef next to `SynthDef("passersby_asr", ...)`:

```supercollider
SynthDef("acid",{
    arg hz=110,lasthz=110,amp=1,wave=0,filter=500,res=0.5,envmod=0.5,
        decay=0.3,accent=0,glide=0,duration=600,pan=0,gate=1;
    var snd,env,fenv;
    hz=XLine.kr(lasthz,hz,glide+0.001); // slide from the previous note
    snd=Select.ar(wave,[Saw.ar(hz),Pulse.ar(hz,0.5)]);
    fenv=EnvGen.kr(Env.perc(0.003,decay*(1-(accent*0.5))));
    snd=RLPF.ar(snd,(Lag.kr(filter)*(1+(fenv*envmod*8*(1+accent)))).clip(20,18000),1-(res*0.95));
    // open for "duration" seconds, then released
    env=EnvGen.ar(Env.asr(0.003,1,0.05),(gate-EnvGen.kr(Env.new([0,0,1],[duration,0]))),doneAction:2);
    // released early by engine.note_off or by the next note (gate_done)
    env=env*EnvGen.ar(Env.new([1,0],[\gate_release.kr(0.05)]),Trig.kr(\gate_done.kr(0)),doneAction:2);
    snd=Pan2.ar(snd*env*amp*(1+accent)/2,Lag.kr(pan,0.1));
    // every voice: the 20 ms fade when the track has more than 10 voices, and the live track volume
    snd=snd*EnvGen.ar(Env.new([1,0],[0.02]),Trig.kr(\kill.kr(0)),doneAction:2);
    snd=snd*Lag.kr(\vol.kr(1),0.02);
    // the standard outputs: copy these lines unchanged into every voice
    Out.ar(\outtrack.kr(0),snd);Out.ar(\out.kr(0),\compressible.kr(0)*(1-\sendreverb.kr(0))*snd);
    Out.ar(\outsc.kr(0),\compressing.kr(0)*snd);
    Out.ar(\outnsc.kr(0),(1-\compressible.kr(0))*(1-\sendreverb.kr(0))*snd);
    Out.ar(\outreverb.kr(0),\sendreverb.kr(0)*snd);Out.ar(\outdelay.kr(0),\senddelay.kr(0)*snd);
    Out.ar(\outflanger.kr(0),\sendflanger.kr(0,0.05)*snd);
}).add;
```

Keep the `kill` and `vol` lines before the outputs: the engine steals voices with `kill` and sends the track's volume as `vol`. For live edits (step 7), the engine sets SynthDef arguments by name; use a short `Lag` (10 ms at most, so live changes stay quick) on any that change while a note sounds.

The flanger send (`outflanger` / `sendflanger`) needs no note argument: `withLfo` gives each new voice the track's live `sendflanger` value, and `track_set` changes it on sounding voices. Pass `outflanger: buses.at("busFlanger")` with the other outputs (step 6); a voice that leaves it out writes its flanger send to the hardware output.

**Percussion:** a Syncussion-style voice has the same shape, minus glide and hold. A pitch sweep plus a noise layer takes the place of the filter envelope, for example:

```supercollider
hz=hz*EnvGen.kr(Env.perc(0,sweep_time)).linexp(0,1,1,sweep_depth);
snd=SinOsc.ar(hz)+(BPF.ar(WhiteNoise.ar,tone)*noise);
env=EnvGen.ar(Env.perc(0.001,decay),doneAction:2);
```

Keep the `gate_done` line so hits can still be cut off.

## 6. The engine command

In `lib/Engine_zyxdrasil.sc`, add the command next to `this.addCommand("passersby_note_on", ...)`.

The type string has one letter per argument: `s` = string, `f` = number. It must match the call in step 4, which sends the track id, 16 numbers, the volume and the locked args, so it is `s`, 17 `f`s, then `s`.

Wrap each voice's argument list in `this.withLfo(id,[...],locked)`, so the voice starts connected to the track's LFOs, and call `this.lfoTrig(id)` before starting it, so LFOs in retrig, hold and once restart with the note. If the command starts more voices later (retrigs in a `Routine`), wrap their argument list in `this.withLfo(id,this.withLive(id,[...],locked),locked)` so they also pick up live values that changed since the note started, and call `this.addVoice` for each.

```supercollider
this.addCommand("acid_note_on","sfffffffffffffffffs",{ arg msg;
    var id=msg[1].asString;
    var note=msg[2], lastnote=msg[3], db=msg[4], wave=msg[5], filter=msg[6];
    var res=msg[7], envmod=msg[8], decay=msg[9], accent=msg[10], glide=msg[11];
    var duration=msg[12], pan=msg[13], compressible=msg[14], compressing=msg[15];
    var sendReverb=msg[16], sendDelay=msg[17];
    var vol=msg[18], locked=this.lockSet(msg[19]);
    var syn;
    // monophonic: a new note cuts the one before
    if (syns.at(id).notNil,{
        if (syns.at(id).isRunning,{
            syns.at(id).set("gate_release",0.02);
            syns.at(id).set("gate_done",1);
        });
    });
    this.lfoTrig(id);
    syn=Synth.new("acid",this.withLfo(id,[
        hz: note.midicps, lasthz: lastnote.midicps, amp: db.dbamp, wave: wave,
        filter: filter, res: res, envmod: envmod, decay: decay, accent: accent,
        glide: glide, duration: duration, pan: pan,
        // the standard routing: copy unchanged
        out: buses.at("busCompressible"), outsc: buses.at("busCompressing"),
        outnsc: buses.at("busNotCompressible"), outreverb: buses.at("busReverb"),
        outflanger: buses.at("busFlanger"), outdelay: buses.at("busDelay"),
        compressible: compressible, compressing: compressing,
        sendreverb: sendReverb, senddelay: sendDelay,
        outtrack: buses.at("bus"++id), vol: vol,
    ],locked),syns.at("reverb"),\addBefore);
    NodeWatcher.register(syn);
    syns.put(id,syn);              // for the monophonic cut above
    this.addVoice(id,syn,locked);  // the track's voice list: live edits and the 10-voice limit
    nons.put(id++note.floor,syn);  // lets engine.note_off(track,note) release it
});
```

**Percussion:** drop the monophonic block if hits should ring over each other.

Changes to `.sc` files load only after **SYSTEM > RESTART** on the norns.

## 7. Optional extras

### Live edits

**Where:** the `LIVE` table at the top of `lib/track.lua`.

Add an entry for the type: each live field maps to the SynthDef arguments it sets, with any conversion. Changes to those fields (knobs, Instrument screen edits) then reach notes that are already sounding, through `engine.track_set(track,arg,value)`. Fields left out are read once, when a note starts.

```lua
[TYPE_ACID]=with_compression(with_common{
  filter=arg_fn("filter",hz),
  acid_res=arg_fn("res"),
}),
```

`with_common` adds volume (`vol`), pan and the reverb, delay and flanger sends; `with_compression` adds the two compression toggles, for types that have them; `with_release` adds `release` (in seconds), for types whose envelope releases at note off, since an envelope reads its release time when the note lets go. A shortcode on a note locks that note's args, so live changes leave it alone.

### LFOs

**Where:** `Lfo.targets` in `lib/lfo.lua`.

Add an entry for the type: each field an LFO may move maps to its SynthDef argument, with how the field's value converts (`lin`: as is, `ms`: milliseconds to seconds, `note`: note to Hz, `db`: dB to amplitude, `ratio`: semitones to a frequency ratio). `common` adds volume, pan and the two sends. Only continuous fields the engine gets belong here: not toggles, choices, or values Lua works out (gate, hold). A type without an entry has no LFO page.

```lua
[TYPE_ACID]=common{
  filter=note("filter"),acid_res=lin("res"),decay=ms("decay"),
},
```

### Shortcodes

**Where:** `Schema.shortcodes` in `lib/instrument_schema.lua`.

A letter plus a number in the pattern text sets fields for that note only. To give the new type its own meaning for a letter:

```lua
j={..., [TYPE_ACID]=function(x) return {{"acid_res",util.clamp(x,0,100)/100}} end},
```

The letters a–g are notes. A letter's `default` entry applies to types that don't have their own entry.

### Hex notes (percussion)

**Where:** `pattern:parse_tli` in `lib/pattern.lua`.

To write the pattern as hex numbers, as drum, oilcan and clip do, add the type to the `TYPE_DRUM or TYPE_OILCAN or TYPE_CLIP` check there. The check sets `is_hex`, which decides how the pattern text is read.

### Description

**Where:** `track:description()` in `lib/track.lua`.

This function adds type details, such as the synth name, to a track's one-line description.

### Preview

**Where:** `play_fn[...].preview`.

Only oilcan's "preview timbre" row on the Instrument screen calls this, so most types don't need it.

## Checklist

- [ ] `TYPE_...` number added (next free number, never reused)
- [ ] new fields in `Schema.fields`, with a prefix
- [ ] type in `Schema.types`, starting with `"volume"`, and added to `Schema.type_order`
- [ ] `self.play_fn[TYPE_...]` in `track.lua`, with the `held_notes` line if notes hold
- [ ] SynthDef with the `kill` and `vol` lines, the standard output lines, and the `gate_done` line
- [ ] engine command whose type string matches the Lua call
- [ ] voices started with `this.withLfo(...)` after `this.lfoTrig(id)`
- [ ] optional: `LIVE` entry, `Lfo.targets` entry, shortcodes, hex notes, description
- [ ] SYSTEM > RESTART on the norns, then make an instrument of the new type and play a pattern with it
