# Skuld

**norns on Linux.** Skuld runs [norns](https://monome.org/docs/norns/), the sound computer by
monome, on a Linux PC: the same scripts, engines, softcut and maiden, in a window that is the
norns device. On its first start it installs the tracker
[zyxdrasil](https://github.com/hallmar/zyxdrasil).

Skuld is a fork of [Verdandi](https://github.com/ha1dcre/verdandi), which brought norns to
macOS. Skuld is Linux only. It is an unofficial community port, not affiliated with monome or
with Verdandi. Scripts from the norns community catalog run unchanged.

**Support:** ask in the [GitHub issues](../../issues) here, not on lines, at monome or at
Verdandi. They have nothing to do with this fork.

## Install

For Linux Mint 22 or Ubuntu 24.04 on a 64-bit Intel or AMD PC. Open a terminal (on Mint:
Ctrl+Alt+T), paste this line and press Enter:

```
cd /tmp && curl -fLO https://github.com/hallmar/Skuld/releases/latest/download/skuld_amd64.deb && sudo apt install ./skuld_amd64.deb
```

It downloads the newest release and installs it with apt. apt asks for your password and
also installs what Skuld needs (SuperCollider, PipeWire's JACK library and so on). Then start
**Skuld** from the menu, or type `skuld` in a terminal. maiden, the web editor, is at
http://127.0.0.1:5000/maiden.

For a grid, arc or crow over USB, add yourself to two groups once, then log out and back in:

```
sudo usermod -aG dialout,input $USER
```

- **Update:** run the install line again.
- **Remove:** `sudo apt remove skuld`. Your scripts and data in `~/norns` stay.

## What you get

- **The norns device in a window.** Click the keys, drag or scroll the knobs, or use the
  keyboard: 1 2 3 for K1–K3, Q W, A S, Z X for E1–E3.
- **Full screen:** F11 fills the screen with the window. F10 shows only the norns screen, as
  large as the window allows.
- **zyxdrasil**, installed from GitHub on the first start, as maiden's `;install` would.
  maiden can update it like any other script. audiowaveform, which it draws its waveforms
  with, comes in the package.
- **A virtual grid, arc, MIDI keyboard and crow**, each in a window of its own. Scripts
  see them as the real thing.
- **Real grids, arcs, crow and MIDI devices over USB.**
- **MIC / SYS / OFF:** record the microphone or audio interface, or the sound of every other
  app (a video in the browser, a synth), straight into a script. No loopback driver needed.
- **An output fader and mute**, and the MIX page by mouse.
- **A VST3, CLAP and LV2 plugin:** a DAW track goes into norns, and norns comes back into
  the track. It is installed for every DAW on the computer.
- **The script catalog and the script builder** in maiden. The builder (the **blocks**
  button) makes norns scripts from blocks, without writing Lua.

## Status

Built and tested on Linux Mint 22 with PipeWire. Not yet tested: grid, arc and crow
hardware, and the plugin in real DAWs (so far only in a test host). Reports are welcome as
issues.

## Build it

See [readme-linux.md](readme-linux.md): `linux/setup-deps.sh`, `linux/build.sh`,
`linux/norns.sh`, and `linux/make-release.sh` for the release files.

## Licenses

GPL-3.0, as norns. The package contains free software by many people, each part under its
own license. `/usr/share/doc/skuld/copyright` lists them.

## Based on norns and Verdandi

norns is by [monome](https://monome.org) and its contributors. Their original readme is
[readme-norns.md](readme-norns.md). Verdandi, the macOS port this fork comes from, is by its
own contributors.

The name: norns is monome's, so the ports have their own. In the old stories the norns are
three: Urd of the past, Verdandi of the present, and Skuld of what is to come.
