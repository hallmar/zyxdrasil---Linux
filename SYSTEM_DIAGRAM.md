# How Zyxdrasil for Linux works

How the framework is built, how norns runs on a Linux PC, and how the two plugin paths
work. For the commands, see [BUILDING.md](BUILDING.md); for every network port,
[SECURITY.md](SECURITY.md).

## Native, not a container

Everything is compiled for Linux and runs natively: no container, virtual machine or
emulator. norns is open-source C/C++ and Lua; the computer's own compiler (gcc) builds it
for x86-64, and the result is an ordinary Linux program. The release build on GitHub does
the same on a plain Ubuntu 24.04, for the x86-64 baseline, so it runs on any 64-bit PC.

## 1. Building

```
linux/setup-deps.sh  (once)   apt packages, the submodules, waf 2.1, libmonome
        │
        ▼
linux/build.sh
  1 third-party/norns ──copy──► build/norns-src ◄── patches/norns/*.patch (in order)
    (v3.0.2, never changed)                     ◄── lua/ (beside norns' Lua)
                                                ◄── src/standins (the Pi's OLED header)
  2 waf (wscript) ──────────────► build/waf/norns       ONE program: matron + crone +
                                                         softcut + Link + lua-cjson,
                                                         with src/window, src/audio,
                                                         src/rack's link, src/norns
                                  build/waf/libzyxdrasil-home-we.so   (src/home_we)
                                  build/waf/plugin_rack               (src/rack)
                                  build/waf/daw_bridge                (src/bridge)
  3 linux/build-zyxdrasil.sh ───► build/zyxdrasil/  = the zyxdrasil/ copy + its Go
                                                      programs, built from source
  4 make -C src/plugin (DPF) ───► build/daw-plugin/Zyxdrasil.vst3 / .clap / .lv2

linux/make-release.sh   a release build + libmonome + audiowaveform
                        → dist/zyxdrasil_amd64.deb, the plugin's .tar.gz, SHA256SUMS
GitHub Actions          setup-deps, build, tests, make-release on a clean Ubuntu 24.04,
                        when a v* tag is pushed
```

- **norns stays as monome published it.** Each change is a patch with a header saying
  why: the PC build, the sound card through PipeWire, a steady clock, "Zyxdrasil MIDI",
  internal OSC on loopback, SLEEP and RESTART acting on the app, only Zyxdrasil, offline,
  the window's menu pages, the sidecar's socket in a private folder, and fixes norns
  needs on a PC.
- **norns' own slots, filled by our code.** norns has slots for a desktop screen and input
  (`screen:sdl`, `input:sdl`) whose code doesn't build in v3; `src/window` fills them. The
  Pi's OLED and headphone-amp drivers are replaced by stand-ins that do nothing
  (`src/standins`): the screen's frames go to the window's slot.
- **A release or a debug build.** `linux/build.sh --debug` adds the virtual grid and arc
  (`src/grid`, their windows). A release has none of their code.
- **DPF** (`third-party/DPF`) builds one C++ plugin, `src/plugin`, in three formats.
- **Go** builds Zyxdrasil's programs from their source; the copies in Zyxdrasil's repository
  are built for the norns (ARM).
- **SuperCollider** isn't compiled here: it comes from Ubuntu's packages.

## 2. How norns runs

On a norns, a Raspberry Pi boots and systemd starts norns as services: the JACK sound
server, `norns`, SuperCollider, and maiden (the web editor). Here, `linux/zyxdrasil.sh`
(the `zyxdrasil` command, or the menu entry) does that when you start Zyxdrasil. It sets
`HOME` to `~/zyxdrasil`, laid out as a norns' `/home/we`, and starts the programs under
your own user:

```
zyxdrasil.sh            the launcher (bash), in place of the norns' services
├── norns               matron + crone, as on a norns, built for this PC
├── sclang ─ scsynth    SuperCollider, from Ubuntu
├── plugin_rack         the CLAP instrument of SYSTEM > PLUGIN (started again if it crashes)
├── daw_bridge          the DAW plugin's other end (started again if it crashes)
└── Zyxdrasil's programs  aubiogo, osccpu, oscconnect (Zyxdrasil starts them)
```

Closing the window (or SLEEP, or Ctrl-C) makes the launcher stop every one of them.
RESTART and SYSTEM > AUDIO's APPLY start norns and SuperCollider again.

```
 PipeWire (the desktop's sound, through its JACK library)
   ▲  ▲                                          ▲
   │  │ sound                                    │ sound
 ┌─┴──┴──────────────────────────────────┐   ┌───┴───────────────────────────┐
 │ norns (one program)                   │   │ SuperCollider                 │
 │  matron: Lua, runs zyxdrasil.lua      │OSC│  sclang ─► scsynth            │
 │    the window: screen, keys, knobs,   │◄─►│  Engine_zyxdrasil (the sound) │
 │      INPUT, OUT, COLOR, DSP / DROP    │   └───────────────────────────────┘
 │    menus; grids, arcs, MIDI, crow     │
 │  crone: mixer, softcut, tape, reverb, │◄── OSC 10111 ── Zyxdrasil's programs
 │         compressor                    │    (auto slices, CPU meter, file
 │  the input router: what crone hears   │     changes, finding other norns)
 │  sidecar: runs shell commands         │
 └───────────────────────────────────────┘
```

- **matron** runs Zyxdrasil's Lua, draws the 128×64 screen into the window, and handles
  keys, encoders, grids and MIDI.
- **crone** is the audio engine: input and output levels, softcut (the sample looper),
  recording, the reverb and the compressor.
- **SuperCollider** makes Zyxdrasil's sounds (`Engine_zyxdrasil.sc` and the classes next to
  it); matron controls it over OSC.
- **The input router** (`src/audio`) is a JACK client inside norns that keeps crone's
  inputs connected as INPUT says (MIC, SYS, PLUG, OFF) while programs come and go, and
  hands them to a DAW while one plays the plugin. MIC is the device and inputs picked in
  SYSTEM > AUDIO; norns sees the default input only as `system`, so for its name the
  router asks WirePlumber (`wpctl inspect`). It also counts the dropouts (JACK's
  xruns) and reads the audio load, which the window's meter shows four times a second
  (`src/audio/meter.c`, fed from `src/window/norns_slots.cc`).
- The pieces talk over **OSC on 127.0.0.1**; SECURITY.md lists every port.

### What's different from a norns

| On a norns | Here |
|---|---|
| the OLED screen, keys and encoders | the window (SDL): keyboard and mouse |
| `jackd` on the norns' sound card | PipeWire's JACK library: the desktop's sound keeps working beside it |
| the clocks count the sound card's frames | the computer's steady clock (patch 04): under PipeWire the device behind the count changes, and the count jumps |
| the home `/home/we` | `~/zyxdrasil`; a preloaded library turns `/home/we` into it for Zyxdrasil's own paths |
| system services at boot | `zyxdrasil.sh` when you start it |
| SLEEP powers off, RESTART restarts services through sudo | SLEEP quits, RESTART starts norns again; nothing through sudo |
| any script, mods, maiden, wifi, updates | only Zyxdrasil; no mods, maiden, wifi or updates |
| Zyxdrasil's `lib/install.sh` installs its programs | the package ships them, built from their Go source |
| ARM (Raspberry Pi) | x86-64 |

Zyxdrasil's Lua and SuperCollider code run as on a norns: the same matron runs the Lua,
and the same SuperCollider runs the engine. Only what's underneath them changed.

## 3. The DAW plugin (VST3, CLAP, LV2)

The plugin doesn't contain Zyxdrasil. It's a pipe between a DAW track and the Zyxdrasil
that runs in its own window:

```
 DAW track                                   Zyxdrasil (running)
 ┌────────────────────────┐  UDP 127.0.0.1   ┌──────────────────────────────┐
 │ Zyxdrasil plugin       │ ── sound ──────► │ daw_bridge                   │
 │  (DPF: stereo + MIDI)  │ ── MIDI ───────► │  JACK client zyxdrasil-daw   │
 │                        │ ◄── sound ────── │  the DAW's clock ↔ PipeWire's│
 └────────────────────────┘   port 10200     └──────┬────────────────▲──────┘
                                                    │ out_1/2        │ in_1/2
                                    MIDI (ALSA)     ▼                │
                                 "Zyxdrasil MIDI" crone in        crone out
                                   → "virtual"   (the input router connects them)
```

- **Sound:** the plugin's render thread only fills and empties queues
  (`src/plugin/daw_link_client.hpp`); a thread of its own sends the track's sound in
  datagrams of 64 frames and takes the answers (`src/bridge/daw_link.h`).
- **Clocks:** the DAW's sound arrives in bursts on the DAW's clock; JACK takes it on
  PipeWire's. `src/bridge/clock_match.c` keeps a ring each way, resamples with
  libsamplerate, and steers the rate by the ring's lowest fill, so nothing runs dry and
  the delay stays steady.
- **Routing:** while the DAW plays, the bridge has ports, and the input router sees them:
  crone's inputs come from the DAW whatever INPUT says, and crone's outputs go only to the
  DAW. When it stops (a goodbye, or a second of silence), the ports go and the earlier
  connections come back.
- **Latency:** the DAW's buffer and 128 frames, which the plugin reports, so the DAW keeps
  tracks aligned.
- **MIDI:** the track's MIDI comes out of the ALSA port "Zyxdrasil DAW:DAW", connected to
  "Zyxdrasil:Zyxdrasil MIDI", norns' "virtual" device (`src/shared/norns_midi.c`).
- **Zyxdrasil not running:** the plugin passes the sound through. Its "Zyxdrasil answers"
  output is 1 while the bridge answers.

## 4. A CLAP plugin in Zyxdrasil's input

The other way round: Zyxdrasil is the host, and one CLAP plugin (a synth, a drum machine)
plays into its input, as a synth plugged into a norns would.

```
 norns (matron)                              plugin_rack (its own program)
 ┌──────────────────────────┐  UNIX socket   ┌──────────────────────────────┐
 │ SYSTEM > PLUGIN, the     │ ◄────────────► │ loads the .clap (dlopen)     │
 │ PLUGIN button, PLUG      │  ~/zyxdrasil/  │ the plugin's window (X11)    │
 │ MIDI device "virtual" ───┼─ ALSA MIDI ──► │ JACK client zyxdrasil-rack   │
 └──────────────────────────┘                └──────────┬───────────────────┘
          ▲                                             │ out_1, out_2
          └────── crone:input_1/2 ◄── PLUG (the input router)
```

- **A program of its own** (`src/rack/plugin_rack.c`): a plugin that crashes takes down
  only `plugin_rack`. While it can, `rack/running` names that plugin and what the host was
  doing with it (loading, playing, closing). The launcher starts the host again; it leaves
  that plugin out, loads the one before it if there was another (`src/rack/rack_crash.c`),
  and the screen says which crashed and when. While the host is gone, the screen says
  "plugin host stopped".
- **The host** (`src/rack/rack_host.c`) speaks CLAP 1.2 through the SDK's headers: note
  ports, the main stereo output, state, parameters, latency, the plugin's timers and file
  descriptors, and its window.
- **MIDI:** the host's ALSA port is subscribed to "Zyxdrasil MIDI", norns' "virtual"
  device: whatever Zyxdrasil sends there reaches the plugin.
- **Control:** matron talks to the host over a UNIX socket in the Zyxdrasil home
  (`src/rack/rack_link.cc`): load, unload, the window, scan, status.
- **Files,** in `~/zyxdrasil/rack` (only you can read them): the plugin to load at the
  start, its saved state, and what a scan found.
- **Your home:** plugins keep their settings, presets and ROMs in your home, so the host
  runs with your real `HOME`, while norns runs with `~/zyxdrasil`.
