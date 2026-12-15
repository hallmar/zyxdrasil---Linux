# Zyxdrasil for Linux

**[Zyxdrasil](https://github.com/hallmar/zyxdrasil), the tracker for the norns sound
computer, on a Linux PC**, built on **monome/norns v3.0.2, untouched**
(`third-party/norns`), plus code written for this project. norns runs Zyxdrasil and
nothing else, and nothing goes to the internet.

> **Work in progress.** This is the rebuild on upstream norns. It doesn't have these yet:
> the DAW plugin (R6) and the `.deb` package (R-last). For those, use the releases built
> from main.

## Build and run

On Ubuntu 24.04 or Linux Mint 22:

```
linux/setup-deps.sh       # once: packages (apt), monome/norns, waf, libmonome
linux/build.sh            # into build/ (--debug: a debug build, below)
linux/zyxdrasil.sh        # the window; --terminal: norns' Lua prompt in the terminal
linux/tests/run.sh [--verdandi <checkout>]
```

The home is `~/zyxdrasil` (or `ZYXDRASIL_HOME`): your projects, samples and settings, and
the logs (`norns.log`, `sclang.log`). Only one Zyxdrasil runs at a time.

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
| F12 | the look: NORNS or TERM |

Under the knobs:

| Control | Does |
|---|---|
| INPUT | what Zyxdrasil's input hears, in turn: **MIC** your default input (a microphone or an audio interface), **SYS** the sound of every other program (a video in the browser, a synth), **PLUG** the CLAP plugin picked in SYSTEM > PLUGIN (only while one is loaded), **OFF** nothing. A first start is OFF, so a laptop's speakers don't feed back into its microphone; after that your choice is kept. In SYS the other programs still play as before, so norns' input monitor stays silent meanwhile |
| PLUGIN | opens and closes the plugin's own window; with no plugin loaded, SYSTEM > PLUGIN to pick one. Lit while a plugin is loaded |
| OUT, MUTE | the output level (the MIX page's "output"): click or drag along OUT, or turn the wheel over it; double-click for 0 dB. MUTE silences it and gives it back |
| NORNS, TERM | the look |

**A CLAP plugin as an instrument.** Zyxdrasil can play one CLAP plugin (a synth, a drum
machine) from `~/.clap`, `/usr/lib/clap` or `/usr/local/lib/clap`, heard in its input as a
synth plugged into a norns. Pick it in SYSTEM > PLUGIN: K3 loads it and turns INPUT to
PLUG, and puts "virtual" into a free MIDI slot (SYSTEM > DEVICES > MIDI) for Zyxdrasil to
play it through. K3 again opens its window; "none" unloads it. The plugin runs in a
program of its own (`plugin_rack`): if it crashes, Zyxdrasil keeps running, and the host
starts again without it. Its settings are kept in `~/zyxdrasil/rack`.

**Sample rate and buffer:** SYSTEM > AUDIO. APPLY restarts Zyxdrasil with them; the last
line says what PipeWire runs it at (another program can ask for a smaller buffer).

NORNS is dark and flat; TERM looks like a terminal, with a glowing screen in green, amber
or a modern grey. Click TERM again for the next colours; SYSTEM > LOOK has them and the
glow. The look is kept for the next start.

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
                    the NORNS and TERM looks, keys and mouse; a debug build's grid and
                    arc windows
src/standins/       the Pi's OLED and headphone-amp drivers, as nothing on a computer
src/home_we/        /home/we for Zyxdrasil's own paths (a library the launcher preloads)
src/audio/          the INPUT switch: a JACK client that plugs MIC, SYS or PLUG into
                    norns' input
src/rack/           the CLAP plugin host (its own program), and norns' link to it
src/grid/           a debug build's virtual grid and arc: monome's serial protocol from the
                    device's side, over a pseudo terminal that libmonome opens
src/norns/          calls into norns' Lua from other threads
third-party/clap    the CLAP SDK's headers (MIT), for the plugin host
lua/                our own Lua, added beside norns' (never in place of a norns file)
wscript             the build (waf), only what Zyxdrasil needs
linux/              setup-deps.sh, build.sh, the launcher zyxdrasil.sh, tests/; the import
                    and build of the shipped Zyxdrasil; the Verdandi check
zyxdrasil/          the Zyxdrasil script this app comes with (linux/import-zyxdrasil.sh)
```

`linux/build.sh` copies `third-party/norns` to `build/norns-src`, applies
`patches/norns/` in order, adds the stand-ins and `lua/`, and builds with waf into
`build/waf`; then it builds Zyxdrasil's programs into `build/zyxdrasil`.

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
- **Sound** through PipeWire's JACK, at the rate and buffer of SYSTEM > AUDIO
  (`~/zyxdrasil/audio.conf`).
- **The plugin host** talks to norns over a UNIX socket in `~/zyxdrasil` (only you can
  open it); nothing goes over the network.
- **A debug build's virtual grid and arc** are pseudo terminals only you can open
  (`/dev/pts/N`, mode 600), there while their windows are open; nothing goes over the
  network. A release has none.

## Credits and licence

- [norns](https://github.com/monome/norns) by monome and its contributors (GPL-3)
- [Zyxdrasil](https://github.com/hallmar/zyxdrasil) and its authors (GPL-3)
- [SuperCollider](https://supercollider.github.io), [libmonome](https://github.com/monome/libmonome),
  [audiowaveform](https://github.com/bbc/audiowaveform), [waf](https://waf.io), the
  [CLAP SDK](https://github.com/free-audio/clap) (MIT)

GPL-3, see `LICENSE.txt`.
