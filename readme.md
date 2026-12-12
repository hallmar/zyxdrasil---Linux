# Zyxdrasil for Linux

**The framework that runs [Zyxdrasil](https://github.com/hallmar/zyxdrasil) on Linux.**
Zyxdrasil is a tracker for the norns sound computer. This repository is everything it
needs to run on a Linux PC: the norns engine underneath (matron, crone, softcut,
SuperCollider), and a window with the screen, keys and encoders. It runs Zyxdrasil and
nothing else.

The Zyxdrasil script comes with it: [zyxdrasil/](zyxdrasil) is a copy of
[hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil), made by
`linux/import-zyxdrasil.sh` (see [readme-linux.md](readme-linux.md)). The app never
downloads anything; a new version of Zyxdrasil comes with a new release of this framework.
[SECURITY.md](SECURITY.md) has what the app does on your network.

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

- **Update:** run the install line again. It brings the newest Zyxdrasil and the framework
  together.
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
- **[Zyxdrasil](https://github.com/hallmar/zyxdrasil)** and its authors.
- [SuperCollider](https://supercollider.github.io), [DPF](https://github.com/DISTRHO/DPF),
  [libmonome](https://github.com/monome/libmonome) and
  [audiowaveform](https://github.com/bbc/audiowaveform) (BBC), each by their contributors.

Not affiliated with monome or with Verdandi.
