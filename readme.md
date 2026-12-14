# Zyxdrasil for Linux

**[Zyxdrasil](https://github.com/hallmar/zyxdrasil), the tracker for the norns sound
computer, on a Linux PC.** One package gives you Zyxdrasil in a window with the norns screen,
keys and encoders, plus a VST3 / CLAP / LV2 plugin that puts it into a DAW track. Underneath
runs the norns engine (matron, crone, softcut, SuperCollider); it runs Zyxdrasil and
nothing else.

## Install

For **Linux Mint 22** or **Ubuntu 24.04** on a 64-bit Intel or AMD PC. Any such PC will do,
however old: Zyxdrasil uses about 520 MB of memory, so 4 GB in all is plenty, and 2 cores
are enough.

Open a terminal (on Mint: Ctrl+Alt+T), paste this line and press Enter:

```
cd /tmp && curl -fLO https://github.com/hallmar/zyxdrasil---Linux/releases/latest/download/zyxdrasil_amd64.deb && sudo apt install ./zyxdrasil_amd64.deb
```

It downloads the newest release and installs it with apt. apt asks for your password and
also installs what Zyxdrasil needs (SuperCollider, PipeWire's JACK library and so on).

Then start **Zyxdrasil** from the menu, or type `zyxdrasil` in a terminal.

For a grid, arc or crow over USB, add yourself to two groups once, then log out and back in:

```
sudo usermod -aG dialout,input $USER
```

- **Update:** run the install line again. Each release brings a version of Zyxdrasil and
  the framework together; Zyxdrasil never downloads anything itself.
- **Remove:** `sudo apt remove zyxdrasil`. Your projects and samples in `~/zyxdrasil` stay.
- **Check a download:** each release has `SHA256SUMS-linux.txt`; put it next to the `.deb`
  and run `sha256sum -c --ignore-missing SHA256SUMS-linux.txt`.

## Using it

The screen is on the left. On the right are the keys K1–K3 and the encoders E1–E3: click a
key, and drag a knob or turn the mouse wheel over it. Over the screen, the wheel turns E1,
E2 or E3 by the left, middle or right third. K1 opens the norns menu, as on a norns.

Zyxdrasil uses the keyboard itself (it's a tracker), so the norns keys are on **Alt**:

| Keys | Do |
|---|---|
| Alt + 1 2 3 | K1 K2 K3 |
| Alt + Enter / Space | K3 |
| Alt + Backspace | K2 (in norns mode, Esc too) |
| Alt + Q W, A S, Z X | E1, E2, E3 down / up (with Shift, 5 steps) |
| Alt + arrows | E2 (up / down), E3 (left / right) |
| Alt + Esc | norns mode on or off: the keys above work without Alt. The window title then ends in "· keys" |
| F10 | the screen only, as large as the window allows (kept for the next start) |
| F11 | full screen |
| F12 | the window's look: NORNS or TERM |

Under the knobs:

| Control | Does |
|---|---|
| MIC | what Zyxdrasil's input hears, in turn: **MIC** your default input (microphone or audio interface), **SYS** the sound of every other app (a video in the browser, a synth), **PLUG** the CLAP plugin picked in SYSTEM > PLUGIN (only while one is loaded), **OFF** nothing. It starts on OFF, so a laptop's speakers don't feed back into its microphone. SYS needs no loopback driver. Your choice is kept for the next start |
| PLUGIN | opens and closes the plugin's own window; with no plugin loaded, SYSTEM > PLUGIN to pick one. Underlined while a plugin is loaded |
| GRID, ARC, KEYS, CROW | a virtual grid, arc, MIDI keyboard or crow, each in a window of its own (also F6, F8, F7, F9). Zyxdrasil sees them as the real thing |
| OUT, MUTE | the output level |
| NORNS, TERM | the look: NORNS is dark and flat; TERM looks like a terminal, with a glowing screen in green, amber or a modern grey. Clicking TERM again changes the colours; SYSTEM > LOOK in the menu has the glow |

**Grids, arcs, crow and MIDI devices over USB** work as on a norns; plug them in any time.
Don't run serialosc at the same time: it takes the grid away.

**Other MIDI apps** (a standalone synth, a patchbay) find Zyxdrasil as the ALSA MIDI port
**"Zyxdrasil MIDI"**. To use it in Zyxdrasil, put "virtual" in a slot under
SYSTEM > DEVICES > MIDI, then choose it as the track's MIDI device.

**A CLAP plugin as an instrument.** Zyxdrasil can play one CLAP plugin (a synth, a drum
machine) installed on this computer, with its sound in Zyxdrasil's input, as a synth plugged
into a norns:

1. Install the plugin as its maker says. Zyxdrasil looks in `~/.clap`, `/usr/lib/clap` and
   `/usr/local/lib/clap`.
2. In the menu, SYSTEM > PLUGIN: pick it with E2, load it with K3. The input switches to
   PLUG, and "virtual" goes into a free slot under SYSTEM > DEVICES > MIDI.
3. In Zyxdrasil, choose that slot ("virtual") as the track's MIDI device. The plugin plays
   what the track sends, and its sound comes in on Zyxdrasil's input, ready to record or
   sample.
4. K3 on the loaded plugin, or the PLUGIN button, opens its own window (presets, ROMs,
   settings). Its settings are kept and come back with it at the next start. "none" in
   the list unloads it.

**Timing:** the plugin plays one audio buffer after Zyxdrasil's own sounds (about 5 ms at
256, 21 ms at 1024), because it gets its notes from Zyxdrasil as they happen. A smaller
buffer in SYSTEM > AUDIO keeps them closer. Plugins may add delay of their own: Osirus and
OsTIrus have "Latency (blocks)" in their settings, where 0 adds none.

The plugin runs in a program of its own (`plugin_rack`), so a plugin that crashes doesn't
take Zyxdrasil down: the plugin host starts again without it, and the screen says so. Pick
it again to load it. VST3 plugins aren't supported, only CLAP.

**Sound** goes through PipeWire, so the sound card stays shared with the desktop and your
DAW. Input and output are the desktop's default devices, chosen in the system's sound
settings. SYSTEM > AUDIO in the menu sets the sample rate and buffer size.

**The plugin** (in `/usr/lib/vst3`, `/usr/lib/clap` and `/usr/lib/lv2`): put Zyxdrasil on a
track in your DAW while Zyxdrasil runs. The track's audio and MIDI go into Zyxdrasil (MIDI
as the device "virtual"), and Zyxdrasil's sound comes back into the track. Without
Zyxdrasil running, the plugin passes the audio through.

## Your files

Everything lives in `~/zyxdrasil`:
- `dust/audio`: your samples;
- `dust/data/zyxdrasil`: your projects and Zyxdrasil's settings;
- `norns.log` and `sclang.log`: what happened in the last run (the run before: `norns.log.1`
  and `sclang.log.1`).

**Something wrong?** Open an [issue](../../issues) and attach `norns.log` and `sclang.log`
from the run where it happened. They stay on your computer otherwise: Zyxdrasil sends
nothing anywhere.

## Privacy

Zyxdrasil never connects to the internet: no updates, tracking or crash reports. On your
local network it announces itself and listens for OSC, as a norns does.
[SECURITY.md](SECURITY.md) has every port, what each part does, and where all the code comes
from.

## Support

Ask in the [issues](../../issues) here for anything about Zyxdrasil on Linux. Questions
about Zyxdrasil itself go to [hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil).
Please not on lines or at monome: they have nothing to do with this.

## Build it

[BUILDING.md](BUILDING.md) covers building from source, running a checkout, bringing in a
new Zyxdrasil and making a release.

## Licenses

GPL-3.0, as norns. The package contains free software by many people, each part under its
own license. `/usr/share/doc/zyxdrasil/copyright` lists them.

## Credits

- **[norns](https://github.com/monome/norns)** is by [monome](https://monome.org) and its
  contributors.
- **[Verdandi](https://github.com/ha1dcre/verdandi)**, the macOS port of norns, by its
  contributors. The desktop window, the virtual devices and the plugin began there.
- **[Zyxdrasil](https://github.com/hallmar/zyxdrasil)** and its authors.
- [SuperCollider](https://supercollider.github.io), [DPF](https://github.com/DISTRHO/DPF),
  [libmonome](https://github.com/monome/libmonome) and
  [audiowaveform](https://github.com/bbc/audiowaveform) (BBC), each by their contributors.

Not affiliated with monome or with Verdandi.
