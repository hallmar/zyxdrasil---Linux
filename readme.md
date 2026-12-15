# Zyxdrasil for Linux

**[Zyxdrasil](https://github.com/hallmar/zyxdrasil), the tracker for the norns sound
computer, on a Linux PC**, built on **monome/norns v3.0.2, untouched**
(`third-party/norns`), plus code written for this project. norns runs Zyxdrasil and
nothing else, and nothing goes to the internet.

> **Work in progress.** This is the rebuild on upstream norns. It doesn't have these yet:
> the audio input modes, OUT and MUTE (R3), the plugin host (R3), the virtual grid (R4)
> and arc (R5), the DAW plugin (R6) and the `.deb` package (R-last). For those, use the
> releases built from main.

## Build and run

On Ubuntu 24.04 or Linux Mint 22:

```
linux/setup-deps.sh       # once: packages (apt), monome/norns, waf, libmonome
linux/build.sh            # into build/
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

NORNS is dark and flat; TERM looks like a terminal, with a glowing screen in green, amber
or a modern grey. Click TERM again for the next colours; SYSTEM > LOOK has them and the
glow. The look is kept for the next start.

## The layout

```
third-party/norns   monome/norns v3.0.2 (a submodule), never changed
patches/norns/      each change to norns, one purpose per patch, with a header saying why
src/window/         the window (SDL): norns' screen:sdl and input:sdl slots, the layout,
                    the NORNS and TERM looks, keys and mouse
src/standins/       the Pi's OLED and headphone-amp drivers, as nothing on a computer
src/home_we/        /home/we for Zyxdrasil's own paths (a library the launcher preloads)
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
- **`/home/we`**: Zyxdrasil writes to `/home/we/...` as on a norns; programs started by
  the launcher see Zyxdrasil's home there. Nothing is made at `/home/we`.
- **Sound** through PipeWire's JACK.

## Credits and licence

- [norns](https://github.com/monome/norns) by monome and its contributors (GPL-3)
- [Zyxdrasil](https://github.com/hallmar/zyxdrasil) and its authors (GPL-3)
- [SuperCollider](https://supercollider.github.io), [libmonome](https://github.com/monome/libmonome),
  [audiowaveform](https://github.com/bbc/audiowaveform), [waf](https://waf.io)

GPL-3, see `LICENSE.txt`.
