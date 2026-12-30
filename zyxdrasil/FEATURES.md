# zyxdrasil: features, and how it differs from zxcvbn

zyxdrasil started as a copy of [zxcvbn](https://zxcvbn.norns.online/) v3.0.2 by Zack Scholl (the first upload in
this repository, `c6ef0a5`). It keeps zxcvbn's pattern language (TLI), most of its sound engines and its
SuperCollider engine design. Around that it is rebuilt as a tracker in the style of LSDJ and the Dirtywave M8,
with a pattern launcher in the style of Ableton Live for playing live.

This file lists what is new, what was fixed, what works differently and what was removed, compared to zxcvbn.
Old zxcvbn knowledge mostly still applies inside a pattern; almost everything around the pattern has changed.
At the end is a [full feature list](#full-feature-list): everything zyxdrasil does, by screen and area,
with the keys.

Contents: [At a glance](#at-a-glance) · [New features](#new-features) ·
[Bug fixes](#bug-fixes-bugs-zxcvbn-has) · [Changed behaviour](#changed-behaviour) · [Removed](#removed) ·
[Compatibility](#compatibility) · [Full feature list](#full-feature-list)

## At a glance

|                    | zxcvbn                                     | zyxdrasil                                                               |
| ------------------ | ------------------------------------------ | ----------------------------------------------------------------------- |
| Tracks             | 10                                         | 8                                                                       |
| What a track plays | one text page per track                    | up to 255 patterns, launched from an 8 × 255 slot grid (Project screen) |
| Sound settings     | one clade per track, in the track's params | up to 255 instruments, assigned per pattern, edited on their own screen |
| Saving             | PSET, plus META archives (zip)             | named projects (folders), plus bundles (zip)                            |
| Grid               | step sequencer, up to 14 steps per track   | pattern launcher: launch, mute, solo, stop, beat repeat, FX throws      |
| Reverb             | FVerb, compiled on the norns at install    | the same FVerb, written in plain SuperCollider: nothing to compile      |
| Help               | the website                                | CTRL+H on every screen                                                  |

## New features

### Projects, patterns and instruments

- **Project screen (CTRL+K).** 8 track columns by 255 rows of pattern slots, numbered 01–FF in hex. A slot
  holds a pattern number; the same pattern can sit in many slots.
- **Patterns.** Up to 255, created on demand. CTRL+SHIFT+RIGHT makes a new empty pattern in a slot,
  CTRL+LEFT/RIGHT steps through existing ones, CTRL+SHIFT+C clones the slot's pattern, CTRL+SHIFT+BACKSPACE
  (twice) deletes a pattern for good, BACKSPACE clears a slot.
- **Copy, cut and paste slots.** SHIFT+arrows select a box of slots; CTRL+C copies it, CTRL+X cuts it, CTRL+V
  pastes it at the cursor, over what's there. CTRL+SHIFT+V pastes copies: each pattern gets a new number
  (once, so a pattern used twice stays one pattern). Whole rows (all 8 tracks) bring their row names and
  paste from track 1. CTRL+Z undoes cuts, pastes and BACKSPACE, the last first.
- **Instruments.** Up to 255, created on demand, numbered in hex. An instrument holds every setting of its
  sound engine, like an LSDJ or M8 instrument, and is assigned to a pattern (CTRL+I, then ENTER). Many
  patterns can share one instrument. Instruments can be named, cloned (CTRL+SHIFT+C) and made new
  (CTRL+SHIFT+RIGHT: the next free number). Switching an instrument's type and back restores its settings
  for that type.
- **Instrument screen (CTRL+I).** Shows the highlighted pattern's instrument. When it isn't assigned to the
  current pattern, the header says how many patterns use it ("I05 3 pat").
- **Instrument library.** The Instrument screen's top row saves the shown instrument on its own, or loads a
  saved one into its number, so sounds move between projects.
- **Pattern screen (CTRL+P).** The pattern text, with the playing note underlined, a side strip with the
  track, the pattern number and play progress, and an optional summary line of the follow actions.
- **Pattern settings (CTRL+P on the Pattern screen).** Per pattern:
  - **Follow actions**, in the style of Ableton Live: action A, action B, the chance between them, and how
    many times the pattern plays first. Actions: next, previous, first, last, again, any, other, jump to a
    row, stop, none.
  - **Tempo**: the BPM to switch to when the pattern starts (off by default).
  - **MIDI program change and bank select** (MIDI instruments): program, bank MSB (CC 0) and bank LSBtabpanel-12
    (CC 32), sent the first time the pattern plays after being queued.
- **MIDI import (CTRL+O on the Pattern screen).** Turns a `.mid` file into the pattern's text: pick the
  file (from `data/zyxdrasil/midi/`), its track, the bars, the grid (1/8, 1/16, 1/16T, 1/32) and whether
  velocity comes along. One line per beat, notes snapped to the grid, lengths written as holds and rests,
  notes that ring over the next ones held with `h`. Drum patterns take notes 36–51 as slices 0–f. CTRL+Z
  undoes it.
- **Islands.** Neighbouring filled slots in a column form an island. With no follow actions set, a pattern
  moves on to the next one in its island, and the island wraps back to its first pattern. A pattern on its
  own repeats.
- **Track screen (CTRL+J).** The selected track's settings: volume, probability, LFO shape, pitch, mute,
  mute group, transpose, scale, root note, retrig, the lengths of its six beat repeats, and their decay and pitch.
- **Projects (CTRL+U, CTRL+S).** Saved by name in `data/zyxdrasil/projects/<name>/`, one file per pattern and
  per instrument. CTRL+S on the Project screen quick-saves. Settings and new params are picked up by name, so
  older projects keep loading as features are added. Samples stay where they are.
- **Bundles.** A project zipped together with its samples (and their cursor files), to move it to another
  norns. Loading a bundle unpacks it into its own project folder.
- **Missing samples are found.** After loading a project or a bundle, or merging, a sample that isn't where
  the instrument says is looked for by file name under `dust/audio`, `dust/data/zxcvbn` (zxcvbn's
  `samples/`) and the project folders. The copy whose folders match the old path best wins; two equally
  good copies leave it missing. The message says what happened ("DubTest: found 3, 1 missing"), the
  Instrument screen shows "missing <file>" on the sample row of one still missing, and the console (maiden)
  lists each path, old and new. Save to keep the new paths.
- **Merging (Project settings > merge)** Brings the songs of another project, or a zxcvbn PSET, into the open
  one, to build a live set: its patterns, the instruments they use and its row names, with new numbers.
  Settings don't come along. The song appears as a box on the Project screen to move to empty rows and drop
  (more under Saving, below).
- **New project (Project settings).** Starts an empty project; settings stay.
- **Save all instruments (Project settings).** Every instrument of the project into the instrument library
  at once; unnamed ones are named after the project and their number.
- **Clean up (Project settings).** Deletes every pattern that isn't in a slot, then every instrument that
  no pattern left and no track uses.
- **Row names (CTRL+N).** Each Project screen row can have a name of up to 4 characters, shown on the right.
- **Track names (CTRL+SHIFT+N).** Up to 3 characters, shown in place of the track's number.
- **Whole rows.** INSERT puts an empty row at the cursor, CTRL+DELETE takes the row out, ALT+UP/DOWN move it,
  CTRL+D duplicates it right below (CTRL+SHIFT+D: as new patterns). With rows selected they work on all of
  them. Names, what plays or waits, marks and follow-action jump rows go along. CTRL+Z undoes them, and
  CTRL+Y redoes what was undone.
- **Where used (CTRL+F).** A list of the slots that hold the pattern (Project and Pattern screens), or of
  the patterns that play the instrument (Instrument screen); ENTER goes to the slot.
- **Rewriting lines (CTRL+B on the Pattern screen).** A list of ways to write a line again: invert, reverse,
  rotate, shuffle, strip codes, mirror, octave fold and scatter, chords to notes, arp to notes, euclid, to
  scale, ramp a code. SHIFT+UP/DOWN mark several lines first.
- **Template (Project settings).** A saved project that "new project" starts as a copy of.

### Playing live

- **Queueing and launch quantize.** CTRL+SPACE queues the highlighted slot, CTRL+SHIFT+SPACE a whole row.
  SPACE marks one slot per track and CTRL+SPACE launches all marked slots together. An empty slot queues a
  stop. Launches land on a shared grid (launch quantize: pattern end, none, or 6–768 pulses). Queued slots
  blink on the beat.
- **CTRL+ENTER** plays and stops everything; **CTRL+SHIFT+ENTER** stops all sound at once.
- **Swing**: off, 16th or 8th, in several amounts (Project settings).
- **Beat repeat** (grid): hold a pad and the track repeats the slice its playhead is in, at one of six
  lengths per track. If no note starts in that slice, it repeats the last slice that has one (up to a
  bar back), so a short repeat pressed just after a hit still catches it. Each track's decay (dB) and
  pitch (semitones) make every repeat quieter, and lower or higher, than the one before. Letting
  go picks up where the pattern would have been.
- **FX throws.** Hold K2 (delay) or K3 (reverb) on the Project screen, or THROW plus a grid pad, and the track's
  send opens to the throw level, also for notes already sounding. Throw levels are on the FX screen.
- **Throws from the keyboard.** ALT+SHIFT+1–8 open a track's reverb send and ALT+SHIFT+Q–I (the keys under
  the digits) its delay send, while held, on any screen.
- **A track's own sends, pan and hold** (Track screen): they stand in for those of whatever instrument
  plays on the track, until set back to "inst".
- **Knob punches.** Each knob has a punch value on the Instrument screen: while THROW and a pad of grid rows
  3–6 are held (or a mapped "punch" param), the knob's field jumps there, and back on letting go.
- **Lap timer** (Project settings): the time since a named row started to play, in the Project screen's
  top right corner.
- **Mixer (CTRL+L).** Level meters and volume for 8 tracks, the audio input and the output; pages for the four
  knobs of every track; mute (M) and solo (SHIFT+M); quick keys 1–8 and Q–I to raise and lower tracks.
- **CPU readout** of SuperCollider in the corner of the Project screen.
- **Track display.** Track numbers on the Project screen are lit while the track plays and dim when muted; a
  pixel under each number flashes when the track triggers.

### Instruments

| Type | | |
|---|---|---|
| mx.synths | from zxcvbn | each synth brought up (or down) to the level of the other clades; in zxcvbn they sat 10–30 dB lower |
| einradda | **new** | a mono synth in the style of the Roland SH-101: saw, pulse, sub and noise into a ladder filter, one envelope, glide, drive |
| thrir | **new** | a bass synth in the style of the TB-303: saw or square, ladder filter, envelope mod, decay, accent, slide (`M<slide>!<accent>` on a note), key follow |
| zassersby | from zxcvbn | |
| synk | **new** | a mono synth of sixteen oscillator models after the simple ones of Braids (Zyxi's fletta), in the infinite pad's place: sync, sub, three-oscillator, FM, swarm, fold, buzz |
| hringir | **new** | a struck resonator: structure, brightness, damping, position. Under the number of Zyxi's hringir, whose Rings models it does not have |
| annad | **new** | a six-oscillator drum from Zyxi, in mx.samples' place: skin, liquid and metal modes, as one sound played by notes or a kit of eight |
| bilun | **new** | glitch percussion from Zyxi: click, beep, noise, data, zap and buzz, as a kit of eight or one sound played by notes |
| oilcan | from zxcvbn | kits can be saved and loaded (CTRL+O), timbres copied and pasted (CTRL+C, CTRL+V) |
| trom | **new** | one channel of a drum synth in the style of the Synsonics Syncussion: six modes, sweep, decay, width, LFO, sample and hold |
| drum | from zxcvbn | the slicer, with a new sample view (below) |
| melodic | from zxcvbn | adds two modes: wavetable and granular (below) |
| clip | **new** | a looping sample, like a clip in Ableton Live: starts when its slot launches, loops in time by itself, any note restarts it |
| midi | from zxcvbn | adds program change per pattern, any CC per note (`j74!40`), four cc rows of its own (a controller, pitch bend or aftertouch, each a target for LFOs and knobs), timing, and an external input: the synth's audio back in through the track (below) |
| crow | from zxcvbn | also drives Just Friends through crow ("jf" outputs) |

For every instrument:

- **4 LFOs** per instrument, on their own page (CTRL+I on the Instrument screen): target, rate in pulses,
  amount, shape (sine, triangle, up, down, square, random, smooth, exponential up and down), both ways or up
  only, and free, retrig, hold or once. A note can change them with `m<n>!<rate>!<shape>!<amount>`. Each
  can be an envelope instead (AD, AHD or ADSR, like the M8's mod slots): it restarts on every note, so a
  filter envelope on a sample or a pitch drop on trom.
- **4 macro knobs** per track. Each instrument chooses which field a knob moves and over what range. Knobs
  can be MIDI mapped (PARAMETERS > MAP), turned from the Mixer and the arc, and sent back to a controller
  (MIDI feedback).
- **Live changes.** Changing a setting (knobs, LFOs, the Instrument screen) reaches notes that are already
  sounding, not only the next ones.
- **Flanger send**, next to the reverb and delay sends.
- **Undo and redo** on the Instrument screen and its LFO page (CTRL+Z, CTRL+Y).
- **Copy and paste a whole instrument** (CTRL+ALT+C, CTRL+ALT+V), also into another project.
- **Tune** (`T`, in cents) on the synths, and **glide**.

### Samples

- **Sample view (TAB)** for drum, melodic and clip instruments: zoom, move the cursors, listen.
- **Drum slices**: up to 16 cursors, kept in time order. ENTER splits a slice, BACKSPACE deletes a cursor,
  and the list of CTRL+B makes a grid of equal slices or detects onsets. When a sample is loaded by hand you choose
  automatic or manual slicing. Cursors are saved next to the sample.
- **Recording (CTRL+R)** straight into a sample instrument, from the norns inputs, from what the norns
  plays (resample) or from one track alone, starting now, on the next launch or at the pattern's end. Then
  trim it and keep it.
- **Sample picker (CTRL+O)** with preview, the project's own samples at the top, and it stays inside the
  dust folder.

### Effects and mixing

- **Flanger**, a send effect, idle unless something sends to it.
- **DJ filter** on the master (AUDIO OUT screen: ENTER on the Mixer's out strip, or CTRL+L on the Mixer): one knob from low-pass to high-pass, in
  the style of the M8, with resonance and three filter pairs.
- **FX screen (CTRL+K on the Project screen)** for the reverb, delay, flanger and throw levels.
- **Delay: ping pong, pitch, wow and flutter, saturation, repeat tone** (FX screen). Ping pong puts the repeats
  left, right, left; type pitch moves each repeat once more by "repeat pitch"; wow and flutter waver the pitch;
  saturation holds the repeats down; repeat tone makes each one darker.
- **Chorus and ensemble** as other types of the flanger send (FX screen, "type"), each with one depth.
- **EQ and limiter on the whole mix** (AUDIO OUT): low, mid with its frequency, high; a limiter last of all, off
  unless turned on.
- **Spread and voice detune** (Instrument screen): each note has its own place left or right of the pan, in turn
  or at random, and is tuned a little by it.
- **AUDIO IN and AUDIO OUT screens** (ENTER on the Mixer's in and out strips): input level, pan or width,
  ducking, and reverb, delay and flanger sends; output level, DJ filter, limiter, sidechain, EQ, low boost and tape slow.
- **Audio input sends work while stopped.**

### Controllers

- **Grid (16 × 8)**, a pattern launcher that follows the Project screen: launch slots and rows, mark and go, mute,
  solo, stop per track (SHIFT+stop), retrig hold, beat repeat (hold SHIFT), FX throws (hold THROW), scroll, and play with
  SHIFT held.
- **Grid note page** (NOTE, column 15 row 6): play the selected track from the grid, in an orthogonal (an octave
  per row) or staggered (piano-like) layout, with a velocity fader, track select and octave up/down.
- **Grid knob page** (KNOB, column 15 row 4): knobs 1–4 and the volume of the selected track as five
  12-step faders, with track select.
- **Grid mixer page** (MIXER, column 15 row 5): the volumes of all 8 tracks as 12-step faders.
- **Launchpad Pro** (the first one): the grid's launcher on 8 × 8 pads, with pages for notes, the selected
  track's knobs and sends, the track volumes and the mix effects. Throws and punches follow how hard a pad is
  hit. Works beside a grid.
- **Arc**: rings 1–4 turn knobs 1–4 of the selected track; press a ring to see what it controls.
- **MIDI feedback**: mapped knobs send their value back to the controller after pattern starts, instrument
  loads and arc turns.
- **MIDI devices plugged in later** show up without restarting the script.

### Pattern language (TLI)

The note syntax, chords, `( )` groups, `.` rests, `-` holds, `p` pulses per line and chains are as in
zxcvbn. New or different:

- `phrase a` starts a section (zxcvbn: `pattern a`; "pattern" now means the numbered patterns in the slots).
- `T` tune in cents (synths).
- `M` per-note switches: trom's mode, thrir's slide and accent.
- `m` sets an LFO for the note: `m1!48!sin!50` (see Removed: the zxcvbn mover). The parts of `m` and of
  thrir's `M` are divided by `!`, as in `j<cc>!<value>` and in Zyxi. `:` was the divider before: a code with
  no `!` in it is still read that way, so older patterns play as they did.
- `j<cc>!<value>` on MIDI instruments sends any CC before the note: `j74!40` sends CC 74 value 40. A note can
  have several (`c j74!40 j71!90`), and the value takes random ranges and lists like other codes
  (`j74!20:80`, `j74!20,40,60`). The instrument's send cc turns them all on or off.
- `N` is glide on the synths.
- `"` is the note or chord before it, again: `c4 c5 " .` plays `c4 c5 c5 .`. Only the note is repeated;
  codes after a `"` are its own. The note before can be on an earlier line.
- `q50!2`: the chance, and only on every 2nd round of the pattern since its slot started, the first round
  first (`!2`–`!255`; `q!2` alone: always, on those rounds).
- Drum patterns use one hex digit per slice (0–F, 16 slices); oilcan one digit per timbre (0–6); an annad
  or bilun kit one digit per slot (0–7); clip
  patterns can be empty (as long as the clip's loop).
- CTRL+H on the Pattern screen lists every code the pattern's instrument understands, with its range.

## Bug fixes (bugs zxcvbn has)

- **Audio input reverb send.** In zxcvbn the reverb only switched on for tracks that send to it, so the audio
  input's reverb send did nothing on its own. It now turns the reverb on, and does so while stopped too.
- **Reverb install.** zxcvbn compiled its FVerb plugin on the norns during install, with fixed paths and
  `-march=native`, which could fail. zyxdrasil's reverb is plain SuperCollider, with nothing to compile.
- **Reverb clicks.** Changing reverb settings (predelay, density, modulation, decay, shimmer) no longer clicks.
  Predelay now defaults to 0.
- **MIDI hot plugging.** zxcvbn built its MIDI device list once at start. zyxdrasil uses the norns's port
  slots, so devices plugged in later work.
- **File picker.** zxcvbn's browser could go up past the dust folder; zyxdrasil's stops there.
- **Slices on SuperCollider 3.13.** The slice players relied on a trigger that no longer fires at the start on
  SuperCollider 3.13, so slices didn't restart. Fixed (matters on systems running 3.13, such as desktop ports).
- **Tape delay level.** In zxcvbn the first echo came out about 12 dB down at the default settings. The send now
  enters the delay at full level and only the repeats get the feedback.

## Changed behaviour

- **Keys.** CTRL+ENTER plays (zxcvbn: CTRL+P). CTRL+P opens the Pattern screen, CTRL+I the Instrument screen
  (zxcvbn: the tuner), CTRL+K the Project screen, CTRL+J the Track screen, CTRL+L the Mixer, CTRL+U the
  Project settings. CTRL+1–8 still selects a track; ALT+digit still toggles mute groups.
- **K2 and K3.** On the Project screen they are FX throws; on the Pattern screen they still change the track.
  K1+K2 still mutes and K1+K3 still plays.
- **CTRL+S.** On the Project screen it saves the project. On the Pattern screen it still re-reads the pattern
  text, as in zxcvbn.
- **DJ filter on samples and external input.** Melodic, drum, clip and midi's external input have a one-knob
  DJ filter (low-pass below 0, high-pass above) instead of a resonant low-pass. Their `i` code is now
  −100..100 on it: an older pattern's `i` on these types sounds different.
- **Clade becomes instrument type**, chosen per instrument, not per track. Track-level settings (volume,
  probability, transpose, scale, mute groups and so on) stay on the track.
- **Screen look.** One set of brightness levels across all screens; fonts chosen to fit the small screen.

## Removed

- **DX7 clade.** Removed with its patch library. Its type number now belongs to einradda, so old DX7 settings
  load as einradda.
- **softcut clade** (live sampling into softcut). Recording into a sample instrument (CTRL+R) takes its place.
- **w/syn clade.** Replaced by thrir; old w/syn settings load as thrir.
- **Just Friends clade.** Now crow's "jf" outputs; old Just Friends settings load as crow.
- **Tape loops** (the Ouroboro recorder, one tape per track, CTRL+R and CTRL+T in zxcvbn).
- **Grid step sequencer.** The grid is a pattern launcher instead.
- **Tuner** (CTRL+I in zxcvbn).
- **Mover** (`m<command><period>`), zxcvbn's LFO on any command. The instrument LFOs and the `m` code replace it.
- **External editing** of tracks as files in `data/zxcvbn/pages`, and CTRL+E, which exported a pattern for it.
- **Syncing several norns over the network**, and sending one norns's keyboard to another (META+digit).
- **META archives.** Replaced by bundles. The META menu keeps only "load default".
- **Two tracks** (10 down to 8).
- **One clade per track** and the per-track clade params, replaced by instruments.

## Compatibility

- zxcvbn's saves don't load as they are: the tracks, params and data folder are different. A zxcvbn PSET can be
  merged into a project instead (Project settings > merge): its tracks 1–8 become one row of patterns, each
  with an instrument made from that track's settings. zxcvbn's archives and pages don't carry over.
- zyxdrasil instruments saved with a type that was later removed load as the type that took its place:
  DX7 as einradda, w/syn as thrir, Just Friends as crow.
- Changes to the SuperCollider engine need SYSTEM > RESTART on the norns, as in zxcvbn.

## Full feature list

Everything zyxdrasil does, by screen and area. *(zxcvbn)* marks what works as it did in zxcvbn; the rest is
new or reworked. Keys are for a USB keyboard; the norns keys and encoders are given where they do something.
CTRL+H on any screen shows the same keys on the norns itself. The page stays: UP, DOWN, PAGE UP, PAGE DOWN
and E2 scroll it, CTRL+H again or ESC closes it, and a key that goes to a screen (CTRL+K, P, I, J, L, U)
closes it and goes there.

### Screens

| Screen | Open with | For |
|---|---|---|
| Project | CTRL+K | the slot grid: arrange and launch patterns |
| FX | CTRL+K on the Project screen | reverb, delay, flanger, throw levels |
| Pattern | CTRL+P | the pattern's text |
| Pattern settings | CTRL+P on the Pattern screen | follow actions, tempo, MIDI program |
| Instrument | CTRL+I | the highlighted pattern's instrument |
| LFO page | CTRL+I on the Instrument screen | the instrument's 4 LFOs |
| Sample view | TAB on the Instrument or Pattern screen | cursors, slices, loop markers |
| Record | CTRL+R on the Instrument screen or sample view | record a sample |
| File picker | CTRL+O on the Instrument screen | load a sample (oilcan: its kits) |
| MIDI import | CTRL+O on the Pattern screen | a .mid file into the pattern's text |
| Track | CTRL+J | the selected track's settings |
| Mixer | CTRL+L | levels, knobs, mute, solo |
| AUDIO IN, AUDIO OUT | ENTER on the Mixer's in or out strip (AUDIO OUT also CTRL+L on the Mixer) | input settings; the output level and everything on the whole mix: DJ filter, limiter, sidechain, EQ |
| Project settings | CTRL+U | save, load, bundles, merge, new project, template, save all instruments, clean up, tempo, launch quantize, swing, lap timer, MIDI feedback |
| Where used | CTRL+F on the Project, Pattern or Instrument screen | the slots of a pattern, the patterns of an instrument |
| Help | CTRL+H (again: close) | the screen's keys; on the Pattern screen, the instrument's codes and the editor keys. The Project help starts with the list of screens |

On every screen:

- CTRL+ENTER plays and stops; CTRL+SHIFT+ENTER stops all sound at once.
- CTRL+1–8 selects a track *(zxcvbn)*.
- ALT+1–9 and ALT+0 mute and unmute mute groups 1–10 *(zxcvbn)*. Each track belongs to one group (Track
  screen); by default track n is in group n.

### Project screen

- 8 track columns by 255 rows of slots, rows numbered 01–FF. A slot holds a pattern number.
- Arrows move; holding UP or DOWN keeps going.
- CTRL+LEFT/RIGHT step through the existing patterns (on an empty slot: starts from the last one used).
- CTRL+SHIFT+RIGHT puts a new empty pattern in the slot; pressed again on that empty pattern it takes the
  next free number above, CTRL+SHIFT+LEFT the next below. CTRL+SHIFT+C clones the slot's pattern.
- SHIFT+arrows select a box of slots from where the cursor was (a plain arrow or ESC drops it).
- CTRL+C copies the box (or the slot), CTRL+X cuts it; CTRL+V pastes with its top-left on the cursor, over
  what's there (empty slots too; past track 8 or row FF is left out). CTRL+SHIFT+V pastes copies: each
  pattern in it gets the next free number, once. Copied or cut across all 8 tracks, the row names come along
  and the paste starts at track 1. Loading or starting a project empties the clipboard.
- BACKSPACE clears the slot, or the selected box; CTRL+SHIFT+BACKSPACE, pressed twice, deletes the pattern
  and empties every slot that held it (no undo).
- CTRL+Z undoes the last cut, paste, BACKSPACE, clone or move of rows, then the one before (up to 32). A slot
  changed since keeps its change; copies a paste made go when undone. CTRL+Y or CTRL+SHIFT+Z redo what was
  undone, until the next edit.
- Whole rows, all 8 tracks; with rows selected (SHIFT+UP/DOWN), all of them:
  - INSERT: an empty row at the cursor; that row and the ones below move down. Refused when the last row
    (FF) is in use.
  - CTRL+DELETE: the row goes and the rows below move up.
  - ALT+UP/DOWN: the row changes places with the one above or below; held, it is carried along (one step
    to undo).
  - CTRL+D: the row again in the rows right below, over what is there. CTRL+SHIFT+D: with new patterns.
  - The row's name goes along, and so does what points at a row: a slot that plays or waits, a mark, a
    follow action's jump row, the lap timer's lap.
- HOME and END go to the first and last row with a pattern; CTRL+HOME to the row that plays (or waits) on
  the cursor's track; PAGE UP/DOWN move 6 rows.
- CTRL+F lists the slots that hold the cursor's pattern, with their row names and which of them plays:
  UP/DOWN pick, ENTER goes to that slot, ESC comes back (norns: E2, K3, K2). On the Instrument screen it
  lists the patterns that play the instrument shown, each with its slots.
- CTRL+N names the row (up to 4 characters, shown on the right; ENTER or ESC when done).
- CTRL+SHIFT+N names the selected track (up to 3 characters, in the small font where its number was;
  saved as `track_names`, as Zyxi does: a longer name from a Zyxi project is kept and shown cut).
- Lap timer (Project settings > lap timer, off by default): a lap starts when a slot of a named row starts
  to play. The top right corner shows the lap's time; when the next lap starts, a message says how long
  the last one was; the Project settings row shows the total. The clocks wait while stopped; only stop
  all (CTRL+SHIFT+ENTER) sets them to zero. With it on, the CPU load shows in the corner only from 80 %,
  every other beat.
- SPACE marks a slot (one per track; an empty slot marks a stop); CTRL+SPACE queues the marks, or the
  highlighted slot when nothing is marked; CTRL+SHIFT+SPACE queues the whole row.
- A stop lands on the launch grid like a launch. With launch quantize "pattern end" it lands on the next bar
  (or the pattern's end, if that is sooner), so a long pattern or clip isn't waited out. When a track is
  stopped, its drum and melodic samples that still sound fade out over their release, as a clip does.
- CTRL+SPACE on the slot whose launch (or stop) still waits takes it back: the track goes on as it was. A
  grid pad of a waiting slot does the same. CTRL+SPACE works from the Pattern screen too, on its slot.
- A drum's `u` below 0 plays the slice backwards, from its end (`u-100`: reversed at its own speed).
- oilcan: CTRL+R (or the "random timbre" row) rolls a sound at random for the timbre shown, SHIFT+RIGHT on
  the row for all seven. Each row has its own odds, so most rolls are usable; freq, gain and headroom stay,
  so the timbre keeps its pitch and level. It is played at once, and CTRL+Z brings the old one back.
- annad and bilun: the "kit" row makes the instrument a kit of eight slots (bilun is one when new, annad is
  not). Under it "slot" picks the slot shown (its pattern digit beside it), with that slot's rows below;
  "preview slot" plays it; CTRL+R (or "random slot") rolls a sound at random for it, SHIFT+RIGHT on the row
  for all eight; tune, level and pan stay. CTRL+C and CTRL+V copy and paste a slot, into any instrument of
  the same type. With kit off CTRL+R rolls the one sound. A new hit cuts the one before it of the same slot
  (the mono release row).
- annad costs about 5 % of one of the norns' cores per sounding hit (as much as a granular note), bilun
  about 1 %, hringir under 1 %.
- The infinite pad and mx.samples are gone: synk (Zyxi's fletta) and annad have their numbers, as in Zyxi, so a project
  goes from one to the other. An instrument saved as an infinite pad loads as synk, one saved as
  mx.samples as annad; they keep their common rows (volume, pan, sends) and sound different.
- **Bounce (CTRL+B on a slot)**, one slot at a time. A small menu comes first, as in Zyxi, with the choices
  of the last bounce: UP and DOWN pick the row, LEFT and RIGHT the choice, ENTER bounces, ESC closes (E2, E3,
  K3, K2).
  - **bounce: clip.** The slot plays once from its pattern's start and its track is recorded for the
    pattern's length, dry: before the reverb, delay and flanger it sends to and before the sidechain, and
    without the track's volume. The take is the sample of a new clip instrument ("bounceNN", at the tempo it
    was recorded at, so it follows the tempo), and a new empty pattern with that clip takes the pattern's
    place in the slot, with the same follow action. The old pattern and its instrument stay in the project.
    CTRL+Z puts the old pattern back in the slot (CTRL+Y: the clip again); the clip instrument stays until
    clean up. While it records, the message fills up like a bar.
  - **bounce: file.** The same recording, as a file only: the slot stays as it is.
  - **end: cut.** The file ends on the pattern's last pulse, so a clip of it loops in time. A note still
    ringing there is cut.
  - **end: ring out.** At the pattern's end the track stops and what still sounds is recorded too, for up to
    10 seconds; the silence after it is taken off. The file is longer than the pattern, so a clip of it does
    not loop in time by itself. The track stays stopped afterwards.
  - In real time, 60 seconds at most; with the transport stopped it starts it. ESC or CTRL+B again ends a
    bounce that waits or records, and nothing is kept; so does stopping the transport (while it rings out,
    what there is, is kept). The file goes to the project's samples folder (no project name yet:
    `audio/zyxdrasil/bounces/`). Not while the Record page records.
- **Bounce of a MIDI slot**: the pattern as a `.mid` file (format 0) in `data/zyxdrasil/midi/`, named
  `<project>-P<number>.mid`, written at once with no menu; the slot stays as it is. Notes as the track plays
  them (transpose, scale, swing, the note's `v`, `n`, `y`, `x` and `j<cc>!<value>`), the pattern's program and
  bank, and the instrument's cc rows as they stand. A note's chance (`q`) is rolled once, so the file is one
  pass; an LFO on a cc row is not in the file. A MIDI instrument with its audio input on gets the menu, with
  `.mid` as a third choice beside clip and file. Crow slots are not bounced.
- **One loudness for the synths.** Each synth at its default settings was rendered through the whole engine
  and measured as loudness meters do, then given a fixed gain so that it sits where the mx.synths voices
  already did: einradda +10 dB, zassersby +12 (it was 16 under; its attack peaks high), thrir +5, trom +1.5,
  hringir +3, bilun −4 (level by the meter, but its clicks peak highest and it is heard as loud), and each of
  synk's sixteen models its own (from −5.5 to +7.5: they were 13 dB apart and are now within half a dB).
  Oilcan is left as it was, since its volume drives its saturation; so are annad, mx.synths and the sample
  players. **Older projects keep their balance**: an instrument saved before this has its volume moved the
  other way when it loads (and a knob on its volume with it), which gives the sound of before exactly; it is
  then saved as a new one. The same for instruments from the library, bundles, the template and zxcvbn
  PSETs. A volume that would pass the ends of its range (−48 to +12 dB) stops there.
- **Unsaved work**: a small dot at the lower right of the play / stop mark, and a `*` after the project's
  name on the quick save row of the Project settings, while there is work the saved project does not have.
  Loading a project or starting a new one then says "unsaved work!" where it asks for ENTER again. Anything pressed or turned since the save
  counts, until an autosave finds the project the same as the saved one: so only moving about is forgiven
  within half a minute of standing still while stopped.
- CTRL+UP and CTRL+DOWN change the tempo by 1 bpm (with SHIFT: by 10); CTRL+Q steps the launch quantize (with
  SHIFT: back).
- CTRL+M mutes the track, SHIFT+M solos it.
- CTRL+S saves the project (the first time, it asks for a name).
- What it shows: track numbers lit while the track plays and dim while muted, a pixel under each that flashes
  when the track triggers, queued slots blinking on the beat, marked slots, and SuperCollider's CPU load.
- The launch line: one pixel along the bottom, under the slot columns. It fills from the left through the
  launch quantize length and starts again at each launch point (its right end), like NerdSeq's clock bar.
  While a launch is queued the fill is bright and the end blinks on the beat; it flashes as the launch
  happens. "pattern end" follows the highlighted track's pattern; "none" has no line.
- norns: hold K2 for a delay throw and K3 for a reverb throw on the selected track; K1+K2 mutes it; K1+K3
  plays and stops. E1 is the track's volume, E2 and E3 its knobs 1 and 2.

### Pattern screen

A text editor for the pattern, with the playing note underlined and a side strip showing the track, the
pattern number and how far through the pattern play is.

- Arrows, HOME, END, PAGE UP/DOWN, BACKSPACE, DELETE *(zxcvbn)*.
- CTRL+Z undo, CTRL+Y redo *(zxcvbn)*.
- SHIFT+UP/DOWN mark lines, from the cursor's on; ESC or any other edit drops the marks.
- CTRL+C copies the line (or the marked lines), CTRL+X cuts them, CTRL+V pastes above the cursor's line;
  CTRL+D duplicates them below; ALT+UP/DOWN move them. CTRL+SHIFT+C and CTRL+SHIFT+V copy and paste the
  whole pattern; CTRL+Q empties it *(zxcvbn, one line)*.
- CTRL+UP and CTRL+DOWN move the notes on the line (or the marked lines) up or down an octave *(zxcvbn)*.
- CTRL+B opens the rewrite list (below).
- CTRL+SHIFT+UP and CTRL+SHIFT+DOWN move them a semitone, written with sharps (`c4` → `c#4`, `b4` → `c5`);
  chords move their root and bass (`Am/e;5` → `A#m/f;5`). Drum and oilcan lines move each digit by one;
  a digit already at the end leaves the line as it is. CTRL+S applies it, as with typing.
  With lines marked, all of them move.
- CTRL+S reads the text in, so the pattern plays what is written *(zxcvbn)*.
- TAB shows the instrument's sample, when it has one. TAB on a slot of the Project screen opens the same
  view, and TAB there goes back to the Project screen.
- CTRL+O imports a MIDI file into the pattern (below).
- norns: K2 and K3 go to the previous and next track; K1+K2 mutes; K1+K3 plays and stops. E1 is the track's
  volume, E2 and E3 its knobs 1 and 2.

### Rewriting lines (CTRL+B)

A list over the right of the Pattern screen, from Zyxi. UP/DOWN pick, ENTER does it to the cursor's line (or
the marked lines), SHIFT+ENTER to every line, LEFT/RIGHT change a setting (SHIFT: bigger steps), ESC or
CTRL+B close it (norns: E2 picks, E3 changes, K3 does, K2 closes). The text changes as an edit does: nothing
is heard until CTRL+S, and CTRL+Z takes it back; both work with the list open.

| Row | What it does |
|---|---|
| invert | every note becomes a rest, every rest the note next to it: `c3 . c3 .` becomes `. c3 . c3` |
| reverse | the line back to front; a note keeps the holds after it |
| rotate left, right | every step one place on, the last one round to the start |
| shuffle | the same notes in another order, on the steps notes are on now |
| strip codes | the notes and the rhythm only: every code goes but the line's length (`p`) |
| mirror | the melody upside down round the line's first note; chords stay |
| octave fold | every note into the octave of the line's first note |
| octave scatter | every note where it is, or an octave up or down, by chance |
| chords to notes | a chord written out: `Cmaj7` becomes `c4e4g4b4` |
| arp to notes | an arp (`r`) written out as the notes it plays, the line as long as it was |
| euclid | the line's notes spread evenly over **steps** steps of 6 pulses, turned by **rotation**; the line gets the `p` for it |
| to scale | the notes go to the nearest note of **scale** on **root** (the track's, when it has one); chords and digits stay |
| ramp a code | one **code** on every note, its value going evenly from **first** to **last**: `c4 e4 g4 c5` with `v`, -12 and 0 becomes `c4 v-12 e4 v-8 g4 v-4 c5 v0` |

Drum and oilcan lines (digits) take the ones that don't need notes; clip patterns none.

### Pattern language

From zxcvbn's TLI *(zxcvbn)*, except one word:

- A line is split evenly between what is on it: `c e g` plays three notes in the time of the line.
- `c4`, `f#` notes with or without an octave; `ceg` notes together; `Cmaj7` chords; `Am/e;5` a chord over e,
  in octave 5.
- `( )` groups into one step; `.` rest; `-` holds the previous; `#` comment.
- `"` is the note or chord before it, again (only the note, not its codes); with none before it, a rest.
- `p48` sets the pulses per line (24 pulses = 1 beat); `m96 h48 q24 s12 e6` are the note values; `p2*q`
  multiplies.
- `chain a b` plays phrases in order.
- `phrase a` starts a phrase (zxcvbn: `pattern a`).
- Codes after a note change that note only.

Codes after a note:

| Code | Sets | Range |
|---|---|---|
| `v` | volume, ± dB | |
| `q` | probability; `q50!2`: and only on every 2nd round of the pattern (`!2`–`!255`), counted from when its slot started, the first round first | 0–100 % |
| `n` | note offset | −24..24 |
| `y` | transpose | −127..127 |
| `x` | retrig: `x3` is 3 hits | |
| `o` | shift the note later, in pulses | |
| `r` `s` `t` | arpeggio shape (u d ud du co di codi), length in notes, step in pulses | |
| `j` | per type: mx.synths mod 1–4 as `j<mod>!<value>` (`j2!50`: mod 2 at 50 %, 0–100, several per note; a bare `j50` is mod 1), drum, oilcan and clip decimate, synk timbre, hringir structure, annad harmonic, bilun shape (0–100), midi `j74!40` (CC 74 value 40, any CC, several per note), zassersby wavefold, einradda resonance, trom sweep, melodic position (0–100, wavetable and granular) | |
| `i` | filter cutoff (note = i+30); melodic, drum, clip and midi: DJ filter, below 0 low-pass, above high-pass (−100..100); zassersby FM low; trom width; synk color; hringir brightness; annad morph; bilun sweep (−100..100) | 0–105 |
| `k` | attack; zassersby FM high; hringir position; annad attack (−100..100); bilun repeat (1–16) | 5–2000 ms |
| `l` | release; trom decay; oilcan release; hringir damping; annad decay (10–4000 ms); bilun length (1–2000 ms) | 5–2000 ms |
| `h` | hold, in pulses (0 = the full note); gate on samples | |
| `w` | pan | −100..100 |
| `u` | sample rate | −200..200 % |
| `z` | reverb send | 0–100 |
| `Z` | delay send | 0–100 |
| `N` | glide | 0–1000 ms |
| `T` | tune (mx.synths, zassersby, einradda, trom) | −200..200 cents |
| `M` | trom mode (1–6 = A–F); thrir `M<slide>!<accent>` (`M1` slide, `M0!1` accent, `M1!1` both) | |
| `m` | LFO: `m<n>!<rate>!<shape>!<amount>`, until the next note (`m1!48!sin!50`, `m2!!sqr`) | |

Per instrument type:

- Drum: one hex digit per slice, `0`–`F`; `03` plays slices together.
- Oilcan: one digit per timbre, `0`–`6`; `03` plays timbres together.
- Annad and bilun with kit on: one digit per slot, `0`–`7`; `03` plays slots together. `j i k l` and `M`
  (the mode) on a note go to the slot that note plays. With kit off the pattern is notes, and they set the
  pitch. Turning the kit row on or off reads the instrument's patterns again.
- Clip: `0` (or any note) restarts the loop. An empty pattern is as long as the clip's loop (at the clip's
  BPM, as the bpm knob moves it), so the progress, follow actions and launches go round with the sound;
  with no clip loaded it is one bar.
- Everything else: notes and chords.

### MIDI import

CTRL+O on the Pattern screen; CTRL+O, ESC or TAB go back to the text.

- The files: `.mid` files and folders, starting in `data/zyxdrasil/midi/` (copy them there); it can go
  anywhere in dust. UP/DOWN choose, ENTER or RIGHT open, LEFT or BACKSPACE go up.
- Then the options (UP/DOWN pick, LEFT/RIGHT change, SHIFT for 4 bars at a time):
  - track: each track of the file with notes, split by channel when it has several, or all tracks;
  - from bar and bars: the whole track by default, up to 64 bars;
  - grid: 1/8, 1/16 (default), 1/16 triplets or 1/32;
  - velocity: off (default), or a `v` code on each note, in dB from the loudest.
- ENTER replaces the pattern's text and plays it; the bottom line says how many notes go in. CTRL+Z gets
  the old text back (then CTRL+S). BACKSPACE goes back to the files.
- What's written: a `#` line naming the file, then one line per beat (`p24`; `p12` in bars like 7/8), a
  blank line between bars. Notes snap to the nearest step; lengths are `-` holds and `.` rests. Notes that
  start together are one element (`c4e4g4`), as long as the longest of them; a note still ringing when the
  next starts gets `h` so it isn't cut.
- Drum patterns: notes 36–51 (C1–D#2 in most DAWs: a 16-pad layout) are slices `0`–`f`; oilcan: notes 36–42
  are timbres `0`–`6`; each hit is followed by rests. Other notes are left out, and counted. Clip patterns
  take no notes.
- Left out: tempo changes (the pattern plays at the project's tempo), pitch bend, CCs.
- norns: E2 picks, E3 changes, K3 opens and imports, K2 goes back (out, from the start folder). E1 and K1
  combinations stay the track's.

### Pattern settings

- Follow actions: action A and B (next, prev, first, last, again, any, other, jump to a row, stop, none), the
  chance of A, and how many times the pattern plays before acting.
- Islands: with no follow action, a pattern moves on to the next filled slot below it, and the last one in a
  run of filled slots wraps to the first. A pattern on its own repeats.
- Tempo at start: off, or the BPM to switch to when the pattern starts.
- MIDI (patterns with a MIDI instrument): program, bank MSB (CC 0) and bank LSB (CC 32). Programs count from 1
  (1–128), or from 0 (0–127) with Project settings > "MIDI programs from" set to 0, for synths that number
  them so. Only the number shown changes: what is sent and what is saved are the same. The setting is this
  norns', not a project's, as is "load last at start" (the last project saved or loaded is loaded when the
  script starts); both are in Project settings and in PARAMETERS > META.
- An optional summary line of the follow actions on the Pattern screen.

### Instruments

- Up to 255 instruments, numbered 01–FF, shared by any number of patterns.
- CTRL+LEFT/RIGHT browse; ENTER assigns the shown one to the pattern; CTRL+SHIFT+C clones to the next free
  number; on the name row, typing names it.
- CTRL+SHIFT+RIGHT shows a new instrument: the lowest free number (never edited and used by no pattern).
  Pressed again on that new one it takes the next free number above, CTRL+SHIFT+LEFT the next below. Like
  a clone it isn't assigned until ENTER.
- The header shows how many patterns use the instrument when it isn't the current pattern's.
- Changing the type and back restores that type's settings (until a restart).
- Changes reach notes already sounding.
- CTRL+Z takes back what a key or an encoder changed on the Instrument screen and its LFO page: a row's
  value, the type, the name, a knob's field, range or punch, a paste, an oilcan kit or a library
  instrument loaded, an LFO's setting. CTRL+Y or CTRL+SHIFT+Z brings it again. Each instrument has its own
  steps (up to 32); a held key, or the same key again on the same row within a second, is one step. They
  aren't saved, and are gone when another project loads. Not undone: which sample file is loaded.
- **Undo on the Sample screen** (CTRL+Z, CTRL+Y or CTRL+SHIFT+Z): the cursors, the kick under each, the
  normalize gain and what "detect onsets" and "grid of slices" did, up to 32 steps a sample. Picking another
  cursor, the zoom and mono (which makes another file) are no steps. Loading another file starts over.
- **Undo on the FX, AUDIO IN and AUDIO OUT screens** (the same keys), each with its own steps (up to 64): a
  row's value as it was before a key or an encoder changed it, and the cursor goes to that row. A change
  from a MIDI controller, the arc or PARAMETERS is no step, and the norns' own output level is none either.
- CTRL+ALT+C copies the whole instrument (name, type, settings, knobs, LFOs, the sample's path and
  cursors); CTRL+ALT+V pastes it over the shown one. Plain CTRL+C and CTRL+V do the same on every type but
  oilcan, where they are a timbre's. The copy is kept on this norns
  (`data/zyxdrasil/meta/instrument_clipboard.json`), so it can go into another project.
- After a row's label, in round brackets, is the letter that sets the row on a note. After its value,
  while the track at the cursor plays the instrument with another value, that value: `(900 ms)` a note's
  code, for as long as the note lasts; `{0.40}` a knob, moved or punched; `[-0.30]` the track's own send,
  pan or hold.
- Library (the top row): save the shown instrument under its name, or load a saved one into its number,
  in any project. Saved: type, settings, knobs, LFOs, the sample's path and cursors, oilcan timbres; in
  `data/zyxdrasil/instruments`. A name saved before, or loading over an instrument in use or edited,
  needs ENTER again. A missing sample is looked for as after a project load.
- `~` after a label: an LFO moves that field.
- norns: E2 picks a row, E3 changes it.

Settings most types share: volume, pan, filter, attack, release, hold (gate), mono release, glide, tune,
reverb, delay and flanger sends, "compressing" (drives the sidechain) and "compressible" (ducked by it).

Melodic, drum, clip and midi (its external input) have a DJ filter instead of a cutoff: one knob, off at 0,
low-pass below (LP 1–100 %) and high-pass above (HP 1–100 %), no resonance, as on the M8. Older instruments
keep their cutoff as the low-pass side, and a knob or LFO on their filter moves the DJ filter. Needs
SYSTEM > RESTART after the update.

| Type | Its own settings |
|---|---|
| mx.synths *(zxcvbn)* | 14 synths (polyperc, synthy, casio, icarus, epiano, toshiya, malone, kalimba, mdapiano, dreadpiano, aaaaaa, triangles, bigbass, supersaw), mod 1–4, sub |
| synk | model, timbre, color, ladder low-pass with resonance, attack, decay, sustain, release, glide. One voice: a new note fades the one before out (mono release) and glides from it. The models, and what timbre and color do: **saw square** (shape; saw to square), **fold** (fold amount; sine to triangle), **buzz** (how many harmonics; a second one detuned), **square sub** and **saw sub** (pulse width or saw shape; a square two octaves down below the middle, one octave down above it), **square sync** and **saw sync** (the second oscillator's tuning, up to 64 semitones; balance of the two), **3 saw, 3 square, 3 triangle, 3 sine** (the intervals of the second and third, −24 to +24 semitones), **3 ring** (the same, ring modulated), **swarm** (seven saws: spread; low cut), **fm**, **feedback fm**, **chaotic fm** (amount; interval of the modulator). Written with SuperCollider's own oscillators: the character of Braids' models, not their exact sound |
| hringir | one struck resonator: structure spreads the partials from harmonic to bell, brightness is the tone, damping how long it rings, position where it is struck. A hringir from a Zyxi project keeps its model, odd/even spread and polyphony, which are not shown or heard here |
| annad | mode (skin: six oscillators as partials of a drum head; liquid: the same, the pitch falling to the note from 4, 7, 12 or 24 semitones above; metal: six oscillators far apart, for hats and bells), spread, morph (sine, triangle, saw, square), harmonic, attack (below 0 a noise burst, 0 a click, above slow), decay, fold, a low-pass with resonance, glide. Kit on: eight slots, each with its own mode, spread, morph, harmonic, attack, decay, fold, tune, level and sweep; new, they are a kick, snare, closed and open hat, two toms, a clap and a bell |
| bilun | mode (click, beep, noise, data, zap, buzz), length, shape, sweep, repeat and spacing (a hit is up to 16 grains), crush, fault (how much a hit differs from the last). Kit on (as it is when new): eight slots, each with these and its own tune, level and pan |
| zassersby *(zxcvbn)* | LPG or sustain envelope, wavefold, FM low and high (ratio and amount), peak, aux envelope to wavefold, FM or pitch |
| einradda | range, saw, pulse and pulse width, sub (−1 oct, −2 oct, −2 oct 25 %), noise, ladder filter, resonance, envelope amount, keyfollow, drive, decay, sustain |
| thrir | saw or square, resonance, key follow (the cutoff moves with the note, along a slide too: at 100 % by as much as the note is above or below c3; 0 % at first, as a 303), envelope mod, decay, accent, slide and slide time, drive |
| trom | 6 modes, sweep (amount, up or down, speed), decay, width, LFO (triangle or square, speed), sample and hold |
| oilcan *(zxcvbn)* | 7 timbres per kit, decimate, release; kits saved and loaded (CTRL+O), timbres copied and pasted (CTRL+C, CTRL+V) |
| drum *(zxcvbn)* | up to 16 slices, BPM, rate, stretch, play through, gate, decimate, drive, compression, a kick under each slice |
| melodic *(zxcvbn)* | mode (sample, wavetable, granular), source note, gate, drive; start, loop and end markers (the loop plays back and forth); wavetable: position, cycle length; granular: position, grain size, density, spray, pitch spread |
| clip | BPM of the sample, decimate; loop start and end markers |
| midi *(zxcvbn)* | device (a norns MIDI slot), channel, timing, send cc (the notes' `j74!40` codes and the cc rows on/off), cc 1–4 each with a value, audio (off, in L+R: stereo); with audio on: filter, drive, pan, sidechain, reverb, delay and flanger sends |
| crow *(zxcvbn)* | outputs 1+2, 3+4 or Just Friends; gate, sustain |

MIDI instruments:

- cc 1–4: each row is a controller's number (off at first), and under it the value it is sent as (0–127).
  The value is a field like any other: a knob or an LFO moves it, and it is sent when it changes and
  when the instrument loads on a track. Past controller 127 the row reads "pitch bend" and then
  "aftertouch": the value then goes out as pitch bend (64 is no bend, 0 and 127 all the way down and up; in
  14 bits, so an LFO bends without steps) or as channel aftertouch. How far a bend goes is the synth's
  bend range. A row that stops being pitch bend sends "no bend" once.
- An LFO on a cc row runs on the norns itself, not in the engine: 50 values a second, sent only when the
  value changes. Its random shapes are its own, and `m` on a note changes it as it does the others.
- Timing: the instrument's notes, controllers and program changes go out up to 50 ms later than the norns'
  own sound, for a synth that is early next to it. Zyxi's timing goes sooner too; a norns can't send a
  message before it is made, so a Zyxi project's "early" loads as 0.

LFOs (CTRL+I on the Instrument screen; 1–4 or CTRL+LEFT/RIGHT pick one):

- 4 per instrument, one per field: target, rate in pulses (24 = 1 beat), amount in % of the range.
- Shapes: sine, triangle, up, down, square, random, smooth random, exponential up and down.
- Both ways or up only.
- Free (keeps running), retrig (restarts each note), hold (once, keeps the end) or once (once, then rests).
- Envelopes: the shape row goes on past the LFO shapes to AD, AHD and ADSR. They restart on every note, with
  attack, hold, decay and release in ms and sustain in %; ADSR lets go at the note's end (its hold, else its
  length in the pattern). One per LFO slot and per track, not per voice: a chord's notes share it.
- Amount −100..100 %: below 0 an envelope moves the field down, and an LFO's shape is turned over.
- `m` on an envelope: the rate is its decay in ms (`m2!120`).
- A code on a note keeps its own value: no LFO for that note. `m` on a note sets an LFO until the next note.

Knobs:

- 4 per track. The instrument chooses which field each knob moves (each type has defaults).
- Turned from PARAMETERS > TRACK n, MIDI maps, the Mixer's K1–K4 pages, the arc and E2/E3.
- Knob positions aren't saved with the project.
- Punch: under each knob's min and max on the Instrument screen is its punch value (the max until it is
  set). While the knob is punched, its field jumps there, at once, and back when it is let go: the grid's
  THROW held and a pad of rows 3–6 (knobs 1–4, column = track), or PARAMETERS > TRACK n > punch 1–4 mapped
  to a controller's button.

### Samples

Sample view (TAB):

- UP/DOWN (or `=` and `-`) zoom; CTRL+LEFT/RIGHT pick a cursor; LEFT/RIGHT move it, SHIFT for big steps.
- SPACE listens (clip: loops until you leave).
- norns: E2 moves the cursor, E3 zooms, K2 goes to the next cursor, K3 listens.
- CTRL+B opens a list of what can be done to the sample: UP/DOWN pick a row, ENTER does it and closes the
  list, ESC or CTRL+B close it (norns: E2 picks, K3 does, K2 closes). Its rows are normalize and mono, and
  for a drum also detect onsets, grid of slices and save cursors.
- Normalize: a gain that brings the sample's peak to 0 dB, saved with the instrument (the file isn't
  changed). The header shows `n/` before the name while it's on, and the list shows the gain; done again,
  it is off.
- Mono makes a stereo sample mono: a copy with the left and right sides' average, in the audio folder's
  `zyxdrasil/mono`, takes the file's place in the instrument (the file itself isn't changed). Cursors,
  markers and kicks stay, and a normalized sample is measured again. A mono voice takes about half the CPU
  of a stereo one (measured on a norns: drum 48 % less, with stretch 52 %, melodic 44 %, clip 35 %).
  Mono on the copy goes back to the stereo file. Two sides that are each other's opposite cancel out.
- Drum: up to 16 cursors, kept in time order. ENTER splits a slice; BACKSPACE deletes a cursor. In the
  list of CTRL+B: grid of slices makes equal slices (as many as the instrument's "slices"), detect onsets
  finds them (also K1+K3), save cursors keeps them next to the sample. E1
  sets a kick under the slice; the kick's sound is in PARAMETERS > KICK *(zxcvbn)*.
- Loading a drum sample by hand asks for automatic or manual slicing.
- Melodic: start, ping (loop start), pong (loop end) and end markers *(zxcvbn)*.
- Melodic as a wavetable (mode: wavetable): the file is read as a row of single cycles, 256, 512, 1024 or
  2048 frames each ("cycle length"; 2048 is the size Serum's tables use). "position" picks the cycle, and
  between two cycles their mix sounds. With the source note at C4 a note sounds at its own pitch. A stereo
  file stays stereo. High notes of a bright table alias, as a sample does when it is played far above its
  own pitch.
- Melodic in grains (mode: granular): short grains of the file around "position", between the start and end
  markers. Grain size is 10–500 ms, density 1–100 grains a second, spray scatters the grains around the
  position (100 %: over the whole stretch), pitch spread is how many semitones a grain may be off. A note
  has four grains at most: where size × density is above 4 it gets no thicker. A note of grains takes about
  one and a half times the CPU of a sample note.
- The position is `j` on a note (0–100), and a target for knobs and LFOs, which move it while a note sounds.
  The sample view shows it as a dotted line, and a wavetable's cycles as marks along the top once zoomed in.
- Clip: start and end markers, moving on a 1/16 grid at the clip's BPM (SHIFT: a beat); the end can also sit
  on the file's end. The header shows the loop's length in beats at the clip's BPM, with `~` when it isn't
  whole 1/16s (markers from before, or a BPM changed since: moving a marker snaps it). Moves are heard at
  once. An empty pattern's loop on the grid runs free; off the grid it restarts each time the pattern
  starts again, so the two can't drift apart.

Recording (CTRL+R):

- Source: the norns inputs, what the norns plays (resample), or one track alone ("track stereo", "track
  mono", and a row for which track; the selected one at first): at its volume, without the reverb, delay
  and flanger it sends to and before the sidechain. A track take is made in the engine and read in for the
  trim page, which takes a moment; it has no meters (the Mixer shows the track's level). MIDI and crow
  tracks have no sound to take.
- Start now, on the next launch (it then starts and stops like a queued pattern), or at "pattern end":
  where the pattern of the recorded track (a track source) or of the selected track starts again, and it
  stops there too, so the take is whole rounds of that pattern. A track that plays nothing: the next bar.
- Level −24..+12 dB, also while recording, with meters that show clipping. Up to 60 s.
- Metronome (Project settings, saved with the project): off, on or count-in, and its level. A click on each
  beat of the norns clock while armed and recording, higher on the bar's first beat; count-in gives a take
  that starts now 4 clicks first. Off for resample sources, which would record it. Needs SYSTEM > RESTART
  after the update.
- Then trim with start and end markers, listen (SPACE), and keep it (ENTER) or throw it away (BACKSPACE).
  Kept takes go to `audio/zyxdrasil/recordings`.

File picker (CTRL+O):

- UP/DOWN choose; RIGHT or ENTER open a folder or listen; LEFT or BACKSPACE go up; hold ENTER to load.
- Sample chains: M marks a file (its number in the chain shows on the right; M again takes the mark away),
  CTRL+A marks all in the folder, ESC none. With two or more marked, hold ENTER writes them one after the
  other, in the order marked, as one file in the audio folder's `zyxdrasil/chains` and loads it. A drum
  gets a cursor at the start of each (16 at most), so they are its slices. The chain is at 48 kHz, in
  stereo when one of its files is, and 30 minutes at most. Marks stay while you go through folders.
- The project's own samples are at the top; it can't leave the dust folder.

### Tracks

Track screen (CTRL+J), also in PARAMETERS > TRACK n:

- Volume (`v`), mute, mute group (1–10), probability (`q`), note (`n`), transpose (`y`).
- Scale mode (chromatic or any norns scale) and root note: notes are moved into the scale *(zxcvbn)*.
- Activated retrig and retrig hold (drum tracks): while held, each hit retriggers that many extra times.
- Repeat 1–6: the lengths of the grid's beat repeats (defaults 1, 1/2, 1/3, 1/4, 1/6 and 1/8 beat).
- Decay: each repeat this many dB quieter than the last (0–24, off by default; gone at -60 dB).
- Pitch: each repeat this many semitones higher or lower than the last (-12 to +12, off by default).
- Own reverb send, delay send, flanger send, pan and hold: each reads "inst" at first, and the instrument's
  value is used. Moved up from there (by hand or a mapped controller), the value stands in for that field
  of whatever instrument plays on the track, through every pattern, and is saved with the project.
  BACKSPACE (or all the way down) gives "inst" again. Nothing is written into the instrument. A code on a
  note (`z`, `Z`, `w`, `h`) still has that note; a knob on the same field has it from when it is turned
  until the track's next pattern starts; a throw is on top. A mapped controller's lowest value is "inst".
- BACKSPACE sets any row back to its default.

### Mixer and audio

Mixer (CTRL+L):

- Strips for tracks 1–8, the audio input and the output, with level meters.
- LEFT/RIGHT pick a strip, UP/DOWN change it, SHIFT for big steps.
- Quick keys: 1–8 raise tracks 1–8, Q–I lower them; 9 and O the input; 0 and P the output.
- TAB pages through volume and knobs 1–4.
- M or CTRL+M mutes, SHIFT+M solos.
- norns: E2 picks a strip, E3 changes it.

AUDIO IN (ENTER on the in strip):

- Stereo: one set of settings for both sides (the pan is a width). Off, and its Mixer strip hidden, while an external instrument runs.
- The inputs are heard only through here (or an external instrument's track): the norns's own monitor
  (SYSTEM > LEVELS > monitor) is held silent while zyxdrasil runs, so the in strip at −∞ is silent and the
  input is never heard twice. The monitor setting comes back when the script stops.
- Level (−60..+6 dB, then off), width or pan.
- Ducks the mix (drives the sidechain) and ducked by the sidechain.
- Reverb, delay and flanger sends, which work while stopped.

AUDIO OUT (ENTER on the out strip, or CTRL+L on the Mixer), with everything on the whole mix, as in Zyxi
(there is no separate MASTER FX screen any more):

- The norns output level (system level, not saved).
- DJ filter: cutoff, resonance, type.
- Limiter: on or off, ceiling, release.
- Sidechain: amount, threshold, level, attack, release.
- EQ: low, mid, mid frequency, high.
- Low boost and tape slow.

On these screens and the FX screens: UP/DOWN select, PAGE UP/DOWN 4 at a time, LEFT/RIGHT change (SHIFT: ten
steps), `+` and `_` one step, BACKSPACE back to the default.

### Effects

- **Reverb** (FX screen): decay, predelay, shimmer, damping, input lowpass and highpass, diffusion, tail
  density, modulation. Runs only while something sends to it.
- **Tape delay** (FX screen): time in steps of 1/16 beat, feedback time *(zxcvbn, level fixed)*.
- **Flanger** (FX screen): rate, depth, delay, feedback (below 0 sounds hollow), stereo width, level. Runs
  only while something sends to it.
- **FX throws**: the throw levels for delay (default 100 %) and reverb (default 50 %), used while K2/K3 or a
  grid throw pad is held.
- **Sends** per instrument (and `z`, `Z` per note), and on the audio input.
- **Sidechain ducking**: instruments set to "compressing" duck those set to "compressible" *(zxcvbn)*.
- **DJ filter** (AUDIO OUT): cutoff below 0 is low-pass and above 0 high-pass; resonance; type lp/hp,
  lp/notch or notch/hp; CTRL+SHIFT+LEFT/RIGHT jump between full low-pass, off and full high-pass.

### Playing live

- Play and stop: CTRL+ENTER, K1+K3, grid SHIFT+PLAY, or MIDI start and stop from a chosen device
  (PARAMETERS > MIDI) *(zxcvbn)*.
- Queue slots, rows and marked slots; empty slots queue a stop; the grid's stop row stops a track (with SHIFT held).
- Launch quantize: pattern end, none, or 6, 12, 24, 48, 96, 192, 384 or 768 pulses.
- Follow actions, islands and pattern tempo (see Pattern settings).
- Tempo 1–300 BPM in Project settings (SHIFT+LEFT/RIGHT: 10 BPM at a time).
- Swing: off; 16th at 58, 67 or 75 %; 8th at 54, 58, 63, 67, 71 or 75 %.
- Mute, solo and mute groups.
- Beat repeat (grid) and retrig hold (grid, Track screen).
- FX throws: K2/K3, the grid, and from the keyboard on any screen: ALT+SHIFT+1–8 open that track's reverb
  send, ALT+SHIFT+Q W E R T Y U I its delay send, for as long as the key is held; several can be held.
- Knob punches (grid, mapped controller) and the lap timer (Project screen).
- Knobs, from MIDI, the arc, the Mixer and the encoders.

### Saving

- **Track volume down to −inf.** The bottom of a track's volume (below −47.9 dB) is off: it reads "-inf dB" and
  the track makes no sound at all, whatever its instrument's volume. The lowest pad of a Launchpad or grid
  volume column is that. MIDI and Crow out are not sound of the engine: their velocity and level go on as before.
- **Update** (Project settings > "update zyxdrasil", or PARAMETERS > META): the script's newest version, by
  Maiden's own `maiden project update zyxdrasil`, the same step as the update button of Maiden's project
  manager (a pull from where the script was installed). It runs in the background and says what came of it:
  up to date, updated (then load the script again; restart the norns when the engine changed), or what Maiden
  said went wrong. Nothing reloads by itself. Not while it plays. Projects, instruments and samples are in
  `dust/data` and `dust/audio`, which it does not touch. Files changed by hand in the script's own folder make
  the pull fail: Maiden then says so.
- The load list has the projects saved or loaded on this norns first, the last used at the top, then the
  rest by name.
- **Autosave** (Project settings, on by default): while the transport is stopped and nothing was touched for
  3 seconds, the project is written to a recovery copy, at most every 30 seconds and only after a key, an
  encoder or a norns key was used. It is never written while it plays (a write holds the script for a
  moment): it comes at the next stop. The copy is beside the projects and never over one. If the script
  starts and finds one, it says so; Project settings > "recover unsaved work" (ENTER twice) loads it as the
  project it was a copy of. A save, a load or a new project takes the copy away.
- Projects by name in `data/zyxdrasil/projects/<name>/`: `project.json`, `patterns/`, `instruments/`. Samples
  stay where they are; the project keeps their paths. Samples that aren't there after a load, a bundle or a
  merge are looked for by file name under `dust/audio`, `dust/data/zxcvbn` and the project folders (best
  folder match; a tie stays missing). The message says how many were found and how many are still missing
  ("NAME: found 3, 1 missing"); one still missing shows as "missing <file>" on the Instrument screen; the console lists
  each. Saving keeps the new paths.
- Quick save (CTRL+S on the Project screen); save as (letters, 0–9, `-` and `_`; a taken name needs ENTER
  twice); load (ENTER twice).
- Bundles: a project zipped with its samples and their cursor files, made in the background, in
  `data/zyxdrasil/bundles`. Loading one unpacks it into its own project; a name already taken by another
  project loads as `name-2`.
- PARAMETERS > META > load default on startup: opens the last project when the script starts.
- New project (ENTER twice): no patterns, instruments, slots or row names, and no name yet; the settings stay.
- Template: ENTER on the row, then pick a saved project. From then on "new project" opens a copy of it
  (its settings too) with no name, so the first save asks for one and the template is never written over.
  BACKSPACE on the row: none. Kept on this norns (`data/zyxdrasil/meta/template`).
- Save all instruments (ENTER twice; the row shows how many): every instrument the project keeps (edited,
  named or assigned) goes into the instrument library (`data/zyxdrasil/instruments`), as the Instrument
  screen's save does one. One without a name is named `<project>-NN` (`zyx-NN` before the first save), on
  the instrument too; two with the same name: the later is saved as `<name>-NN`. Library entries with the
  same name are replaced (the first ENTER says how many).
- Clean up (ENTER twice; the row shows what goes, "5 pat 3 inst"): deletes every pattern in no slot, then
  every instrument that no remaining pattern uses and no track has loaded (a track's loaded instrument
  plays its patterns without one, so it stays). No undo, and the Project screen's undo list and clipboard
  are emptied; the saved project still has them until the next save, so loading it brings them back.
- Merge: pick a saved project, or a zxcvbn PSET from `data/zxcvbn`, to bring into the open project.
  - Comes along: the block of rows from the source's first filled slot to its last (all 8 tracks), its
    patterns, the instruments they use and its row names. Patterns and instruments get the lowest free
    numbers. Follow-action jump rows move with the block, and identical instruments are copied, not shared.
  - Stays behind: every setting (tempo, launch quantize, swing, mixer, effects, MIDI maps) and the track
    settings. Patterns in no slot stay behind too. Samples aren't copied: instruments keep their paths.
  - Placing: the block is a box on the Project screen. UP/DOWN move it, SHIFT+UP/DOWN jump to the next place
    it fits, ENTER puts it in, ESC cancels (norns: E2/E3, K3, K2). It fits only on empty rows with an empty
    row above and below, so songs don't run into each other; elsewhere the box blinks.
  - A zxcvbn PSET is one row: its tracks 1–8 with text, each with an instrument from that track's settings.
    Tracks 9 and 10 and softcut tracks are left out; dx7 becomes einradda and w/syn thrir (only the volume
    carries over), Just Friends becomes crow's "jf" outputs. `pattern a` lines become `phrase a`. The MIDI
    device is left for you to pick. zxcvbn's movers (`m` codes) do nothing here.

### Controllers

Grid (16 × 8):

```
         1  2  3  4  5  6  7  8 | 9    10-14  15     16
   1     slots, tracks 1-8      | row    .    SHIFT  PLAY
   2     slots                  | row    .    MARK   GO
   3     slots                  | row    .    THROW  UP
   4     slots                  | row    .    KNOB   DOWN
   5     slots                  | row    .    MIXER  .
   6     slots                  | row    .    NOTE   .
   7     mute T1-T8             | stop T1-T8
   8     solo T1-T8             | retrig hold T1-T8
```

- SHIFT, PLAY and the page buttons (KNOB, MIXER, NOTE) are in the same place on every page. A page button
  goes to that page; the lit one goes back to the launcher. SHIFT+PLAY plays and stops.
- Rows 1–6 are the rows the Project screen shows; UP and DOWN scroll it (held, they keep going).
- Tap a slot to queue it; hold MARK and tap to mark it; GO queues the marks; column 9 queues the row.
- Lit: playing bright, queued blinking, marked half, holding a pattern dim.
- SHIFT held: the slots are beat repeats (column = track, row = repeat 1–6).
- Stop: hold SHIFT and tap a track's stop pad, so it isn't hit by accident; a tap alone shows a hint.
- THROW held: slot row 1 is delay throws, row 2 reverb throws, rows 3–6 punch knobs 1–4 (column = track).
- A hold (MARK, THROW, a throw, a repeat, retrig) ends when you let go, even if the page has changed since.

Grid note page (NOTE):

```
         1 ... 12     | 13        14        15     16
   1     notes        | velocity  track 1   SHIFT  PLAY
   2     notes        | 127 at    track 2   .      .
   3     notes        | the top,  track 3   .      OCT up
   4     notes        | 1 at the  track 4   KNOB   OCT down
   5     notes        | bottom    track 5   MIXER  .
   6     notes        |           track 6   NOTE   .
   7     notes        |           track 7   STAG   .
   8     notes        |           track 8   ORTH   .
```

- ORTH: each row is an octave, C to B, the top row highest (8 octaves, C1 at the bottom). STAG: like a piano,
  a row of sharps over a row of naturals (4 octaves, C2 at the bottom). The column is the note in both.
  OCT moves them all an octave. Layout, velocity and octave are saved with the project.
- Drum and oilcan tracks: rows 1–2, columns 1–8 are the pattern digits 0–F (oilcan 0–6), each a hit.
- The pads play the selected track (column 14, or CTRL+1–8) with its instrument, transpose and scale. A note
  lasts while its pad is held (annad, bilun, hringir, trom, crow and clip play one beat).
- Velocity: a fader, 127, 111, 95, 79, 63, 31, 15, 1; it plays as `v` in dB (127 = 0 dB, 63 = −6 dB).
- Lit: C bright, notes in the track's scale dim, held pads full.

Grid knob page (KNOB):

```
         1 ... 12     | 13   14        15     16
   1     knob 1       | .    track 1   SHIFT  PLAY
   2     knob 2       | .    track 2   .      .
   3     knob 3       | .    track 3   .      .
   4     knob 4       | .    track 4   KNOB   .
   5     volume       | .    track 5   MIXER  .
   6-8   .            | .    track 6-8 NOTE   .
```

- Knobs 1–4 of the selected track (column 14, or CTRL+1–8), the same knobs as the arc, the Mixer and MIDI:
  12 steps, 0 % at the left, 100 % at the right. A tap sets the knob there; the screen shows what it did.
- Volume: −48, −36, −27, −21, −16, −12, −9, −6, −3, 0, +3, +6 dB.
- SHIFT held: the two end pads move a knob one step (1 %) or the volume 0.5 dB down or up.
- Lit up to the live value, the pad at the value bright; a knob with nothing to do on this instrument is dark.

Grid mixer page (MIXER):

```
         1 ... 12     | 13   14   15     16
   1-8   T1-T8 volume | .    .    SHIFT  PLAY (rows 1, 4-6 of column 15 as on every page)
```

- The volumes of all 8 tracks, each row like the knob page's volume row (12 steps, SHIFT + end pads 0.5 dB).
- A muted track's row is dim.

Arc: rings 1–4 turn knobs 1–4 of the selected track (one turn is the whole range); pressing a ring shows what
it controls.

Launchpad Pro (the first one; `lib/launchpad.lua`). Plug it in and it is taken over: no MIDI slot is needed, and
it is left alone as a note input. The norns lists its three USB ports as "Launchpad Pro 1", "2" and "3"; the
script uses the second (PARAMETERS > LAUNCHPAD > port, or Project settings, says another). It runs beside a grid:
marks, launches and the cursor are shared. When the script ends the Launchpad is its own again.

```
            ▲     ▼     ◄     PLAY  Session Note  Device User
  Shift     slots: tracks 1-8 across, the screen's six rows down   ►  launch the row
  Click     slots                                                  ►
  Undo      slots                                                  ►
  Delete    slots                                                  ►
  Quantise  slots                                                  ►
  Duplicate slots                                                  ►
  Double    mute T1-T8                                             .
  Record    solo T1-T8                                             .
            RecArm Track Mute  Solo  Volume Pan   Sends  Stop
```

- A slot pad launches its slot (an empty slot stops the track; a slot that waits is taken back) and moves the
  screen's cursor there. ► launches the row on all 8 tracks. The upper six rows of pads are the six rows
  the Project screen shows, as on the grid. ▲ ▼ scroll both; scrolling on the norns moves the pads too.
- Row 7 mutes and unmutes its track (orange: it sounds, grey: muted); row 8 solos it (yellow: soloed).
- Lights: white a pattern (grey when the track is muted), green and pulsing the one that plays, blinking white
  one that waits or is marked, blinking red a stop that waits.
- Shift + PLAY (the button left of Session): start, stop.
- Shift held: a pad marks its slot. Click launches the marks; with none, the slot under the cursor.
- Undo: the launches that still wait are taken back. Quantise: the next launch quantize (Shift: the one before).
- Double held: rows 1–6 are beat repeats 1–6 of the pad's track, while the pad is held.
- Sends held: row 1 delay throws, row 2 reverb throws, rows 3–6 punch knobs 1–4, while the pad is held. A
  harder hit throws more and punches further (a hit of 100 or more is all of it).
- Record Arm, Track Select, Mute, Solo or Stop held, with any pad of a column: retrig hold (drum tracks, while
  held), pick, mute, solo, stop that track. Shift + Stop stops every track.
- **Note** plays the selected track, a harder hit louder: each row a fourth above the one under it, the root
  pink and the track's scale white (no scale: every C pink). Drum and oilcan tracks: the lower left 4 × 4 are
  the digits 0–F, the lowest row first. ▲ ▼ shift an octave; the ► buttons pick track 1–8, from the top.
- **Device**: columns 1–4 are the selected track's knobs, column 5 its volume, columns 6–8 the delay, reverb
  and flanger sends of the instrument it plays (the instrument's own values, for every track that plays it).
  The ► buttons pick the track.
- **Volume**: the volumes of tracks 1–8, a column each: −48, −27, −16, −9, −6, −3, 0, +3 dB.
- **User**: the effects on the whole mix, a column each: DJ filter, its resonance, delay time (1/16, 1/8,
  dotted 1/8, 1/4, dotted 1/4, 1/2, dotted 1/2, 1/1 at the tempo), delay feedback, repeat tone, reverb decay
  (0.4–60 s), shimmer, flanger level. A pad sets the value; with Shift held, only while the pad is down.
- Device, User and Volume pressed again go back to Session. ◄, Pan, Delete, Duplicate and Record do nothing.
- Settings (PARAMETERS > LAUNCHPAD and Project settings; kept out of projects): note velocity, throw velocity,
  the DJ filter column (both from the middle, low-pass only, high-pass only) and the port.

MIDI:

- Map any param, including the knobs and track settings (PARAMETERS > MAP) *(zxcvbn)*.
- **MIDI learn on the row** (CTRL+SHIFT+M, from Zyxi): on a row of the FX, AUDIO IN, AUDIO OUT or Track
  screen, on a Mixer strip (what the strip shows: volume or a knob; in and out: the level) or on a knob's row
  of the Instrument screen (that knob of the selected track). The next controller that moves is mapped to it.
  On a row that is mapped already, CTRL+SHIFT+M takes the mapping off. ESC or leaving the screen ends the wait.
  The mapping is the norns' own: it shows in PARAMETERS > MAP, where its range can be set. A controller that
  was on another setting leaves that one. A level learned this way (a track's volume, the output level, the audio
  in level, the metronome level) ends at 0 dB: the controller all the way up is 0 dB, not the +6 or +12 dB the
  setting goes to by hand. That is only where it starts: PARAMETERS > MAP sets the range to anything, and a
  mapping made there is over the whole range.
- MIDI feedback (Project settings): mapped knobs send their value back, for motor faders and LED rings.
- MIDI instruments play notes, CCs and program and bank changes on any of the norns's 16 MIDI slots.
- **External instruments**: a MIDI instrument's audio setting (in L+R) brings the synth it plays back in on
  the norns inputs, in stereo, through its track like any other voice: volume, mute and solo, the meter,
  filter, drive, pan, sends, sidechain, LFOs and knobs, FX throws. Volume is then the input's level, and the
  velocity follows only the note's `v`. The input runs while the instrument is loaded on the track, playing or
  stopped (stop all leaves it on, so tails come through). Meanwhile the Mixer's audio in is off (its strip
  is hidden), so the synth is heard once.
  Needs SYSTEM > RESTART after the update.
- MIDI notes in from a chosen device play the track of the same channel (1–8) *(zxcvbn)*.
- MIDI start and stop in *(zxcvbn)*.
- Devices plugged in later show up without a restart.

crow and Just Friends: the crow instrument plays outputs 1+2 or 3+4 (pitch and envelope), or Just Friends
over i2c *(zxcvbn)*.
