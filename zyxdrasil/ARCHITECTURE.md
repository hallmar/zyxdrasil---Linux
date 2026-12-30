# zyxdrasil architecture

A maintainer's map of how the script is built: what runs where, which module owns what, and
how a key press, a pattern line or a clock pulse becomes sound. It is not a user guide; that is
`FEATURES.md`. Adding an instrument type has its own guide in `ADDING_AN_INSTRUMENT_TYPE.md`.

Places in the code are named by file and function, not by line number, so they stay true as
the files change.

Contents

1. [The model in one page](#1-the-model-in-one-page)
2. [What runs where](#2-what-runs-where)
3. [Repository map](#3-repository-map)
4. [Core data model](#4-core-data-model)
5. [Startup](#5-startup)
6. [The clocks](#6-the-clocks)
7. [The sequencer: one pulse](#7-the-sequencer-one-pulse)
8. [Pattern text to events](#8-pattern-text-to-events)
9. [Instruments, the schema and value resolution](#9-instruments-the-schema-and-value-resolution)
10. [LFOs](#10-lfos)
11. [Play functions](#11-play-functions)
12. [The engine](#12-the-engine)
13. [Input routing](#13-input-routing)
14. [Screens](#14-screens)
15. [Params](#15-params)
16. [Persistence](#16-persistence)
17. [Samples](#17-samples)
18. [Recording and bounce](#18-recording-and-bounce)
19. [Helper programs and install](#19-helper-programs-and-install)
20. [Conventions and traps](#20-conventions-and-traps)
21. [Recipes](#21-recipes)
22. [Legacy and unused code](#22-legacy-and-unused-code)

---

## 1. The model in one page

zyxdrasil is a text tracker for norns. Four things make up a project:

| Thing | Count | Lives in | Owned by |
|---|---|---|---|
| Track | 8, fixed | `tracks[1..8]` | `lib/track.lua` |
| Slot grid | 8 tracks x 256 rows | `track_patterns[track][row]` = pattern number, 0 = empty | `lib/project.lua` |
| Pattern | up to 255 (01-FF), sparse | `patterns[n]` | `lib/pattern.lua` |
| Instrument | up to 255 (01-FF), sparse, made on demand | `instruments[n]` | `lib/instrument.lua` |

The relationships:

- A **slot** holds a pattern number. The same pattern can sit in many slots, on any track.
- A **pattern** holds text (in a `vterm` editor object), the number of the instrument it plays
  (0 = none: the track keeps what it has loaded), follow-action settings, an optional tempo
  and an optional MIDI program change.
- An **instrument** is a plain table: a type, its field values, 4 knob assignments, 4 LFOs and
  possibly a sample. Fields and types are described by the schema
  (`lib/instrument_schema.lua`).
- A **track** is the player. It has a column of slots, a play position, and a *live copy* of
  the instrument it last loaded (`track.v`, `track.v_type`). All sound is made from `track.v`,
  never from the instrument table directly.

Time is counted in **pulses**: 24 per beat, so 96 is one bar of 4/4. One clock coroutine
calls `track:emit()` on every track once per pulse. A parsed pattern is a table from pulse
number to the notes that start there, so `emit` is a table lookup, not a parse.

Sound comes from one SuperCollider engine (`lib/Engine_zyxdrasil.sc`). Lua sends it a note
command per note with every value the note needs, plus small "live" updates for values that
should move notes already sounding.

```mermaid
flowchart LR
  subgraph Project
    G["track_patterns[t][row]"] -->|pattern number| P["patterns[n]"]
    P -->|instrument number| I["instruments[n]"]
  end
  T["tracks[t]"] -->|reads its column| G
  I -->|"copied at pattern start"| V["track.v (live copy)"]
  T --- V
  V -->|"play_fn[type].note_on"| E["Engine_zyxdrasil"]
  S["instrument_schema"] -.->|"fields, defaults, shortcodes"| I
  S -.-> V
```

---

## 2. What runs where

Four kinds of process take part. Only the first is the script itself.

| Process | What it is | Talks to the script by |
|---|---|---|
| **matron** (Lua) | norns' Lua host. Runs `zyxdrasil.lua` and everything in `lib/*.lua`. Single-threaded, cooperative: clocks are coroutines. | — |
| **scsynth / sclang** | The engine, `Engine_zyxdrasil` (a `CroneEngine`), plus `MxSamplesZyx*.sc`. | Lua to engine: `engine.<command>(...)`. Engine to Lua: OSC to `127.0.0.1:10111`, received by `osc_received`. |
| **crone / softcut** | norns' own audio layer. Used for the record page (softcut voices 1 and 2), the monitor level, and level routing. | `softcut.*`, `audio.*` |
| **Helper programs** | `osccpu` (CPU load of scsynth), `oscconnect` (peer discovery, see section 22), `aubiogo` (onset detection, run per request), `audiowaveform` (waveform data and PNGs), `sox`, `zip`/`unzip`. | Started with `os.execute(... &)`; the Go helpers answer by OSC to port 10111. `sox` and `zip` signal with marker files that a tick function polls. |

OSC messages the script receives (`osc_received` in `zyxdrasil.lua`):

| Path | From | Meaning |
|---|---|---|
| `progress` | engine (`/position` SendReply) | a sample voice's position in seconds and its instrument: the sample screen's playhead |
| `audition` | engine | the file picker preview's position |
| `amplitude` | engine `mixer` synth, 10 times a second | level per track bus; only while the Mixer screen is shown (`engine.mixer(1)`) |
| `peak` | engine `sample_peak` | a file's peak, for normalize |
| `/aubiodone` | `aubiogo` | onsets found; args: request id (instrument number + 1000 x request number) and the result as JSON |
| `/progressbar` | `aubiogo` | progress while it works |
| `/osccpu` | `osccpu` | process name and CPU percent, every 3 s |

Hardware reaches the script through norns' device layers: a USB keyboard
(`keyboard.code`), the norns' own keys and encoders (`key`, `enc`), a monome grid
(`lib/ggrid.lua`), an arc (`lib/garc.lua`), MIDI ports (`midi_receive`, and
`lib/launchpad.lua` for a Launchpad Pro), and crow (`crow.output[...]`, `crow.ii.jf`).

---

## 3. Repository map

`zyxdrasil.lua` is the entry point. Every module is loaded there with `include`, into a
global whose name ends in `_` (the module table), and many keep their state in globals. Load
order matters where a module reads another's globals at load time; the order in
`zyxdrasil.lua` is the working one.

### Core

| File | Global | Role |
|---|---|---|
| `zyxdrasil.lua` | — | Entry point: `init`, `init2`, the clocks, `keyboard.code`, `enc`, `key`, `redraw`, `osc_received`, `midi_receive`, transport (`play`, `stop`, `stop_all`), global params (FX, mixer, MIDI, META), autosave bookkeeping, the message box. |
| `lib/track.lua` | `track_` | A track: slot playback state, `emit` (per pulse), `play_step`, the per-type `play_fn` table, the live copy `track.v`, live sends to the engine, knobs, punches, throws, "own" fields, LFO application, MIDI out queue, clips, beat repeat, follow actions, launch quantize. The largest and most central file. |
| `lib/pattern.lua` | `pattern_` | A pattern object: owns a vterm, instrument number, follow settings, tempo, MIDI program. `parse_tli` turns its text into `ptn.tli` and `ptn.track`. |
| `lib/tli.lua` | `tli_`, instance `tli` | The pattern-language parser ("TLI"): text to a list of timed note events. Pure Lua; runs outside norns (`lib/test.lua`). |
| `lib/parse_chain.lua` | `parse_chain` | Parses the `chain a*2 b` line of a pattern (phrase order, with `*` and `+`). |
| `lib/patternops.lua` | `patternops_` | Line rewrites for CTRL+B on the Pattern screen (euclid, to scale, ramp...) and `expand_repeats` (the `"` word), which runs before every parse. |
| `lib/vterm.lua` | `vterm_` | The text editor of a pattern: lines, cursor, marks, history (undo/redo), clipboard, the rewrite menu, drawing with the play cursor. Calls `on_save` (the pattern's `parse_tli`) on CTRL+S. |
| `lib/instrument_schema.lua` | `schema` | Single source of truth for instrument types: type numbers, `Schema.fields`, `Schema.types`, defaults, formatting, default knobs, shortcode maps, kit slots. |
| `lib/instrument.lua` | `instrument_`, `instruments`, `get_instrument` | The instruments table and everything done to one: create, set value/knob/LFO/type (and tell the tracks that have it loaded), copy/paste, clone, dumps/loads with upgrades of old saves, sample ownership, missing-sample search, oilcan kits. |
| `lib/lfo.lua` | `lfo_` | LFO and envelope definitions, which engine arg each field maps to per type (`Lfo.target`), the `m` shortcode, tempo following, and a Lua model of the shape for drawing and for MIDI CC LFOs. |
| `lib/scales.lua` | `scales_` | Scale tables for "to scale" (pattern rewrite). The track's own scale uses `musicutil.SCALES`. |
| `lib/look.lua` | `look` | Shared screen brightness roles and text-fitting helpers. |

### Screens (see section 14)

| File | Screen index | Screen |
|---|---|---|
| `lib/installer.lua` | 1 | Start screen: checks dependencies, runs `install.sh`, then calls `init2()`. |
| `lib/project.lua` | 2 | Project screen: the slot grid, queueing, row/area editing with undo, row and track names, merge placing. Also defines `track_patterns`, `queue_marks`, launch-quantize and swing tables. |
| `lib/tracker.lua` | 3 | Pattern screen: shows the selected slot's vterm, or its sample (TAB), or MIDI import (CTRL+O). A thin router. |
| `lib/mixer.lua` | 4 | Mixer: 8 strips plus in and out, meters. |
| `lib/clade.lua` | 5 | Instrument screen. Modes: `fields`, `sample`, `files`, `kits`, `lfo`, `record`, and the library list. |
| `lib/trackview.lua` | 6 | Track screen: the per-track params. |
| `lib/patternview.lua` | 7 | Pattern settings: follow actions, tempo, MIDI program. |
| `lib/fxview.lua` | 8 | FX screen (reverb, delay, flanger). A generic "rows of params" screen. |
| `lib/projectmenu.lua` | 9 | Project settings: save, load, bundles, merge, template, clean up, playback settings. |
| `lib/audiopages.lua` | 10, 11 | AUDIO IN and AUDIO OUT: `fxview` with other rows. |
| `lib/uses.lua` | 12 | "Where is it used" list for a pattern or an instrument. |
| `lib/help.lua` | overlay | Help page drawn over any screen that has `help_rows()`. |
| `lib/lfopage.lua` | inside 5 | The LFO page of the Instrument screen. |
| `lib/kitlist.lua` | inside 5 | Oilcan kit list. |
| `lib/instlib.lua` | inside 5 | Instrument library (save/load single instruments). |
| `lib/recorder.lua` | inside 5 | Record page (softcut, or one track's bus in the engine). One shared instance, `recorder`. |
| `lib/sample.lua` | inside 3 and 5 | A sample object: file, cursors/markers, waveform view, `play(d)` (the engine calls for drum, melodic and clip). |
| `lib/viewselect.lua` | inside 5 | File picker with preview and waveform; one shared instance (`get_file_picker`). |
| `lib/midiimport.lua` | inside 3 | MIDI import page. |

### Controllers

| File | Role |
|---|---|
| `lib/ggrid.lua` | monome grid 16x8: slot launching, mute, solo, stop, retrig hold, beat repeat, throws, knob/mixer/note pages. Instance `g_`. |
| `lib/launchpad.lua` | Launchpad Pro (mk1) in Programmer layout, doing what the grid does on 8x8. Finds its own port by name. |
| `lib/garc.lua` | arc: rings 1-4 are the selected track's knobs. Instance `a_`. |
| `lib/midilearn.lua` | CTRL+SHIFT+M: maps the next CC to the row under the cursor, as a norns `pmap` entry. |
| `lib/midifb.lua` | MIDI feedback: sends mapped knob values back to the controller. |

### Persistence and file tools

| File | Role |
|---|---|
| `lib/projectfile.lua` | Project folder format, atomic save, load, recovery copy (autosave), template, recent list, `data_dump`/`data_apply` (shared with PSETs). |
| `lib/bundle.lua` | A project zipped with its samples; background zip/unzip. |
| `lib/merge.lua` | Merge another project or a zxcvbn PSET into the open one. |
| `lib/bounce.lua` | Bounce a slot to a clip (audio) or a `.mid` file. |
| `lib/midifile.lua` | Reads `.mid` files and writes pattern text. Pure Lua. |
| `lib/instundo.lua` | Undo steps per instrument. |
| `lib/lap.lua` | Lap timer of the Project screen. |

### Engine and binaries

| Path | Role |
|---|---|
| `lib/Engine_zyxdrasil.sc` | The engine: all SynthDefs, buses, commands. |
| `lib/MxSamplesZyx.sc`, `lib/MxSamplesZyxInstrument.sc` | mx.samples player classes the engine instantiates (`mx`). |
| `lib/cjson.so` | Lua cjson, loaded as the global `json` (`package.cpath` is extended at the top of `zyxdrasil.lua`). |
| `lib/aubiogo/`, `lib/osccpu/`, `lib/oscconnect/` | Go helpers, source and norns binaries. |
| `lib/aubio/`, `lib/audiowaveform` | Prebuilt aubio (`aubioonset`, `libaubio.so`) and audiowaveform. |
| `lib/install.sh`, `lib/Makefile` | What the start screen's K3 runs; how the binaries are built. |
| `lib/oilcan_presets/` | Default `.oilkit` files, copied to `data/zyxdrasil/oilcan/` on first run. |

---

## 4. Core data model

### Globals worth knowing

The script is written in the norns style: state lives in globals. These are the ones other
modules reach for.

| Global | Set in | Meaning |
|---|---|---|
| `tracks` | `init2` | the 8 track objects |
| `track_patterns` | `Project:init` | `[track][row]` = pattern number, 0 = empty; rows 1-256 |
| `patterns` | `init2`, `Projectfile.data_apply` | sparse, keyed by pattern number |
| `instruments` | `lib/instrument.lua` | sparse, keyed by instrument number; use `get_instrument(n)` to create on demand |
| `TP_x`, `TP_y` | Project screen, `track` param | the selected track and row; almost every screen reads these to know what to show |
| `screens`, `screen_ind` | `init` | the screen objects and the one shown; change with `goto_screen(n)` |
| `transport_pulse` | sequencer clock | pulses since play started; the shared grid launch quantize uses |
| `queue_marks` | Project screen | track -> marked row (SPACE), launched together with CTRL+SPACE |
| `recorder` | `init` | the one record page object |
| `file_picker` | `get_file_picker` | the one file picker |
| `shown_sample`, `shown_clip` | `redraw` / sample screens | which sample is on screen, so the engine's playhead reports and the listen loop can be matched or stopped |
| `debounce_fn` | anywhere | `key -> {ticks, fn}`: run `fn` after that many redraw ticks (1/15 s); the latest call wins |
| `ctrl_on`, `shift_on`, `alt_on`, `meta_on` | `keyboard.code` | modifier state |
| `zyx_ready` | `init2` | false until params were banged; actions that must not fire at startup check it |
| `DEBUG`, `dprint` | `zyxdrasil.lua` | debug log switch (the `debug_log` param also tells the engine) |
| `midi_device`, `midi_device_list` | `add_midi_devs` | entry 1 is "none", entry k+1 is norns MIDI slot k |
| `solo_track`, `mixer_came_from`, `show_follow_summary`, `pattern_tempo_set` | various | small pieces of shared UI or per-pulse state |

Constants are globals too: `TYPE_*` (schema), `STATE_VTERM`, `FOLLOW_ACTIONS`,
`LAUNCH_QUANT_OPTIONS`/`LAUNCH_QUANT_PULSES`, `SWING_OPTIONS`/`SWING_STEPS`,
`BEAT_REPEAT_*`, `KNOB_COUNT`, `OWN_FIELDS`, `PAGE_ROWS`, `INSTRUMENT_MAX`, `ANNAD_SLOTS`,
`OILCAN_NUM_TIMBERS`, `MIDI_SLOTS`.

### A track (`lib/track.lua`, `track:init`)

Playback state:

| Field | Meaning |
|---|---|
| `CurrentPtn` | the row playing now, or nil |
| `PtnStart` | the row the current run started from |
| `queuedRow` | the row waiting to launch; 0 or an empty row means "stop at the launch point" |
| `PlayIndex` | pulses played of the current pattern (1-based after the increment in `emit`) |
| `play_count` | times the current pattern has played, for a follow action's "after" |
| `round`, `round_row` | which round of its pattern the track is on, for `q50!2` |
| `swing_wait` | steps held back by swing, with pulses left |
| `br` | beat repeat state while one is held |
| `pc_row`, `tempo_row`, `clip_row` | the row whose program change / tempo / clip start was last applied, so they fire once per arrival, not on each loop |

Sound state:

| Field | Meaning |
|---|---|
| `loaded_inst` | number of the instrument last applied, 0 = none |
| `v_type`, `v` | the live copy: type and a full field -> value table |
| `over` | the current note's shortcode values (field -> value), set by `begin_note`, cleared by `end_note` |
| `locked` | comma list of engine args the current note's shortcodes fixed, sent with the note |
| `knob_touched[k]` | knob k was moved since the instrument loaded: its value wins over the instrument's |
| `punches`, `throws` | held momentary overrides, by source |
| `live_sent`, `live_time`, `live_pending` | per engine arg: last value sent, when, and the newest value waiting for the rate cap |
| `lfo_slot_of`, `lfo_sent`, `lfo_over` | field -> LFO number, last settings sent, the last note's `m` overrides |
| `held_notes`, `held_slices`, `midi_notes` | what still sounds, so it can be released |
| `midi_queue`, `cc_sent`, `cc_lfo` | MIDI out timing queue and CC row state |
| `clip_on`, `clip_pending`, `ext_input`, `jf_on` | clip loop, external input and Just Friends state |
| `play_fn` | type -> `{note_on=function(d,mods), note_off=...}` |

A track saves almost nothing itself (`track:dumps` holds only the legacy `lseq` data). Its
settings are norns params (`<id>db`, `<id>mute`, ...), saved with the project's params.

### A pattern (`lib/pattern.lua`)

| Field | Meaning |
|---|---|
| `id` | pattern number |
| `states[STATE_VTERM]` | the vterm holding its text |
| `instrument` | instrument number, 0 = none |
| `follow` | `{a, a_row, b, b_row, chance, after}` |
| `midi_pc` | `{program, msb, lsb}` |
| `tempo` | BPM to set when it starts, 0 = off |
| `tli` | the parse result (see section 8); `tli.pulses` is its length |
| `track` | pulse -> list of events starting there (built from `tli.track`) |
| `play_percent` | progress, for drawing |

`pattern:track_id()` answers "which track is this pattern on right now": the selected track
if it holds it, else the first track that does, else 1. A pattern has no track of its own.

### An instrument (`lib/instrument.lua`)

```lua
{ id=n, name="", type=TYPE_MXSYNTHS,
  values={field=value,...},   -- only what differs or was set; read through Instrument.value / full_values
  knobs={ {field=,min=,max=,punch=}, x4 },
  lfos={ {target=,shape=,rate=,amount=,dir=,mode=,kind=,atk=,hld=,dec=,sus=,rel=}, x4 },
  sample={file=path,state=json}, sample_obj=<Sample>,   -- drum, melodic, clip
  dirty=false }
```

`Instrument.full_values(inst)` gives schema defaults for the type with the instrument's
values on top; that is what a track copies into `track.v`.

---

## 5. Startup

`init()` is short on purpose: it must work before dependencies are installed.

1. `init()`
   - creates `recorder` and the 12 screens;
   - starts three clocks: autosave (5 s), MIDI CC LFOs (50 Hz), and the housekeeping/redraw
     loop (15 Hz);
   - calls `screens[1]:check_install()`.
2. `Installer:check_install()` runs `is_installed()` (audiowaveform, libavcodec/libavformat,
   `aubioonset`, the Go helpers). If all are there it waits 1.1 s and calls `init2()`. If
   not, it shows "press K3 to install"; K3 runs `lib/install.sh`, then checks again.
3. `init2()` does the real setup, in this order:
   1. modifier state, `screen_ind=2`, `osc.event=osc_received`;
   2. data folders (`meta`, `projects`, `bundles`, `midi`, `dats`, `cursors`, `pngs`);
   3. starts `oscconnect` and `osccpu`; picks the `audiowaveform` binary; lists mx.samples sets;
   4. adds the global params (play, launch quantize, swing, autosave, MIDI feedback, lap
      timer, metronome, debug) and the param groups (`params_meta`, `add_midi_devs`,
      `params_midi`, `params_audioin`, grid, launchpad, sidechain/AUDIO OUT, reverb, flanger,
      throws, DJ filter, delay/EQ/limiter, kick, mixer);
   5. creates the 8 tracks (each adds its `TRACK n` param group);
   6. `params_action()` (PSET write/read hooks), the name/id lookups, `params:bang()`,
      `monitor_hold(true)`, `zyx_ready=true`;
   7. loads the last project if "load last project at start" is on (else, for old setups,
      the last PSET); marks the state as saved;
   8. starts the **sequencer clock** (section 6);
   9. pitch polls (created, stopped), softcut levels, grid, arc, Launchpad, oilcan presets.

`cleanup()` restores the Launchpad's layout, flushes queued MIDI, gives the norns monitor
back, and kills the two long-running helpers.

```mermaid
flowchart TD
  A["init()"] --> B["screens + recorder"]
  B --> C["3 clocks: autosave 5 s, CC LFO 50 Hz, redraw 15 Hz"]
  C --> D{"is_installed()?"}
  D -- no --> E["K3: install.sh"] --> D
  D -- yes --> F["init2()"]
  F --> G["folders, helpers, params, 8 tracks"]
  G --> H["params:bang(), zyx_ready"]
  H --> I["load last project"]
  I --> J["sequencer clock: sync 1/24"]
  J --> K["grid, arc, Launchpad"]
```

---

## 6. The clocks

Everything periodic is a `clock.run` coroutine. They never run at the same time: a long
blocking call in one (a synchronous `os.execute`, a big JSON write) holds all of them,
including the sequencer. That is why saves are avoided while playing and slow tools run in
the background.

| Clock | Period | Does |
|---|---|---|
| Sequencer | `clock.sync(1/24)`: 24 per beat, tempo-following (internal, MIDI, Link) | `track:emit()` for tracks 1-8 in order, `recorder:pulse()`, `bounce_.pulse()`, `transport_pulse+1` while playing. Clears `pattern_tempo_set` first. |
| Housekeeping and redraw | 1/15 s | `debounce_params()`, `refresh_midi_names()`, `lfo_.check_tempo()`, `track:flush_live()` for each track, `recorder:tick()`, `midifb_.tick()`, `bundle_.tick()`, `lap_.tick()`, then `redraw()` |
| MIDI CC LFOs | 0.02 s | `track:cc_tick()` for each track (LFOs on a MIDI instrument's CC rows run in Lua) |
| Autosave | 5 s | `autosave_tick()`: writes the recovery copy when stopped, idle for 3 s and at most every 30 s |

One-shot coroutines are used for the count-in, the install, and the "unsaved work found"
message.

---

## 7. The sequencer: one pulse

`track:emit()` in `lib/track.lua` is the heart of playback. For each track, each pulse:

1. **MIDI note-offs.** Every entry in `midi_notes` counts down one pulse; at 0 its note-off
   goes out through `midi_out`.
2. **Launch.** If playing and `queuedRow` is set and `launch_due()` says this pulse is a
   boundary (`transport_pulse % LAUNCH_QUANT_PULSES[mode] == 0`), `launch_queued()` makes the
   queued row current. With launch quantize "pattern end" and a pattern playing, the launch
   is left to step 6 instead.
3. **Idle exit.** Not playing, or no current pattern: stop the clip, reset `PlayIndex` and
   swing/beat-repeat state, return.
4. **Swing.** Steps in `swing_wait` whose wait ran out are played now.
5. **Advance.** `PlayIndex+1`; `i=(PlayIndex-1) % n + 1` where `n=ptn:pulses(self)`.
   At `i==1` (pattern start): reset note placement, tell the recorder and the bounce
   (`pattern_edge`), count the round, then `pattern_start(ptn)` unless a beat repeat is held.
   `pattern_start` applies the pattern's tempo, loads its instrument into `track.v`
   (`apply_instrument`), sends a MIDI program change, and arms a clip start.
6. **Pattern end.** At `PlayIndex>=n`: reset, then either launch the queued row ("pattern
   end" mode), or repeat while a queued row waits for its boundary, or ask
   `follow_target(ptn,row)` for the next row (nil stops the track).
7. **Pick the step.** Normally `ptn.track[i]`. With a beat repeat held, the step comes from
   the repeated slice instead while the pattern runs on silently.
8. **Play.** `play_step(t, ptn, rep, round)`, now or after `swing_delay(at)` pulses; then
   `clip_launch()`.

`track:play_step` handles each note of the step:

1. Builds `mods` (letter -> value) from the note's shortcodes. `tli.numdashcomr` resolves
   lists and random ranges at this point, so a random value differs each time. Special forms:
   `m...` (LFO, a list), `j<cc>!<value>` on MIDI (CC list), `q<chance>!<every>` (rounds).
2. `note_to_emit = note_in_scale(d.m + transpose)`; a muted track returns here.
3. Rolls probability (`q`, else the track's probability param), and the round condition.
4. `begin_note(mods)`: turns shortcodes into `self.over` through `schema.shortcode`, works
   out `self.locked`, applies `m` to the LFOs, picks the note's stereo place.
5. `pcall(play_fn[v_type].note_on, d, mods)`, then `end_note()`.

Follow actions (`track:follow_target`) work on an **island**: the run of filled slots around
the current row in that track's column (`track:island`). `next` wraps to the island's first
row; `prev`, `first`, `last`, `again`, `any`, `other`, `jump` (to a row) and `stop` are the
others. Action A is taken with `chance` percent, else B, after the pattern has played
`after` times.

Queueing (`track:playPtn(row)`) decides between "start now" (transport stopped, or track idle
with quantize "none"), "queue for the boundary" and "queue a stop" (empty slot).

```mermaid
flowchart TD
  P["pulse (1/24 beat)"] --> A["MIDI note-offs due"]
  A --> B{"queued row and launch boundary?"}
  B -- yes --> C["launch_queued()"]
  B -- no --> D
  C --> D{"playing a pattern?"}
  D -- no --> X["clip_stop, reset, return"]
  D -- yes --> E["play swing-delayed steps that are due"]
  E --> F["PlayIndex+1, i = position in pattern"]
  F --> G{"i == 1?"}
  G -- yes --> H["pattern_start: tempo, instrument to track.v, program change, clip"]
  G -- no --> I
  H --> I{"PlayIndex >= length?"}
  I -- yes --> J["launch queued row, or follow_target()"]
  I -- no --> K
  J --> K["step = ptn.track[i] (or the beat-repeat slice)"]
  K --> L{"swing delay?"}
  L -- yes --> M["swing_wait"]
  L -- no --> N["play_step: shortcodes, scale, mute, probability"]
  N --> O["begin_note, play_fn.note_on, end_note"]
```

---

## 8. Pattern text to events

The path from typing to something the sequencer can read:

1. **Edit.** Keys reach `VTerm:keyboard` through `Tracker` -> `track` -> `pattern`. The vterm
   holds `lines`, a cursor, marks and a history.
2. **Save (CTRL+S).** `VTerm:save()` calls `on_save`, which is `pattern:parse_tli()`. If the
   parse fails the text stays unsaved in the history and the old parse keeps playing.
3. **Repeats.** `patternops_.expand_repeats(text)` writes each `"` out as the note before it.
   The words keep their positions so the play cursor still finds them.
4. **Hex or notes.** `pattern:parse_tli` passes `use_hex=true` for drum, oilcan, clip and kit
   (annad/bilun with kit on) instruments: their steps are hex digits, not note names. This
   is why assigning an instrument re-parses (`pattern:set_instrument`), and why instruments
   load before patterns in `data_apply`.
5. **Parse.** `tli:parse_tli(text, use_hex)` (wrapped in `pcall`; errors come back as a
   string and are shown in the message box):
   - splits lines; `#` lines are comments;
   - `phrase <name>` starts a named phrase, `chain ...` gives the phrase order
     (`parse_chain`); with neither, the whole text is phrase `a`;
   - a two-word line before any phrase is **meta** (`name value`): `pattern:parse_tli` sets
     the matching param (track param by name or id, or a global param);
   - a `p<pulses>` line or word sets the pulses per line (default 96; `m h q s e` stand for
     96 48 24 12 6, and expressions are evaluated);
   - `parse_positions` + `recurse_line` divide each line's pulses among its elements
     (brackets subdivide; `-` holds the element before; `.` is a rest);
   - `to_midi` / `hex_to_midi` turn an element into notes: note names, chords
     (`chord_to_midi`), digits;
   - `r<shape>` on an element expands it into an arpeggio (`get_arp`);
   - phrases are laid end to end in chain order.
6. **Index.** The result is `ptn.tli = {track=events, pulses=N, meta=..., phrases=...}`.
   `pattern:parse_tli` then builds `ptn.track[start] = {event,...}` for the per-pulse lookup.

An event:

```lua
{ start=<pulse, 1-based>, duration=<pulses>, m=<MIDI note or hex index>,
  mods={ {letter,value}, ... },   -- shortcodes, still unresolved (ranges, lists)
  line=<text line>, idx=<element on that line> }   -- for the play cursor
```

`TLI:parse_pattern` caches by text + hex flag + default pulses, so re-parsing unchanged
phrases is cheap. `tli:reset()` (on play) only resets the list iterators of
`numdashcom`.

`ptn:pulses(track)` is the length to play: the parsed length, except that an empty pattern
on a clip track is as long as the clip's loop.

---

## 9. Instruments, the schema and value resolution

### The schema

`lib/instrument_schema.lua` describes every instrument type as data:

- `Schema.fields[name]`: `label`, `min`, `max`, `step`, `default` (value or function), `exp`,
  `fmt`, `kind` (`num`, `option`, `toggle`). Field names are shared across types.
- `Schema.types[TYPE_X]`: `name`, the ordered `fields` list (the Instrument screen's rows),
  default `knobs`, and flags (`sample`, `timbres`, `slots`/`kit`).
- `Schema.type_order`: the order types are offered in.
- `Schema.shortcodes[letter]`: per type (or `default`), a function from the shortcode's
  number to a list of `{field, value}`.

The Instrument screen, saving, loading, knobs, MIDI mapping labels and the help page are all
generated from this. A new field or type needs no change in those places.

Type numbers are stored in saved instruments, so they are never renumbered. Several numbers
were reused on purpose for a replacement type (`TYPE_SYNK` = the old infinite pad's number,
`TYPE_ANNAD` = mx.samples', einradda/trom/thrir = dx7/tonic/wsyn) so old projects load as
the replacement; `Instrument.loads` holds the upgrade steps (`dj_upgrade`, `level_upgrade`,
jf -> crow).

### Where a value comes from

When a play function asks for a field (`track:val(field)`), the answer is the first of these
that exists. Each layer has a different lifetime.

| # | Layer | Stored in | Lifetime | Set by |
|---|---|---|---|---|
| 1 | Note shortcode | `track.over[field]` | this note only | `begin_note` from the note's `mods` |
| 2 | Throw / punch | `track.throws`, `track.punches` (applied over the value) | while held | grid THROW, K2/K3, ALT+SHIFT keys, `punch` params |
| 3 | Live copy | `track.v[field]` | until the next pattern start rebuilds it | see below |
| 4 | Schema default | `Schema.fields[field].default` | — | — |

`track.v` itself is rebuilt by `apply_instrument(inst)` at each pattern start, in this order:

1. `Instrument.full_values(inst)`: schema defaults with the instrument's values on top;
2. knobs that were touched since the instrument loaded (`apply_knob`);
3. the track's "own" fields (`apply_own`): five track params (sends, pan, hold) that, when
   not set to "inst", stand in for the instrument's value;
4. held punches (`apply_punches`).

Then it applies the LFOs, updates an external input, pushes every live field to the engine,
sends MIDI CC rows, and makes sure a sample is loaded.

Between pattern starts, `track.v` changes through `track:set(field,value)`: from a knob
(`knob_moved`), or from the Instrument screen. `Instrument.set_value` writes the instrument
and calls `track:instrument_edited(field)` on every track that has it loaded; a touched knob
or an "own" value on that field keeps control.

### Live fields

Most fields are read once, when a note starts. A **live** field also moves notes that are
already sounding. The `LIVE` table at the top of `lib/track.lua` maps, per type, each live
field to the engine args it sets (with unit conversion). The chain:

```
track:set / param action
  -> track:push_live(field)      -- also keeps reverb/flanger on-off in step
  -> track:push_args(field)      -- an LFO on the field? send its new centre instead
  -> track:send_live(arg, v)     -- skip if unchanged; at most one send per arg per 20 ms (LIVE_GAP)
  -> engine.track_set(track, arg, v)     or engine.lfo_center(track, lfo, ...)
```

Values that arrive inside the 20 ms window wait in `live_pending`; `flush_live` (15 times a
second) sends the newest.

In the engine, `track_set` stores the value per track (`live`) and sets it on every sounding
voice of that track, except voices whose note **locked** that arg. A note's shortcodes lock
the args they set (`track.locked`, sent as the last argument of each note command), so a
filter sweep on the track does not undo a per-note filter value.

### Knobs, punches, throws

- **Knobs**: 4 params per track (`<id>knob1..4`, 0-1), not saved with the project. Each
  instrument says which field a knob moves and over what range (`inst.knobs`). Sources:
  MIDI map, arc, grid KNOB page, Mixer knob pages.
- **Punch**: while held, a knob's field jumps to the instrument's punch value.
- **Throw**: while held, a track's delay or reverb send opens to the throw level
  (`delay_throw`, `reverb_throw` params). Reference-counted by source so two holders don't
  cut each other off.

---

## 10. LFOs

Each instrument has 4 LFOs (or envelopes: AD, AHD, ADSR). They run **in the engine**, 4 per
track, each writing to a control bus that the track's voices map onto one of their args.

- `lfo_.target(type, field)` says whether a field can be moved for that type, which engine
  arg it is, and how the field's value converts (`conv`: as is, note -> Hz, dB -> amplitude,
  semitones -> ratio; then `mul`).
- `track:apply_lfos(inst)` (at pattern start and when an LFO is edited) sends
  `engine.lfo_set` for each of the 4, only when its settings changed. One LFO per field.
- The LFO swings around a **centre**: the field's live value. A knob or edit on a modulated
  field sends `engine.lfo_center` instead of `track_set` (`push_args`).
- New voices get the bus mapped onto the arg at creation (`withLfo` in the engine), unless
  the note locked that arg.
- Rate is in pulses per cycle and follows the tempo: `lfo_.check_tempo()` (15 Hz) sends
  `engine.lfo_tempo` when the tempo changes. Transport start sends `lfo_reset`.
- The `m` shortcode overrides an LFO's rate/shape/amount until the next note
  (`track:lfo_shortcodes`).
- ADSR envelopes need each note's length: `play_step` sends `engine.lfo_len` before the note.
- **MIDI instruments** have no engine voice, so LFOs on their CC rows run in Lua:
  `track:cc_tick()` at 50 Hz evaluates `lfo_.level` and sends CCs.
- `lfo_.level` is also the model the LFO page draws from; the engine and Lua shapes must
  stay alike.

---

## 11. Play functions

`track.play_fn[type].note_on(d, mods)` is where a note leaves Lua. `d` is the event (with
`note_to_emit` and `duration_scaled` in seconds); values are read with the local helpers `V`
(field) and `S` (kit slot). Each sends one engine command carrying every value of the note,
ending with `self.locked`.

| Type | Engine command | Notes |
|---|---|---|
| mx.synths | `mx_synths` | 14 SynthDefs chosen by the `mx_synths` field; held, released by `note_off` |
| einradda | `einradda_note_on` | mono-style subtractive synth |
| thrir | `thrir_note_on` | 303-style; looks ahead for slides (`thrir_slide_gap`) |
| zassersby | `passersby_note_on` | `passersby_asr` or `passersby_lpg` SynthDef |
| synk | `synk_note_on` | 16 oscillator models (`synk1..16`) |
| hringir | `hringir_note_on` | struck resonator |
| annad | `annad_note_on` | six-oscillator drum; single or a kit of 8 slots |
| bilun | `bilun_note_on` | glitch percussion; single or kit |
| trom | `trom_note_on` | Syncussion-style drum channel |
| oilcan | `oilcan_note_on` | 7 timbres per instrument; the step's digit picks one |
| drum | `slice_on` / `slice_off` via `Sample:play` | slices of a sample; optional layered `kick` |
| melodic | `melodic_on` / `melodic_off` via `Sample:play` | sample, wavetable or granular |
| clip | `clip_on` / `clip_off` / `clip_loop` via `track:clip_start` | a loop started at slot launch (`clip_launch`), not per note |
| midi | `track:midi_out` | notes, CCs, program change; optional external audio input (`ext_on`/`ext_off`) |
| crow | `crow.output[...]`, or `crow.ii.jf` | CV/gate pairs, or Just Friends |

MIDI goes through `track:midi_out`, which can delay messages by the instrument's "timing"
in order (one queue per track). Note-offs for MIDI are counted in pulses in `emit`.

Notes played by hand (grid note page, Launchpad, MIDI in) use `track:live_on(note, vel)` /
`live_off`, which go through the same `begin_note` / `play_fn` path after `live_prepare()`
has loaded the highlighted slot's instrument on a stopped track.

---

## 12. The engine

`lib/Engine_zyxdrasil.sc`: one `CroneEngine` class. `alloc` builds everything; `free` tears
it down.

### State

| Variable | Holds |
|---|---|
| `buses` | named audio buses |
| `syns` | long-lived synths by name (`main`, `reverb`, `flanger`, `mixer`, `audioInL/R`), and the current mono voice per track id |
| `nons` | "notes on": `<track><note>` -> synth, for `note_off` |
| `voices` | track id -> list of sounding voices, oldest first (max 10 per track: the oldest fades out in 20 ms) |
| `locks` | voice -> set of args its note locked |
| `live` | track id -> the last live value per arg (so retrig hits and new voices can pick them up) |
| `bufs` | sample buffers by path, plus `tape`, `rectrack`, bilun's tables |
| `lfoGroup`, `lfoGroups`, `lfoSyn`, `lfoBus`, `lfoArg`, `lfoLast` | the 8 x 4 LFO synths and control buses |
| `mx` | the mx.samples player |
| `mxMakeup`, `synkMakeup`, `levelMakeup` | loudness makeup per voice type (see section 20) |

### Buses and signal flow

Every voice SynthDef ends with the same set of outputs:

| Output arg | Bus | Carries |
|---|---|---|
| `outtrack` | `bus<track>` | the voice at track volume: metering and single-track recording only, never heard |
| `out` | `busCompressible` | dry signal if the instrument is "compressible" (ducked by the sidechain) |
| `outnsc` | `busNotCompressible` | dry signal if it is not |
| `outsc` | `busCompressing` | the sidechain key, if "compressing" (not heard itself) |
| `outreverb` | `busReverb` | `sendreverb` share. The reverb send is wet/dry: the dry outputs are scaled by `1 - sendreverb` |
| `outdelay` | `busDelay` | `senddelay` share (added, not crossfaded) |
| `outflanger` | `busFlanger` | `sendflanger` share |

The effects and the mix:

- **Reverb** (`reverb1`, or the silent `reverb0` when off): reads `busReverb`, writes to
  `busCompressible`. `reverbOn` swaps the synth; it runs only while something sends to it
  (`check_reverb` in Lua).
- **Flanger / chorus / ensemble**: reads `busFlanger`, writes to `busNotCompressible`.
  Paused while nothing sends (`check_flanger`).
- **main**: `busCompressible` through a `Compander` keyed by `busCompressing`, plus
  `busNotCompressible`, plus the tape delay (fed from `busDelay`, with feedback, ping-pong,
  pitch, wow, saturation, tone), then low shelf, tape-slow, mono bass below 200 Hz,
  3-band EQ, DJ filter, limiter, to output 0.
- **Audio in** (`defAudioIn` x2) and a MIDI instrument's external input (`extIn1/2`) feed
  the same buses as a voice.
- **mixer**: reads `bus1..bus10`, replies `/amplitude` 10 times a second. Created and freed
  by `engine.mixer(1/0)`.
- **rectrack**: records one track bus into a buffer (record page "track" source, bounce).

Node order is what makes this work without a block of latency:
`LFO group (head) -> voices, audio in (added before reverb) -> reverb -> flanger -> main`.

```mermaid
flowchart LR
  V["voices (per note)"] --> BC["busCompressible"]
  V --> BN["busNotCompressible"]
  V --> BS["busCompressing (key)"]
  V --> BR["busReverb"]
  V --> BD["busDelay"]
  V --> BF["busFlanger"]
  V --> BT["bus1..8 (meter, record)"]
  BR --> RV["reverb"] --> BC
  BF --> FL["flanger"] --> BN
  BC --> CMP["Compander"]
  BS -.key.-> CMP
  CMP --> SUM["sum"]
  BN --> SUM
  BD --> DLY["tape delay"] --> SUM
  SUM --> EQ["shelf, mono bass, EQ"] --> DJ["DJ filter"] --> LIM["limiter"] --> OUT["out"]
```

### Commands

Grouped by purpose. The format string in `addCommand` must match the number and types of
arguments Lua sends, exactly.

| Group | Commands |
|---|---|
| Notes | `mx_synths`, `einradda_note_on`, `thrir_note_on`, `passersby_note_on`, `synk_note_on`, `hringir_note_on`, `annad_note_on`, `bilun_note_on`, `trom_note_on`, `oilcan_note_on`, `kick`, `note_on` (mx.samples path), `mx`, `note_off` |
| Samples | `load_buffer`, `slice_on`, `slice_off`, `melodic_on`, `melodic_off`, `clip_on`, `clip_off`, `clip_loop`, `sample_peak`, `audition_on`, `audition_off` |
| Live values | `track_set` (track, arg, value), `main_set`, `audionin_set`, `reverb_set`, `flanger_set` |
| LFOs | `lfo_set`, `lfo_center`, `lfo_tempo`, `lfo_reset`, `lfo_len`, `lfo_trig` |
| Effects on/off | `reverb`, `flanger` |
| External input | `ext_on`, `ext_off` |
| Recording, metering | `rec_track_start`, `rec_track_gain`, `rec_track_stop`, `mixer`, `metro_click` |
| Other | `stop_all`, `debug` |

A note command typically: builds its args, starts a synth before the reverb node with
`withLfo` applied, registers it with `addVoice(id, syn, locked)` and in `nons`, handles mono
release (fading the previous voice), and, for retrigs, runs a `Routine` that restarts the
voice with `withLive` so later hits pick up the current live values.

---

## 13. Input routing

### Keyboard

The keyboard is read as physical keys with US ANSI names (`keyboard.code`); the script does
not use norns' layout setting. All keys go through `keyboard.code(k, v)` in `zyxdrasil.lua`
(`v`: 1 down, 2 repeat, 0 up), a chain where the first match returns:

1. `autosave_touch()` on key down.
2. Modifier keys update `ctrl_on` / `shift_on` / `alt_on` / `meta_on` and return.
3. META+digit (legacy: remote norns keyboard).
4. FX throws: ALT+SHIFT with `1-8` (reverb) or `Q-I` (delay), held; release tracked by key.
5. ALT+digit: mute groups.
6. The key name gets its prefixes: `ALT+CTRL+SHIFT+<KEY>` (built as SHIFT, then CTRL, then
   ALT in front).
7. Help page: if open it takes the key first; `CTRL+H` opens it.
8. An active bounce (its menu, or ESC).
9. `CTRL+SHIFT+M` MIDI learn; ESC cancels a pending learn.
10. `CTRL+<digit>`: select track.
11. Global navigation and transport: `CTRL+K` (Project / FX), `CTRL+S` on the Project screen
    (quick save), `CTRL+U` (Project settings), `CTRL+I` (Instrument / LFO page), `CTRL+J`
    (Track), `CTRL+P` (Pattern / Pattern settings), `CTRL+F` (uses), `CTRL+SPACE`,
    `CTRL+SHIFT+SPACE` (queue), `CTRL+ENTER` (play/stop), `CTRL+SHIFT+ENTER` (stop all),
    `CTRL+L` (Mixer / AUDIO OUT), and the Mixer's ESC/ENTER.
12. Everything else: `screens[screen_ind]:keyboard(k, v)`.

Screens that contain other pages route further. The Pattern screen is the deepest:
`Tracker:keyboard` -> `tracks[TP_x]:keyboard` -> `pattern:keyboard` -> `VTerm:keyboard`.

`goto_screen(n)` is the only way to change screens. It cancels MIDI learn, turns the mixer
metering on or off, resets the help page, and lets the screen being left clean up (naming,
throws, placing, retrig hold).

### norns keys and encoders

`enc(k,d)` and `key(k,z)`: the help page and the bounce menu take them first; otherwise
`autosave_touch()` and `screens[screen_ind]:enc/key`.

### Grid, Launchpad, arc

Each is a self-contained module with its own redraw clock and key handler. They act on the
same state as the screens (`tracks[i]:playPtn`, `queue_marks`, `params:set`,
`track:beat_repeat`, `track:throw`, `track:punch`, `track:live_on`), so a mark made on the
grid launches from the keyboard and the other way round. The grid shows the 6 rows the
Project screen shows (`Project.view_shift`, `Project.grid_select`, `Project.grid_scroll`).

### MIDI in

`add_midi_devs()` connects all 16 norns MIDI slots and points each at `midi_receive(k, data)`:

- the Launchpad's slot is skipped (its module hears it);
- CC: `midilearn_.heard` and `midifb_.heard`; the actual param change is norns' own `pmap`;
- start/continue/stop from the "start stop receive" device: `play(1)` / `stop(1)` (the `1`
  stops it echoing transport back out);
- note on/off from the "note receive" device: channel = track (clamped 1-8), through
  `live_prepare` and the track's `play_fn`.

MIDI clock is not handled here; norns' clock source setting does that.

---

## 14. Screens

A screen is an object in `screens[]` with this contract:

| Method | Required | Called from |
|---|---|---|
| `keyboard(k, v)` | yes | end of `keyboard.code` |
| `enc(k, d)`, `key(k, z)` | yes | `enc`, `key` |
| `redraw()` | yes | `redraw()`, 15 times a second |
| `open()` | optional | the navigation keys, before `goto_screen`, to pick up `TP_x`/`TP_y` |
| `help_rows()` | optional | `CTRL+H`; returns rows and a title built by `lib/help.lua` |
| `undo_wrap` and friends | optional | `fxview`-style screens with undo; reset in `data_apply` |

`redraw()` in `zyxdrasil.lua` clears the screen, stops previews that went off screen, draws
the help page or the current screen, then the bounce menu, the message box
(`show_message(text, seconds)`), the tuner readout, and the CPU load or lap time.

Drawing rules: brightness comes from the roles in `lib/look.lua`; text that might not fit
goes through `look.fit`. The small font is `SMALL_FONT`.

Row-based screens (`fxview`, `audiopages`, `trackview`, `patternview`, `projectmenu`, the
Instrument screen's fields) share a shape: a list of rows built from data, a selected row,
LEFT/RIGHT to change, with headings that are drawn but never selected. `fxview` is the
generic one; `audiopages` reuses its code with other rows.

---

## 15. Params

norns params are used for everything that is global or per track, is MIDI-mappable, and is
saved by id. Instruments and patterns are **not** params.

| Group | Added by | Notes |
|---|---|---|
| top level | `init2` | `play`, `launch_quant`, `swing`, `autosave`, `midi_feedback`, `lap_timer`, `metronome`, `metronome_level`, `debug_log`; several are hidden and shown on Project settings instead |
| META | `params_meta` | this norns' own settings, stored as marker files in `data/zyxdrasil/meta/`, never in a project |
| MIDI | `params_midi` | sync and note receive devices |
| AUDIO IN | `params_audioin` | L and R; R follows L (pan mirrored) and is hidden |
| grid, LAUNCHPAD | `ggrid_.add_params`, `launchpad_.add_params` | |
| AUDIO OUT | `params_sidechain` | sidechain, low boost, tape delay time/feedback, tape slow: `engine.main_set` |
| ZYXVERB | `params_reverb` | `reverb_on` is driven by `check_reverb`, not saved |
| FLANGER | `params_flanger` | `flanger_on` driven by `check_flanger`, not saved |
| FX THROWS | `params_throws` | |
| DJ FILTER | `params_djfilter` | |
| DELAY EQ LIMITER | `params_mixfx` | |
| KICK | `params_kick` | |
| TRACK 1-8 | `track:init` | `<id>db`, `probability`, `pitch`, `transpose`, `scale_mode`, `root_note`, `mute`, `mute_group`, `retrig_add`, `activate_dnr`, `repeat1..6`, `repeat_decay`, `repeat_pitch`, `knob1..4`, `punch1..4`, the "own" fields |

Param ids for tracks are the track number followed by the name, with no separator.
`params.id_to_name` / `params.name_to_id` are lookups built in `init2` for the pattern meta
lines.

---

## 16. Persistence

### What a project is

A folder, `dust/data/zyxdrasil/projects/<name>/`:

```
project.json         format, params (by id; option params also by their text), slots, track data,
                     row and track names, settings
patterns/NN.json     one per pattern (NN hex): vterm dump, instrument, follow, midi_pc, tempo
instruments/NN.json  one per kept instrument (Instrument.dumps)
samples/             only in a project that came from a bundle
```

Samples are referenced by full path and stay where they are.

### Save

`Projectfile.save(name)` -> `save_files`: everything is written into `<name>/.saving/`,
`project.json` last, then swapped in. A save cut short is completed on the next save or
load (`finish_swap`). After a save: `remember(name)` (last and recent lists), the recovery
copy is cleared, `autosave_saved(true)`.

Which params are saved: all with an id, except those with `save==false` and those in
`Projectfile.NOT_SAVED` (`play`, `track`, `mixer_param`, `load_default`,
`midi_program_base`). Which instruments: `Instrument.should_save` (edited, named or
assigned).

### Load

`Projectfile.load(name)`: `read` (with `upgrade(doc)` for older formats) -> stop the
transport -> `params_apply` -> `data_apply`. The order inside `data_apply` matters:

1. stop external inputs; clear `instruments` and undo history;
2. **instruments** (patterns need their types to know hex from notes);
3. `track_patterns`, row and track names;
4. **patterns** (`pattern_load` parses each);
5. track data; samples loaded now rather than at first note; settings; external inputs
   prepared.

Then missing samples are searched for by name (`Instrument.find_missing`).

`data_dump` / `data_apply` are also what a PSET's `.json` sidecar uses
(`params.action_write` / `action_read`), kept so older saves still load.

### Autosave and "unsaved" state

`autosave` in `zyxdrasil.lua` counts edits: `autosave_touch()` on any key, encoder or norns
key; `autosave_busy()` for played notes (no write now, nothing new to keep).
`autosave_tick()` writes a **recovery copy** (`data/zyxdrasil/recovery/`, never over a
project) only when stopped, idle 3 s, and at most every 30 s. If the copy equals the saved
project, the "unsaved" mark clears. `project_unsaved()` drives the hollow play mark and the
warnings before load/new.

### Other stores

| Path under `dust/` | What |
|---|---|
| `data/zyxdrasil/meta/` | `load_default`, `programs_from_0` (marker files), `last_project`, `recent_projects`, `template`, `instrument_clipboard.json`, `launchpad` |
| `data/zyxdrasil/bundles/` | `<project>.zip` |
| `data/zyxdrasil/instruments/` | the instrument library |
| `data/zyxdrasil/oilcan/` | `.oilkit` files |
| `data/zyxdrasil/midi/` | `.mid` files to import, and bounced ones |
| `data/zyxdrasil/dats/`, `pngs/`, `cursors/` | waveform data, rendered waveforms, slice positions per sample |
| `audio/zyxdrasil/recordings/`, `bounces/`, `mono/` | takes, bounced clips, mono copies; plus the picker's chain folder |
| `audio/Zyxdrasil/` | demo samples from `install.sh` |

Bundles find the files to include by scanning the saved project for any text that is the
path of an existing file, so a new file-valued field is bundled without changes. Merges
renumber the incoming patterns and instruments to free numbers and are placed on the Project
screen before anything changes.

---

## 17. Samples

A `Sample` object (`lib/sample.lua`) belongs to an instrument (`inst.sample_obj`), created
lazily by `Instrument.sample(inst)`.

`Sample:load_sample(path, kind, slices, ...)`:

1. `audio.file_info` for channels, length, rate;
2. waveform data: `audiowaveform -i file -o dats/<name>.dat` in the background (via `sox` to
   WAV first for formats it can't read);
3. `engine.load_buffer(path)`;
4. cursors: clip = loop start/end; melodic = 4 fixed markers; drum = slice starts, from the
   cache file `cursors/<name>_<n>.cursors` or by running `aubiogo` (answer arrives as
   `/aubiodone` -> `Sample:got_onsets`).

Drawing uses PNG strips rendered by `audiowaveform` for the current zoom
(`Sample:get_render`), debounced.

`Sample:play(d)` is the play function body for drum and melodic: it reads the cursor
positions and sends `slice_on` or `melodic_on` (and `clip_on` for a clip's listen loop on its
sample screen). A clip on a track is started by `track:clip_start`.

Slow operations never block: `Sample.sox(...)` runs in the background and signals with a
file that a debounce callback polls; normalize asks the engine for the peak
(`sample_peak` -> `peak`).

---

## 18. Recording and bounce

**Record page** (`lib/recorder.lua`, CTRL+R on a sample instrument). States: setup, armed, counting, recording,
stopping, loading, reading, trim, saving. Two capture paths:

- inputs or "resample" (the whole output): **softcut** voices 1 and 2;
- one track alone: the **engine** records that track's bus into the `rectrack` buffer
  (`rec_track_start` / `rec_track_stop`), writes a file, and it is then read into softcut for
  trimming.

Start and stop can be tied to the launch grid (`recorder:pulse()`, each sequencer pulse) or
to a pattern's start (`recorder:pattern_edge(track)`, from `emit`). The kept part is written
to `audio/zyxdrasil/recordings/` and loaded as the instrument's sample.

**Bounce** (`lib/bounce.lua`, CTRL+B on a slot). Audio: the slot plays once while its
track's bus is recorded dry; the take becomes a new clip instrument in a new pattern that
takes the slot. MIDI instruments: the pattern is written as a `.mid` file at once. It hooks
the same two points (`bounce_.pulse()`, `bounce_.pattern_edge(track)`), and takes keys,
encoders and a redraw overlay while its menu is open.

---

## 19. Helper programs and install

| Program | Started | Purpose |
|---|---|---|
| `osccpu -n scsynth -d 3` | `init2`, via `run.sh`; killed in `cleanup` | reads `/proc/<pid>/stat`, sends `/osccpu` |
| `oscconnect` | `init2`, via `run.sh`; killed in `cleanup` | see section 22 |
| `aubiogo --id --filename --num` | per drum sample without cached cursors | onsets via `aubioonset`, answers `/aubiodone` |
| `audiowaveform` | per sample / zoom level | `.dat` files and PNG strips. The system one is used if present, else `lib/audiowaveform` |
| `sox` | mono copies, sample chains, format conversion, bounce trimming | background, with marker files |
| `zip` / `unzip` | bundles | background, polled by `bundle_.tick()` |
| `maiden project update zyxdrasil` | the "update zyxdrasil" param | `script_update()`; reports whether engine files changed (restart needed) |

`lib/install.sh` installs `zip`, `unzip`, `libavcodec-dev`, `libavformat-dev`, copies aubio
into `/usr/local`, and downloads the demo samples. `Installer:is_installed()` is the list of
what must be present; keep the two in step.

`lib/Makefile` builds the Go helpers, `audiowaveform`, aubio and `cjson.so`.

---

## 20. Conventions and traps

- **Param group counts are exact.** `params:add_group(name, n)` must equal the number of
  params added after it. One short and the last param falls out of the group; one over and
  the group swallows the next group's first param. `track:init` computes its count from the
  constants; `params_meta` is a literal.
- **Type numbers are forever.** Never renumber or reuse one without a load-time upgrade.
- **Loudness makeup lives in two places.** `levelMakeup` / `mxMakeup` / `synkMakeup` in the
  engine and `Schema.level_makeup` in Lua must agree; `Instrument.level_upgrade` uses them
  to keep old instruments sounding the same.
- **Engine command signatures.** The format string, the `msg[n]` indices in the engine and
  the argument order in the Lua play function are three copies of one list. A mismatch
  drops the command with only a log line. The engine changes only after a norns restart
  (SuperCollider compiles classes at boot).
- **`help.lua` is hand-kept.** Key lists there must follow the keyboard code of the screens
  and of `zyxdrasil.lua`. The shortcode help is generated from the schema.
- **Don't block the Lua thread while playing.** No synchronous shell commands or large file
  writes in anything a pulse or a key can reach during playback.
- **Play functions run under `pcall`.** An error in one prints `track n: note: ...` and the
  sequencer carries on; check the log (maiden) when a type goes silent.
- **`track.v` is rebuilt at every pattern start.** Anything written to it directly lasts
  until then. Lasting changes go to the instrument (`Instrument.set_value`) or a track param.
- **A pattern has no track.** Use `pattern:track_id()`; never treat `pattern.id` as a track.
- **Instruments before patterns** when loading, because hex/notes depends on the type.
- **`reverb_on` and `flanger_on` are derived**, not user settings: `check_reverb()` /
  `check_flanger()` turn them on while something sends. Call them when a send changes.
- **The norns monitor is held at 0** while the script runs (`monitor_hold`), so inputs are
  heard only through the engine; `cleanup` gives it back.
- **Keyboard is US ANSI, positional.** Key names are physical positions; text entry tables
  in `vterm.lua` and the name fields assume the US layout. This is a decided simplification.
- **`string.split` is defined twice** (`track.lua`, `clade.lua`) as a global on `string`.
- **`debounce_fn` ticks are redraw ticks**: 15 per second.

---

## 21. Recipes

**Add a param.** Add it in the right `params_*` function (fix the group count). It is saved
with projects by itself. To keep it out: `params:set_save(id,false)` or add it to
`Projectfile.NOT_SAVED`. To show it on a screen, add a row to that screen's row list.

**Add a field to an instrument type.** Add it to `Schema.fields` and to the type's `fields`
list, read it in the type's `play_fn` and pass it in the engine command (all three copies of
the signature). To make it live, add it to `LIVE[type]` and give the SynthDef a matching
arg. To let LFOs move it, add it to the targets in `lib/lfo.lua`.

**Add an instrument type.** Follow `ADDING_AN_INSTRUMENT_TYPE.md`.

**Add a shortcode.** Add the letter to `Schema.shortcodes` with a function per type or a
`default`. `begin_note` picks it up; the help page lists it.

**Add a screen.** Write a module with `new`, `keyboard`, `enc`, `key`, `redraw` (and
`open`, `help_rows` if wanted); `include` it; insert it at the **end** of `screens` in
`init` (indices are used as literals in `keyboard.code` and `goto_screen`); add its key to
the navigation chain in `keyboard.code`; add clean-up to `goto_screen` if it holds anything.

**Add an engine command.** `this.addCommand(name, format, {...})` in `alloc`; call it as
`engine.name(...)`. Free anything it allocates in `free`. Restart the norns to load it.

**Add saved data that is not a param.** Add it to `Projectfile.data_dump` and `data_apply`
(and to `save_files` / `read` if it gets its own files). If old projects need converting,
raise `Projectfile.FORMAT` and add a step to `upgrade()`.

**Test the parser off the device.** `lib/test.lua` runs `tli.lua` with plain Lua.

---

## 22. Legacy and unused code

Inherited from zxcvbn and kept, but not part of the current design. Check before building on
any of it.

| Item | State |
|---|---|
| `lib/archive.lua` | not included by `zyxdrasil.lua`; superseded by bundles |
| `lib/xx.lua` | an early parser sketch; not included |
| `lib/lseq.lua` | created per track and saved in `track:dumps`, but nothing plays it |
| `oscconnect` | started at `init2`, but `osc_received` has no handler for its `/oscdiscover` messages; the remote-keyboard code that used it is commented out in `keyboard.code` (`norns_keyboard`, META+digit) |
| pitch polls, tuner readout in `redraw` | created and stopped; the toggle is commented out |
| `TYPE_MXSAMPLES`, `MxSamplesZyx*.sc`, engine commands `mx` and `note_on` | the number now belongs to annad; the engine still builds the player, and nothing in Lua calls the two commands |
| `params_kick` / `engine.kick` | still used, by the drum type's layered kick |
| `test` flag in `zyxdrasil.lua`, `\pad1` SynthDef | leftovers |
| header comment of `zyxdrasil.lua` | describes zxcvbn's controls, not this script's |
