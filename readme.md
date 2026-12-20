# Zyxdrasil for Linux

**[Zyxdrasil](https://github.com/hallmar/zyxdrasil), the tracker for the norns sound
computer, on a Linux PC**, built on **monome/norns v3.0.2, untouched**
(`third-party/norns`), plus code written for this project. norns runs Zyxdrasil and
nothing else, and nothing goes to the internet.

## Install

On Ubuntu 24.04 or Linux Mint 22, on a 64-bit Intel or AMD PC: open a terminal (on Mint:
Ctrl+Alt+T), paste this line and press Enter. It downloads the newest release and installs
it with apt, which also brings what Zyxdrasil needs (SuperCollider, PipeWire's JACK
library, ...). The same line updates it.

```
cd /tmp && curl -fLO https://github.com/hallmar/zyxdrasil---Linux/releases/latest/download/zyxdrasil_amd64.deb && sudo apt install ./zyxdrasil_amd64.deb
```

Then start **Zyxdrasil** from the menu, or run `zyxdrasil` (`zyxdrasil --terminal`:
norns' Lua prompt in that terminal). For grids, arcs, crow and USB keyboards, add yourself
to two groups once, then log out and back in: `sudo usermod -aG dialout,input $USER`

Zyxdrasil comes in the package: a new version of it comes as a new package. Each release
has `SHA256SUMS-linux.txt` to check the download with.

## Build from source

On Ubuntu 24.04 or Linux Mint 22 (more in [BUILDING.md](BUILDING.md)):

```
linux/setup-deps.sh       # once: packages (apt), monome/norns, waf, libmonome
linux/build.sh            # into build/ (--debug: a debug build, below)
linux/zyxdrasil.sh        # the window; --terminal: norns' Lua prompt in the terminal
linux/tests/run.sh
linux/dev.sh [--debug] [--terminal]   # all three: build, test, run
linux/install.sh          # the DAW plugin and a menu entry, for a checkout
linux/make-release.sh     # the release files, into dist/
```

The home is `~/zyxdrasil` (or `ZYXDRASIL_HOME`): your projects, samples and settings, and
the logs (`norns.log`, `sclang.log`, `plugin_rack.log`, `daw_bridge.log`). Only one
Zyxdrasil runs at a time.

## Using it

The screen is on the left. On the right are the keys K1–K3 and the encoders E1–E3: click a
key, and drag a knob (Shift: finer, Ctrl: faster) or turn the mouse wheel over it. Over the
screen, the wheel turns E1, E2 or E3 by the left, middle or right third. K1 opens the norns
menu.

Zyxdrasil uses the keyboard itself (it's a tracker), so the norns keys are on **Left Alt**:

| Keys | Do |
|---|---|
| Alt + 1 2 3 | K1 K2 K3 |
| Alt + Enter / Space | K3 |
| Alt + Backspace | K2 (in norns mode, Esc too) |
| Alt + Q W, A S, Z X | E1, E2, E3 down / up (with Shift, 5 steps) |
| Alt + arrows | E2 (up / down), E3 (left / right) |
| Alt + Esc | norns mode on or off: the keys above work without Alt. The window title then ends in "· keys" |
| F10 | the screen only (kept for the next start) |
| F11 | full screen |
| F12 | the next colour |

Under the knobs:

| Control | Does |
|---|---|
| DSP, DROP (above K1) | how the sound keeps up. **DSP** is how much of each audio cycle the sound takes, the peak of the last second, for every program playing through PipeWire (not only Zyxdrasil). **DROP** counts dropouts, cycles that weren't ready in time, which you hear as clicks. Each lights up when it matters: DSP from 80 %, DROP for 5 seconds after a dropout. Click it to set DROP to 0, before a set for example. Each dropout also goes into `~/zyxdrasil/norns.log` with the time. Dropouts: a larger buffer (SYSTEM > AUDIO) gives the sound more time |
| INPUT | what Zyxdrasil's input hears, in turn: **MIC** your default input (a microphone or an audio interface), or the device picked in SYSTEM > AUDIO, **SYS** the sound of every other program (a video in the browser, a synth), **PLUG** the CLAP plugin picked in SYSTEM > PLUGIN (only while one is loaded), **OFF** nothing. A first start is OFF, so a laptop's speakers don't feed back into its microphone; after that your choice is kept. In SYS the other programs still play as before, so norns' input monitor stays silent meanwhile |
| PLUGIN | opens and closes the plugin's own window; with no plugin loaded, SYSTEM > PLUGIN to pick one. Lit while a plugin is loaded |
| OUT, MUTE | the output level (the MIX page's "output"): click or drag along OUT, or turn the wheel over it; double-click for 0 dB. MUTE silences it and gives it back |
| COLOR | the next colour: white, orange, green, blue |

**A CLAP plugin as an instrument.** Zyxdrasil can play one CLAP plugin (a synth, a drum
machine) from `~/.clap`, `/usr/lib/clap` or `/usr/local/lib/clap`, heard in its input as a
synth plugged into a norns. Pick it in SYSTEM > PLUGIN: K3 loads it and turns INPUT to
PLUG, and puts "virtual" into a free MIDI slot (SYSTEM > DEVICES > MIDI) for Zyxdrasil to
play it through. K3 again opens its window; "none" unloads it. The plugin runs in a
program of its own (`plugin_rack`): if it crashes, Zyxdrasil keeps running, the screen says
"plugin host stopped", then which plugin crashed and when ("Osirus crashed while
loading"), and the host starts again without it. A plugin that crashes as you pick it
leaves the one before it playing. Its settings are kept in `~/zyxdrasil/rack`.

**Zyxdrasil in a DAW track.** The package installs a plugin, `Zyxdrasil.vst3`,
`Zyxdrasil.clap` and `Zyxdrasil.lv2` (a checkout builds it into `build/daw-plugin/`, and
`linux/install.sh` links it where DAWs look). Put it on a track while
Zyxdrasil runs: the track's sound goes into Zyxdrasil's input (whatever INPUT says), its
MIDI to Zyxdrasil's "virtual" MIDI device, and Zyxdrasil's sound comes back into the track
instead of out of the speakers. When the DAW stops, all is as it was. Without Zyxdrasil
the plugin passes the track's sound through. It adds a DAW buffer and 128 frames of
latency, which the DAW is told. One track at a time: a second Zyxdrasil plugin gets no
answer while one plays, and passes its track through. Zyxdrasil's side is the DAW bridge
(`daw_bridge`), which matches the DAW's clock and rate to PipeWire's.

**Input device:** SYSTEM > AUDIO, MIC: what INPUT's MIC hears. **default** is your
desktop's default input; or pick a device by its name, such as a USB audio interface or a
synth with USB audio. Then **INPUTS** picks which two of its inputs (1-2, 3-4, ...), for a
device with more than two. Both apply at once and are kept. A device that is unplugged stays
picked: MIC is silent until it is back, then hears it again by itself.

**Buffer:** SYSTEM > AUDIO. APPLY restarts Zyxdrasil with it; the last line says what
PipeWire runs it at (another program can ask for a smaller buffer). The sample rate is
always 48 kHz, as on a norns; PipeWire converts for a sound card at another rate.

The window looks like a terminal, in white, orange, green or blue: COLOR, F12 or
SYSTEM > LOOK change it, and it is kept for the next start.

## A debug build

`linux/build.sh --debug` adds a virtual monome grid and arc, for working on Zyxdrasil
without the hardware. They aren't in a release, or in any build without `--debug`: their
code isn't built in (`linux/tests/run.sh` checks which kind of build it has). In a debug
build the column has GRID and ARC (F6 and F7 too), each a window of its own that norns
sees as a device on USB:

- **GRID**, "virtual grid": click a key to press it (held while the button is); drag
  across keys to play them in turn; right-click or Ctrl-click latches a key down, for
  chords, and again lets it go. 64, 128 or 256 under the keys picks its size (kept as
  `.vgrid-size`).
- **ARC**, "monome arc virtual", four knobs: drag round a knob to turn it (one turn of the
  mouse is a turn of the knob; Shift for finer), or turn the wheel over it; the right
  button pushes it.
- From Lua: `_norns.window_grid([open])`, `_norns.window_arc([open])` (open: true / false, or 1 / 0).

Each takes the first free slot, slot 1 if no other grid or arc is there. When its window
closes it gives the slot back, to a grid or arc on USB if one is plugged in, so real
hardware takes over where Zyxdrasil looks (patch 19; a release does this too, for slots
an earlier version saved).

## The layout

```
third-party/norns   monome/norns v3.0.2 (a submodule), never changed
patches/norns/      each change to norns, one purpose per patch, with a header saying why
src/window/         the window (SDL): norns' screen:sdl and input:sdl slots, the layout,
                    the colours, keys and mouse; a debug build's grid and
                    arc windows
src/standins/       the Pi's OLED and headphone-amp drivers, as nothing on a computer
src/home_we/        /home/we for Zyxdrasil's own paths (a library the launcher preloads)
src/audio/          the INPUT switch: a JACK client that plugs MIC, SYS or PLUG into
                    norns' input
src/rack/           the CLAP plugin host (its own program), and norns' link to it
src/bridge/         the DAW bridge (its own program): the DAW plugin's sound and MIDI into
                    norns and back, its clock matched to PipeWire's
src/plugin/         the DAW plugin (VST3, CLAP, LV2), made with DPF
src/shared/         what the plugin host and the DAW bridge share: norns' MIDI port
src/grid/           a debug build's virtual grid and arc: monome's serial protocol from the
                    device's side, over a pseudo terminal that libmonome opens
src/norns/          calls into norns' Lua from other threads
third-party/clap    the CLAP SDK's headers (MIT), for the plugin host
third-party/DPF     DPF (ISC), the plugin framework of the DAW plugin
lua/                our own Lua, added beside norns' (never in place of a norns file)
wscript             the build (waf), only what Zyxdrasil needs
linux/              setup-deps.sh, build.sh, the launcher zyxdrasil.sh, tests/; the import
                    and build of the shipped Zyxdrasil; make-release.sh (the package)
zyxdrasil/          the Zyxdrasil script this app comes with (linux/import-zyxdrasil.sh)
```

`linux/build.sh` copies `third-party/norns` to `build/norns-src`, applies
`patches/norns/` in order, adds the stand-ins and `lua/`, and builds with waf into
`build/waf`; then it builds Zyxdrasil's programs into `build/zyxdrasil` and the DAW plugin
into `build/daw-plugin`.

## What it does

- **Only Zyxdrasil runs** (patch 09): `core/script.lua` refuses any other file, mods are
  off, SELECT lists Zyxdrasil alone.
- **Offline** (patches 06, 07, 10): no wifi, update or settings menus; norns' OSC ports
  8888 and 9999 on loopback only; "update" refused and nothing run through sudo.
- **Text on whole pixels** (patch 18): right-aligned and centred text start on a whole
  pixel, as on a norns. Newer cairo would put them half a pixel off, and Zyxdrasil's
  screen would smear.
- **`/home/we`**: Zyxdrasil writes to `/home/we/...` as on a norns; programs started by
  the launcher see Zyxdrasil's home there. Nothing is made at `/home/we`.
- **Sound** through PipeWire's JACK, at 48 kHz and the buffer of SYSTEM > AUDIO
  (`~/zyxdrasil/audio.conf`).
- **norns' sidecar** (which runs its shell commands) listens in your own
  `/run/user/<uid>`, not the shared `/tmp`, and only you can connect (patch 21).
- **The plugin host** talks to norns over a UNIX socket in `~/zyxdrasil` (only you can
  open it); nothing goes over the network.
- **The DAW bridge** listens on UDP 127.0.0.1:10200, this computer only. Any program on
  this computer (and any user of it) can reach that port: one that does gets Zyxdrasil's
  sound and can play into it, as a DAW does. It answers one DAW at a time.
- **A debug build's virtual grid and arc** are pseudo terminals only you can open
  (`/dev/pts/N`, mode 600), there while their windows are open; nothing goes over the
  network. A release has none.

More: [BUILDING.md](BUILDING.md) (building, releasing, a new Zyxdrasil),
[SYSTEM_DIAGRAM.md](SYSTEM_DIAGRAM.md) (how the parts fit together),
[SECURITY.md](SECURITY.md) (every port, and where the code comes from).

## Credits and licence

- [norns](https://github.com/monome/norns) by monome and its contributors (GPL-3)
- [Zyxdrasil](https://github.com/hallmar/zyxdrasil) and its authors (GPL-3)
- [SuperCollider](https://supercollider.github.io), [libmonome](https://github.com/monome/libmonome),
  [audiowaveform](https://github.com/bbc/audiowaveform), [waf](https://waf.io), the
  [CLAP SDK](https://github.com/free-audio/clap) (MIT), [DPF](https://github.com/DISTRHO/DPF)
  (ISC), [libsamplerate](https://github.com/libsndfile/libsamplerate) (BSD)

GPL-3, see `LICENSE.txt`.
