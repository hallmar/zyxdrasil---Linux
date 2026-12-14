# How Zyxdrasil for Linux works

How the framework is built, how norns runs on a Linux PC, and how the DAW plugin works.
For the commands, see [BUILDING.md](BUILDING.md); for every network port,
[SECURITY.md](SECURITY.md).

## Native, not a container

Everything is compiled directly for Linux and runs natively: no container, virtual machine
or emulator. (The `Dockerfile` and `.devcontainer/` in this repository are left over from
upstream norns; nothing uses them.)

norns is open-source C/C++ and Lua. The computer's own compiler (gcc) builds it from source
for x86-64, and the result is an ordinary Linux program, `build/norns/norns`. The release
build on GitHub does the same on a plain Ubuntu 24.04 machine, and the `.deb` contains those
native programs, built for the x86-64 baseline so they run on any 64-bit PC, however old.

## 1. Building

Four builds, all started by `linux/build.sh`:

```
linux/setup-deps.sh   (once)  apt packages, git submodules, waf 2.1, libmonome
        │
        ▼
linux/build.sh
  ├─ waf (C/C++, wscript) ──────────► build/norns/norns           ONE program:
  │                                     matron + crone + softcut + Ableton Link
  │                                     + lua-cjson + the window (SDL)
  │                                   build/linux/plugin_bridge   (the plugin's partner)
  │                                   build/linux/plugin_rack     (the CLAP plugin host)
  ├─ make -C linux/plugin (DPF) ────► build/plugin/Zyxdrasil.vst3 / .clap / .lv2
  └─ linux/build-zyxdrasil.sh (Go) ─► build/zyxdrasil/  = the zyxdrasil/ copy
                                        + aubiogo, acrostic, oscconnect, osccpu,
                                          oscnotify (built from their Go source)

linux/make-release.sh   all of the above + libmonome + audiowaveform
                        → dist/zyxdrasil_amd64.deb (+ plugins .tar.gz, SHA256SUMS)
GitHub Actions          runs setup-deps + make-release on a clean Ubuntu 24.04
                        when a v* tag is pushed
```

- **waf** is norns' own build system (the `wscript` files). The Linux-only code is in
  `matron/src/platform/linux/` (the window, keys, menus) and `linux/` (the plugin bridge).
  `--desktop` leaves out the norns hardware: the screen chip, GPIO and the battery.
- **DPF** (the submodule `third-party/DPF`) is a plugin framework: one C++ source,
  `linux/plugin/ZyxdrasilPlugin.cpp`, compiled into all three plugin formats.
- **Go** builds Zyxdrasil's helper programs from their source, because the copies in
  Zyxdrasil's repository are prebuilt for the norns (ARM).
- **SuperCollider** isn't compiled here: it comes from Ubuntu's packages.

## 2. How norns runs

On a real norns, a Raspberry Pi boots and its system (systemd) starts norns as services:
`norns-jack` (the JACK sound server), `norns-main` (the `norns` program), `norns-sclang`
(SuperCollider) and `norns-maiden` (the web editor). Here, `linux/zyxdrasil.sh` (the
`zyxdrasil` command, or the menu entry) does that job when you start Zyxdrasil. It sets
`HOME` to `~/zyxdrasil`, so the norns code finds the layout it expects, and starts the same
programs as ordinary processes under your own user:

```
zyxdrasil.sh            the launcher (bash): replaces the norns' system services
├── norns               the same program as on a norns (matron + crone), compiled for this PC
├── sclang ─ scsynth    SuperCollider, from Ubuntu's packages
├── plugin_bridge       for the DAW plugin
├── plugin_rack         the CLAP plugin of SYSTEM > PLUGIN (started again if a plugin crashes it)
└── Zyxdrasil's helpers aubiogo, osccpu, oscnotify, oscconnect
```

While it runs, they show up in `ps` or the system monitor as normal processes. Closing the
window (or Ctrl-C) makes the launcher stop every process it started, Zyxdrasil's helpers
included.

How they work together:

```
 PipeWire (the desktop's audio, through its JACK library)
   ▲  ▲                                      ▲
   │  │ audio                                │ audio
 ┌─┴──┴─────────────────────────────┐   ┌────┴──────────────────────────┐
 │ norns  (one process)             │   │ SuperCollider                 │
 │  matron: Lua, runs zyxdrasil.lua │OSC│  sclang ─► scsynth            │
 │    window: screen, keys, knobs   │◄─►│  Engine_zyxdrasil (the synths)│
 │    menus, grid/arc/MIDI/crow     │   └───────────────────────────────┘
 │  crone: mixer, softcut, tape,    │
 │         reverb, compressor       │◄── OSC 10111 ── Zyxdrasil's helpers
 │  sidecar: runs shell commands    │    (aubiogo: auto slices, osccpu: CPU
 └──────────────────────────────────┘     meter, oscnotify: file changes,
          ▲                               oscconnect: finds other norns)
          │ audio (only while the plugin plays)
 plugin_bridge ◄── UDP 127.0.0.1:10200 ── the plugin inside a DAW
```

- **matron** is the brain. It runs Zyxdrasil's Lua, draws the 128×64 screen into the
  window, and handles keys, encoders, grids and MIDI.
- **crone** is the audio engine: input and output levels, softcut (the sample looper),
  recording, the reverb and the compressor.
- **SuperCollider** makes Zyxdrasil's sounds (`Engine_zyxdrasil.sc` and the classes next to
  it); matron controls it over OSC.
- The pieces talk over **OSC on 127.0.0.1**. The internal ports take nothing from the
  network; SECURITY.md lists every port.

### What's different from a norns

The norns code expects the Pi's hardware and a few norns-specific things. The framework
swaps those out:

| On a norns | Here |
|---|---|
| OLED screen, keys and encoders (GPIO) | the window (SDL), keyboard and mouse; the `--desktop` build leaves out the hardware drivers |
| `jackd` on the norns' sound card | PipeWire's JACK library, so the desktop's sound keeps working alongside |
| norns' clocks count JACK's frames | the computer's steady clock (`matron/src/clock.cc`): under PipeWire the device driving JACK can change (a DAW, a Bluetooth speaker switching mode), and the frame count jumps with it |
| home folder `/home/we` | `~/zyxdrasil`, with `/home/we` paths translated in Lua (`lua/core/virtual_home.lua`) |
| started by system services at boot | started by `zyxdrasil.sh` when you open it |
| Zyxdrasil's `lib/install.sh` installs its programs | the package ships them, built from Zyxdrasil's Go source |
| maiden (web editor), REPLs over websockets | none: no web server, no REPL (`zyxdrasil --terminal` gives matron's REPL in that terminal) |
| ARM (Raspberry Pi) | x86-64 (the PC) |

Zyxdrasil's Lua and SuperCollider code run exactly as on a norns: the same matron runs the
Lua, and the same SuperCollider runs the engine. Only what's underneath them changed.

## 3. The DAW plugin (VST3, CLAP, LV2)

The plugin doesn't contain Zyxdrasil. It's a thin pipe between a DAW track and the Zyxdrasil
that runs in its own window:

```
 DAW track                                    Zyxdrasil (running)
 ┌──────────────────────┐   UDP, localhost    ┌──────────────────────────┐
 │ Zyxdrasil plugin      │ ──audio blocks────► │ plugin_bridge             │
 │  (DPF, stereo + MIDI) │ ──MIDI bytes──────► │  JACK client: resamples   │
 │                       │ ◄──audio blocks──── │  DAW clock ↔ norns clock  │
 └──────────────────────┘   port 10200         └─────┬───────────▲───────┘
                                                      │ audio     │ audio
                                     MIDI (ALSA)      ▼           │
                                  "virtual" device  crone in   crone out
                                   → Zyxdrasil
```

- **Audio:** the plugin sends the track's audio in blocks of 128 frames
  (`linux/bridge/bridge_protocol.h`). The bridge (`linux/bridge/plugin_bridge.c`) answers
  each block with the same number of frames of Zyxdrasil's output.
- **Routing:** while the plugin plays, the bridge rewires crone. Its inputs come from the
  DAW instead of the microphone or interface, and its output goes back to the DAW instead of
  the speakers. When the DAW stops (a goodbye message, or one second of silence), the
  original connections come back.
- **Different clocks:** the DAW and Zyxdrasil can run at different sample rates and buffer
  sizes. The bridge converts between them with libsamplerate and corrects drift
  (`linux/nb_adapter.c`).
- **Latency:** the plugin reports 384 frames to the DAW (one 128-frame block plus 256
  buffered), so the DAW keeps tracks aligned.
- **MIDI:** the track's MIDI comes out of the ALSA port "Zyxdrasil plugin:DAW", connected to
  norns' "virtual" MIDI device; Zyxdrasil sees it as MIDI in. That device is the ALSA port
  "Zyxdrasil:Zyxdrasil MIDI", the same name at every start
  (`matron/src/device/device_midi.cc`), so other apps find it too.
- **Zyxdrasil not running:** the plugin passes the audio through unchanged. Its "norns
  connected" output shows 1 once the bridge answers.

The design comes from Verdandi, the macOS port, where the plugin was an AUv3; some code
comments still say "AUv3".

## 4. A CLAP plugin in Zyxdrasil's input

The other way round from section 3: here Zyxdrasil is the host, and one CLAP plugin (a synth,
a drum machine) plays into its input, as a synth plugged into a norns' inputs would.

```
 Zyxdrasil (matron)                           plugin_rack (its own process)
 ┌──────────────────────────┐  UNIX socket    ┌──────────────────────────────┐
 │ SYSTEM > PLUGIN, PLUGIN  │ ◄─────────────► │ loads the .clap (dlopen)      │
 │ button, the PLUG input   │  ~/zyxdrasil/   │ the plugin's window (X11)    │
 │ MIDI device "virtual" ───┼─ ALSA MIDI ───► │ JACK client zyxdrasil-rack   │
 └──────────────────────────┘  "Zyxdrasil    └──────────┬───────────────────┘
          ▲                     MIDI"                   │ out_1, out_2
          └───────── crone:input_1/2 ◄── PLUG ──────────┘
```

- **One process for the plugin** (`linux/rack/plugin_rack.c`): a plugin that crashes takes
  down only `plugin_rack`. The launcher starts it again, and a file (`rack/running`) tells
  the new one not to load the plugin that was loaded when it died; the screen says so.
- **The host** (`linux/rack/rack_host.c`) speaks CLAP 1.2 through the SDK's headers
  (`third-party/clap`): note ports (MIDI, or CLAP notes when the plugin takes no MIDI), the
  main stereo output (a mono one into both sides), state, parameters, latency, the plugin's
  timers and file descriptors (JUCE plugins need them) and its window, embedded in an X11
  window of the host's. Closing that window only hides the plugin's; it is destroyed when
  the plugin is unloaded (some plugins fail when their window is made a second time).
- **MIDI:** the host is the ALSA client "Zyxdrasil rack", subscribed to "Zyxdrasil MIDI",
  norns' "virtual" device. Whatever Zyxdrasil sends to "virtual" reaches the plugin.
- **Audio:** PLUG connects `zyxdrasil-rack:out_1/2` to `crone:input_1/2`
  (`lua/core/menu.lua`); leaving PLUG disconnects them. The plugin's own output goes
  nowhere else: you hear it through Zyxdrasil.
- **Control:** matron talks to the host over a UNIX socket in the Zyxdrasil home
  (`matron/src/platform/linux/plugin_rack_ctl.cc`, `linux/rack/rack_proto.h`): one line per
  message (load, unload, gui, scan, status).
- **Files,** in `~/zyxdrasil/rack` (only you can read them): `current` (the plugin to load
  at the start), `state/<plugin id>` (its settings, saved when they change, when its window
  closes and at the end), `plugins.tsv` (what a scan found).
- **Your home:** plugins look for their settings, presets and ROMs in your home, so the
  host runs with your real `HOME`, while norns runs with `~/zyxdrasil` as its home.
