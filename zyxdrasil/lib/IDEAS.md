# zyxdrasil ideas

- ON ICE (2026-12-09): render a project to a stem bundle, like the Dirtywave M8 render. One .wav per track,
  plus master, with the patterns played in the order the Project view gives.
  Feasible as a real-time render only: sequencing lives in the Lua clock, so no faster-than-real-time/NRT render.
  What exists:
    - every track already has its own stereo bus in the engine (bus1-bus10, Engine_zyxdrasil.sc); most synths
      write to it via \outtrack, but today it only feeds the mixer meters
    - recording = one small SynthDef with DiskOut per track bus + master, all started in one server bundle so the
      files are sample-aligned; 9 stereo files at 48 kHz/24-bit is about 2.6 MB/s (~160 MB per song minute)
    - transport_pulse / launch quantize give a clean start: reset, launch, start recording on the same pulse
  What needs work:
    - track buses are a meter tap, not a stem: no reverb, delay, master compressor or sidechain ducking
    - inconsistent levels: sample players (slice0/slice1/playerInOut) send snd/10 before volume, other synths
      send after volume; make every synth send the same post-volume signal
    - oilcan and mx.samples never write to the track bus (their mixer meters are probably dead too)
    - MIDI and crow tracks make no audio, nothing to render
    - shared reverb/delay: either render reverb.wav + delay.wav as extra stems (cheap), or one pass per track
      soloed recording the master (exact incl. ducking, 8x the song length)
    - no fixed song order like M8 song rows: follow actions decide the next pattern (chance/any/other are
      random), so a render is one take of live playback. Needs a start (row 1 or SPACE marks), an end (all
      tracks stopped, plus a max length in bars as a safety) and a few seconds of tail
    - optional "song mode" (all tracks step down one row together) if exact M8 behaviour is wanted
    - CPU glitches get recorded; engine changes need SYSTEM > RESTART
  Files: in the project folder (roadmap step 8), e.g. <project>/render-<date>/T1-<instrument>.wav ... master.wav,
  so this fits after step 8.

## DONE (2026-12-10): SH-101-style synth clade, built as einradda (type 2, the old dx7 slot)

Saw, pulse (width), sub (-1 oct, -2 oct, -2 oct 25%) and noise into MoogFF, one ADSR for filter and amp,
range 16'-2', key follow, drive, glide, bend (live, also on zassersby; T shortcode in cents). One voice per
note, mono through mono release (default 10 ms; 0 = poly). No built-in LFO: the instrument LFOs do PWM and
vibrato. Near full resonance a sine at the cutoff stands in for self-oscillation (MoogFF hardly rings).
Later, if needed: a persistent voice per track for true legato (no envelope retrigger).

## DONE (2026-12-17): envelopes in the LFO slots, like the M8's mod slots (AD, AHD, ADSR on the shape row)

Each of the 4 LFO slots gets a type: LFO (as now), AD, AHD or ADSR (release from the note's end). Restarts on
every note and moves its target by its amount: filter envelopes on samples, pitch drops on trom.
About 250 lines: envelope shapes in the zlfo SynthDef (SYSTEM > RESTART), the LFO page shows
attack/hold/decay/sustain/release instead of rate and mode for an envelope slot, the track sends the note
length with each trigger, saving/loading, the m shortcode, help, FEATURES.md.
Limit: one envelope per track, not per voice (as the LFOs): chord notes share it, a new note restarts it.
