- DONE: implement MIDI program change, should be per pattern and only sends when the pattern plays the first time. If it is dequeued and requeued then it sends the program change again. It is only avaialble when a MIDI instrument is assigned to the pattern. 
- FIXED: Oilcan load kit doesnt work
- FIXED: If i touch E2 then it flashes the Oilkit selection screen if I have one instrument with oilcan selected and have pressed CTRL+O in the instrument screen

- DONE: I need a "copy timbre" and "paste timbre" function for oilcan, like was avaialble previously. (Instrument screen: CTRL+C, CTRL+V)

- DONE: I need to be able to clone a pattern

- DONE: press SHIFT + CTRL + BACKSPACE it permenantely deletes a pattern.

- DONE: clone instrument!

- DONE: CTRL+SHIFT+RIGHT = unused pattern

- DONE: Revise reverb again... doesnt sound that good for pads lol

- DONE: FX settings with CTRL+K for second time 

- DONE: add master out level in Mixer (OUTPUT level in the LEVELS menu that is default for Norns)
- DONE: Add control for audio in AMPL/R for mixer view (found in params_audioin())

 - DONE: Add syncussion clone into TONIC slot.

 - DONE: CTRL+R in DRUM or MELODIC clades opens up a recording menu. Can record directly from input, either mono or stereo. ENTER enables recording, ENTER stops it again. After recording you can choose start and stop for trimming and then assign it to the clade.

 - DONE: unify control for melodic, drum and recording sample view and adjustment. NEW mapping:
 CTRL+RIGHT/LEFT changes which cursor it is
 SHIFT+RIGHT/LEFT changes the location in big steps
 RIGHT/LEFT changes the location in small steps

- DONE: add help screen that shows the shortcodes when user presses ctrl+H in the pattern screen.

- DONE: MIDI device hot plugging not available, even if I plug in a midi device after starting script and adding it via Norns SYSTEM it doesn't show up as a device in the script. Check feasability but don't do any code changes. 




- DONE: grid layout (16x8)

          1  2  3  4  5  6  7  8 | 9    10-14 15     16
   1      slots, tracks 1-8      | row    .   .      UP
   2      slots                  | row    .   .      DOWN
   3      slots                  | row    .   SHIFT  PLAY
   4      slots                  | row    .   MARK   GO
   5-6    slots                  | row    .   .      .
   7      mute T1-T8             | stop T1-T8
   8      solo T1-T8             | retrig hold T1-T8

   slot          tap: queue it (an empty slot queues a stop); the screen cursor goes there.
                 Hold MARK + tap: mark/unmark. Lit: playing 15, queued blinks, marked 8, holds a pattern 3.
   row launch    column 9: queue that row on all 8 tracks.
   mute          lit = playing (not muted), off = muted.
   solo          lit = soloed.
   stop          stop the track at the next launch. Dim while it plays, blinks while queued.
   retrig hold   held = the drum track's retrig hold.
   UP/DOWN       scroll one row, held keeps scrolling.
   PLAY          start/stop, only with SHIFT held (PLAY alone shows "hold SHIFT + PLAY").
   GO            queue the marked slots.
   hold SHIFT    the slot pads (columns 1-8, rows 1-6) become beat repeats:
                 column = track, row = that track's repeat 1-6 (Track screen, CTRL+J, in pulses;
                 defaults 24 12 8 6 4 3 = 1, 1/2, 1/3, 1/4, 1/6, 1/8 beat).
                 Hold a pad: the track repeats the slice its playhead is in. The pattern keeps
                 running underneath, so letting go picks up exactly where it would have been.
                 The repeat pads stay while one is held, so letting go of SHIFT doesn't end it.
                 Two pads on one track: the last pressed plays.
                 Lit: dim while the track plays, off when idle, bright while held.

- DONE: arc: rings 1-4 = knobs 1-4 of the selected track (lib/garc.lua). Turn moves the knob
  (one turn = whole range, from the live value). Press shows what it controls ("T3 K2 cutoff: 1.2 kHz");
  held, it follows the turning. Ring = live value, 7 to 5 o'clock; dotted ring = the knob does nothing.
  Check on hardware: TURN (deltas per turn) and whether the arc has push buttons.

- DONE: MIDI feedback (Project settings, CTRL+U; saved with the project; lib/midifb.lua). Knob 1-4 params
  mapped in PARAMS > MAP send their live value back on the mapping's device/channel/CC: after pattern
  starts, instrument loads, arc turns, norns edits. Not while the controller itself turns the knob.
  Mappings with norns's own echo on are skipped. LFOs are not sent (they run in the engine).

- DONE: instrument types reordered (Schema.type_order): mx.synths, einradda, thrir, zassersby, infinite pad,
  mx.samples, oilcan, trom, drum, melodic, midi, crow, jf. Type numbers unchanged, so projects still load.
- DONE: thrir (type 13, was wsyn; old wsyn instruments load as thrir): a TB-303-style mono bass. Saw/square
  into a ladder filter, env mod, decay, accent level, slide, slide time, drive. Per note, like the 303's
  step switches: M<slide>:<accent>, each 0/1 (M1:1 both, M1 slide, M0:1 accent). Slide glides in from the
  note before (no new envelopes); accent uses the instrument's accent level. Needs SYSTEM > RESTART.
- DONE: thrir and einradda clicked at the end of every note (the voice was freed before the limiter's
  5 ms lookahead had played out): they are freed 30 ms after their envelope ends. Needs SYSTEM > RESTART.
- DONE: thrir slides, like the 303 (and the Stepper Acid): M1 on a note slides into it from the note
  before, which is held into it whatever the hold (track:thrir_slide_gap looks ahead in the pattern; not
  across a rest). The volume holds while a note is held, so a slide chain stays loud; decay is the
  filter's only (accent shortens it); a note fades out over 12 ms. Needs SYSTEM > RESTART.
