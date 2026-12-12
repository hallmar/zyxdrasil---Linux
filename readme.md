# Zyxdrasil for Linux

**The framework that runs [Zyxdrasil](https://github.com/hallmar/zyxdrasil) on Linux.**
Zyxdrasil is a tracker for the norns sound computer. This repository is everything it
needs to run on a Linux PC: the norns engine underneath (matron, crone, softcut,
SuperCollider), maiden, and a window with the screen, keys and encoders. It runs Zyxdrasil
and nothing else.

The Zyxdrasil script is not part of this repository. On the first start it is fetched from
its own repository, [hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil), and later
updates come from there too, through maiden. A new Zyxdrasil never needs a new release of
this framework.

**Support:** ask in the [GitHub issues](../../issues) here for the framework, and at
[hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil) for the script. Not on lines or
at monome: they have nothing to do with it.

## Install

For Linux Mint 22 or Ubuntu 24.04 on a 64-bit Intel or AMD PC. Any such PC will do, however
old: Zyxdrasil uses about 520 MB of memory, so 4 GB in all is plenty, and 2 cores are enough.
Open a terminal (on Mint: Ctrl+Alt+T), paste this line and press Enter:

```
cd /tmp && curl -fLO https://github.com/hallmar/zyxdrasil---Linux/releases/latest/download/zyxdrasil_amd64.deb && sudo apt install ./zyxdrasil_amd64.deb
```

It downloads the newest release and installs it with apt. apt asks for your password and
also installs what Zyxdrasil needs (SuperCollider, PipeWire's JACK library and so on). Then
start **Zyxdrasil** from the menu, or type `zyxdrasil` in a terminal.

For a grid, arc or crow over USB, add yourself to two groups once, then log out and back in:

```
sudo usermod -aG dialout,input $USER
```

- **Update the script:** in maiden (http://127.0.0.1:5000/maiden), from its project list.
- **Update the framework:** run the install line again.
- **Remove:** `sudo apt remove zyxdrasil`. Your projects and samples in `~/zyxdrasil` stay.

## What you get

- **Zyxdrasil in a window.** Click the keys, drag or scroll the knobs, or use the keyboard:
  1 2 3 for K1–K3, Q W, A S, Z X for E1–E3.
- **Full screen:** F11 fills the screen with the window. F10 shows only the screen, as large
  as the window allows.
- **A virtual grid, arc, MIDI keyboard and crow**, each in a window of its own. Zyxdrasil sees
  them as the real thing.
- **Real grids, arcs, crow and MIDI devices over USB.**
- **MIC / SYS / OFF:** record the microphone or audio interface, or the sound of every other
  app (a video in the browser, a synth), straight into Zyxdrasil. No loopback driver needed.
- **An output fader and mute.**
- **A VST3, CLAP and LV2 plugin:** a DAW track goes into Zyxdrasil, and Zyxdrasil comes back
  into the track.

## Build it

See [readme-linux.md](readme-linux.md): `linux/setup-deps.sh`, `linux/build.sh`,
`linux/zyxdrasil.sh`, and `linux/make-release.sh` for the release files.

## Licenses

GPL-3.0, as norns. The package contains free software by many people, each part under its
own license. `/usr/share/doc/zyxdrasil/copyright` lists them.

## Credits

- **norns** is by [monome](https://monome.org) and its contributors. Their original readme is
  [readme-norns.md](readme-norns.md).
- **[Verdandi](https://github.com/ha1dcre/verdandi)**, the macOS port of norns, by its
  contributors. The desktop window, the virtual devices and the plugin began there.
- **Skuld**, the Linux port of Verdandi, which this framework is built from.
- **[Zyxdrasil](https://github.com/hallmar/zyxdrasil)** and its authors.
- [SuperCollider](https://supercollider.github.io), [DPF](https://github.com/DISTRHO/DPF),
  [libmonome](https://github.com/monome/libmonome) and
  [audiowaveform](https://github.com/bbc/audiowaveform) (BBC), each by their contributors.

Not affiliated with monome or with Verdandi.
