# Zyxdrasil for Linux: building and running

This repository is the framework that runs Zyxdrasil on a Linux computer, on the norns
engine. It was built and tested on Linux Mint 22 (Ubuntu noble), x86_64, with PipeWire. It
gives you a window with the screen, keys and encoders, a virtual grid, arc, MIDI keyboard and
crow, and the MIC / SYS / OFF input switch, plus the norns engine (matron, crone, softcut,
SuperCollider), the Zyxdrasil script itself, and a VST3 / CLAP / LV2 plugin that puts
Zyxdrasil into a DAW track.

## Install a release

To install or update to the newest release, paste this line into a terminal (on Mint:
Ctrl+Alt+T) and press Enter:

```
cd /tmp && curl -fLO https://github.com/hallmar/zyxdrasil---Linux/releases/latest/download/zyxdrasil_amd64.deb && sudo apt install ./zyxdrasil_amd64.deb
```

apt also installs what Zyxdrasil needs. To check the download first, fetch
`SHA256SUMS-linux.txt` from the same address and run
`sha256sum -c --ignore-missing SHA256SUMS-linux.txt`.
Start **Zyxdrasil** from the menu, or run `zyxdrasil` in a terminal. The package puts the framework in
`/opt/zyxdrasil` and the plugins in `/usr/lib/vst3`, `/usr/lib/clap` and `/usr/lib/lv2`.
Zyxdrasil's home is `~/zyxdrasil`. Remove it all with `sudo apt remove zyxdrasil`.

The package and a checkout can share `~/zyxdrasil`. Whichever one you start moves the
`~/zyxdrasil/norns` link to its own tree. If you use the package, uninstall plugins you copied
with `linux/install.sh` (`linux/install.sh --uninstall`), or the DAW finds Zyxdrasil twice.

## Setup and build

```
linux/setup-deps.sh            # apt packages (sudo), submodules, waf 2.1, libmonome
linux/build.sh                 # waf configure (the first time), build, the plugins, then
                               # Zyxdrasil with its programs (build/zyxdrasil)
linux/install.sh               # plugins to ~/.vst3 ~/.clap ~/.lv2, plus a menu launcher
```

`setup-deps.sh` installs the build packages, SuperCollider, `jackd2` and `pipewire-jack`.
Pass `--no-apt` to skip apt. waf goes into `deps/linux`, because the waf bundled with the
repo does not run on Python 3.12. The libmonome version is pinned at the top of
`linux/setup-deps.sh`.

`setup-deps.sh` also installs the programs Zyxdrasil calls: `aubio-tools`, `sox` and
audiowaveform, and `golang-go`, which builds Zyxdrasil's programs. Ubuntu has no audiowaveform package,
and BBC's release page has no Ubuntu 24.04 build, so setup-deps installs BBC's Debian 13
`.deb` (pinned, checked with sha256). That build uses the same library versions as Ubuntu 24.04.

`install.sh --link` symlinks the plugins instead of copying them. `--uninstall` removes
them, and `--no-launcher` skips the menu entry.

To build by hand, run `deps/linux/bin/waf configure --desktop && deps/linux/bin/waf`, then
`make -C linux/plugin`. On x86, `--desktop` turns on the Linux PC build (`NORNS_LINUX_PC`).
`--linux-pc` forces it on other CPUs. This build leaves out the Pi hardware (GPIO, the
SSD1322 OLED, the battery and i2c).

## Run

```
linux/zyxdrasil.sh              # logs in ~/zyxdrasil/norns.log and sclang.log
linux/zyxdrasil.sh --terminal   # matron's REPL and log in this terminal
```

Zyxdrasil's home is `~/zyxdrasil`; set `NORNS_HOME` to use another folder. Inside it, the
norns engine sees the same layout as `/home/we` on a norns: `norns` (a link to this repository, made on
the first start), `dust`, `matronrc.lua` and the logs (`norns.log`, `sclang.log`,
`plugin_bridge.log`; the previous run's as `norns.log.1` and `sclang.log.1`). There is no
REPL besides `--terminal`'s, and nothing to open in a browser.

`dust/code/zyxdrasil` is a link to the Zyxdrasil this framework ships: `build/zyxdrasil` in
a checkout, `/opt/zyxdrasil/zyxdrasil` (read-only) from the package. A folder found there
instead (a copy from before) is moved to `~/zyxdrasil/zyxdrasil-old-<date>`, out of `dust`,
so SuperCollider doesn't compile its engine twice.

SYSTEM > RESTART and SYSTEM > AUDIO restart norns, and SLEEP quits it.

### Audio

When PipeWire runs, norns joins it through PipeWire's JACK library, so the sound card stays
shared with the desktop and the DAW. Input and output are the desktop's default devices,
which you choose in the system sound settings. SYSTEM > AUDIO sets the sample rate and
buffer size. `NORNS_JACK_RATE` and `NORNS_JACK_PERIOD` override them.

Without PipeWire, or with `NORNS_JACKD=1`, norns starts its own `jackd` on ALSA
(`NORNS_JACK_DEVICE`, default `hw:0`). The card is then norns' alone.

### The window

The screen is on the left; the column on the right holds the keys, the knobs and the
switches. Click K1–K3 to press them (K1 opens the menu, as on a norns). Turn E1–E3 by
dragging a knob or with the scroll wheel over it; over the screen the wheel turns E1, E2 or
E3 by the left, middle or right third, and elsewhere in the column the nearest knob. Under
the knobs:

| Control | Does |
|---|---|
| MIC | what norns' input hears, in turn: **MIC** the desktop's default input (microphone or interface), **SYS** the sound of every other app (a video in the browser, a synth), **OFF** nothing. SYS needs no loopback driver: norns links the other apps' PipeWire streams to its input. They still play through the speakers as usual, so norns' monitor of them goes to TAPE only. The choice is kept for the next start |
| GRID, ARC, KEYS, CROW | open or close a virtual device in a window of its own (also F6, F8, F7, F9). Scripts see them as a real grid, arc, MIDI device ("virtual") and crow |
| OUT, MUTE | the output level, as on the MIX page |
| NORNS, TERM | the window's look (below) |

A toggle that is on is underlined. Messages (such as an input that does not start) show
briefly in the screen's bottom right corner.

**F10** shows the screen only and back (kept for the next start). **F11** switches to full
screen, also the screen alone. The window is resizable.

**Two looks**, with the same controls in the same places:
- **NORNS**: dark and flat, as described above.
- **TERM**: a terminal. The screen glows like a phosphor display, and the column is drawn
  in a monospace font, with `[x]` boxes for the toggles and a bar of cells for OUT.
  - Palettes: **green**, **amber**, or **modern** (off-white on dark grey with a faint
    pixel grid).
  - **Glow** can be turned off.

To switch, click NORNS or TERM under MUTE, or press **F12**. Clicking TERM again steps
through the palettes. **SYSTEM > LOOK** in the norns menu sets the look, the palette and
the glow. The window keeps the look for the next start, in `~/zyxdrasil/.look`.

TERM with glow costs a little more CPU when the whole screen changes at once (see
[Hardware](#hardware)). On a slow computer in full screen, turn the glow off.

| Input | Does |
|---|---|
| Alt + 1 2 3 | K1 K2 K3 |
| Alt + Enter / Space | K3 |
| Alt + Esc / Backspace | K2 |
| Alt + Q W, A S, Z X | E1, E2, E3 down / up (with Shift, 5 steps) |
| Alt + arrows | E2 (up / down), E3 (left / right) |
| Alt + Esc | norns mode on or off: the keys above work without Alt. The title then ends in "· keys" |

Every other key goes to norns as a USB keyboard, so scripts that use one see it.

### Grids, arcs, crow and MIDI over USB

Plug them in while norns runs or before; norns finds them as it does on the device (udev).
Grids, arcs and crow are serial devices: your user must be in the `dialout` group. MIDI
devices need nothing extra. A USB keyboard, gamepad or other HID device also needs the
`input` group:

```
sudo usermod -aG dialout,input $USER    # then log out and in again
```

Do not run serialosc at the same time: it takes the grid away from norns.

## The plugin

`build/plugin` contains `Zyxdrasil.vst3`, `Zyxdrasil.clap` and `Zyxdrasil.lv2`: a stereo effect with
MIDI input. The plugin sends the track's audio
and MIDI to norns, and norns' output comes back into the track. Use it like this:

1. Start norns (`linux/zyxdrasil.sh`). This also starts `build/linux/plugin_bridge`.
2. Put Zyxdrasil on a track in the DAW. Its "norns connected" output turns 1 once the bridge
   answers. While norns is not running, the plugin passes the track's audio through
   unchanged.

- **Audio:** the plugin's input appears on norns' inputs and the plugin's output is norns'
  output. Plugin and bridge talk over UDP on 127.0.0.1:10200, in blocks of 128 frames.
- **Different sample rates:** the DAW and norns may run at different sample rates and
  buffer sizes. The bridge resamples with libsamplerate and corrects clock drift.
  `plugin_bridge.log` reports how far apart the two clocks are.
- **Latency:** the plugin reports its latency to the DAW, so tracks stay aligned.
- **MIDI:** the track's MIDI reaches scripts as the MIDI device "virtual". The bridge
  subscribes the ALSA sequencer port "Zyxdrasil plugin:DAW" to norns' virtual port.

## The Zyxdrasil script

The script is part of this repository: [zyxdrasil/](zyxdrasil) is a copy of
[hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil), exactly as it runs on a norns.
Don't edit it here; change Zyxdrasil, commit there, and copy it again:

```
linux/import-zyxdrasil.sh ../zyxdrasil   # your Zyxdrasil checkout: its last commit
linux/build.sh                           # or just linux/build-zyxdrasil.sh
git add -A zyxdrasil && git commit       # then a release
```

The import:
- copies the last commit: only files git tracks, never local leftovers. Uncommitted changes
  stay behind (it says so).
- leaves out what [linux/zyxdrasil-ignore.txt](linux/zyxdrasil-ignore.txt) lists: the
  norns' installer (`lib/install.sh`) and every prebuilt program;
- stops if another program would come along, and replaces `zyxdrasil/` as a whole;
- records the commit in `zyxdrasil/.source`.

On a norns, Zyxdrasil's installer downloads what it needs. Here the framework provides it:
- **its programs** (auto slices, the CPU meter, the peer link, reloading pages):
  `linux/build-zyxdrasil.sh` builds `aubiogo`, `acrostic`, `oscconnect`, `osccpu` and
  `oscnotify` from their Go source in the copy, into `build/zyxdrasil/lib/<name>/<name>`,
  where Zyxdrasil looks for them. `oscnotify` gets a small wrapper: `run.sh` gives it the
  norns' paths (`/home/we/...`), which the wrapper turns into this home's. (Lua's own
  `/home/we` paths are handled by `lua/core/virtual_home.lua`, and `require("cjson")` gets
  the cjson built into matron.)
- **audiowaveform**, which Zyxdrasil draws its waveforms with (Ubuntu has no package of it),
  in `/opt/zyxdrasil/bin`; an audiowaveform installed on the system is used first.
- **aubio** (`aubioonset`, for auto slices) and **sox**, from Ubuntu (package dependencies).

## Making a release

```
linux/make-release.sh               # dist/zyxdrasil_amd64.deb
                                    # dist/Zyxdrasil-linux-x86_64-plugins.tar.gz
                                    # dist/SHA256SUMS-linux.txt
```

The version is `linux/VERSION`; the plugin reports the same one. The script configures and
builds again, then packs the files. Binaries are stripped and carry no build paths: the
script stops if any file contains the checkout's path or your home folder. Package
dependencies come from the libraries the binaries load. A library it doesn't know stops
the script; add it to `PKG_OF`. Zyxdrasil goes in as built (`build/zyxdrasil`, which must
be from the copy in `zyxdrasil/` as it is), read-only in `/opt/zyxdrasil/zyxdrasil`; the
licences of its Go modules go into `/usr/share/doc/zyxdrasil/licenses`.

The usual way is GitHub Actions: [.github/workflows/linux-release.yml](.github/workflows/linux-release.yml)
builds on a clean Ubuntu 24.04. Pushing a tag `v<version>` that matches `linux/VERSION`
attaches the three files to that tag's release. If the release doesn't exist yet, the
workflow creates it with [linux/release-notes.md](linux/release-notes.md) as its notes.
Running the workflow by hand only keeps the files as the run's artifact. The file names carry
no version, so `releases/latest/download/zyxdrasil_amd64.deb` always points at the newest
release. That is the newest release that isn't a draft or pre-release, so every release
needs the Linux files, or that link stops working.

## Tests

```
linux/tests/run.sh
```

runs every test that needs no running Zyxdrasil: the window's drawing and keys, the
virtual grid, arc and crow, importing into dust, the plugin adapter, the Zyxdrasil-only
lock, the menus, norns' own lua tests, and the import and build of the Zyxdrasil script. CI runs it on every push. Each test also says in
its first lines how to run it alone.

## Hardware

Measured with Zyxdrasil running and its window open (Ubuntu 24.04, on a fast desktop CPU,
so a cheap PC needs a few times more CPU than shown):

| | CPU (of one core) | memory (PSS) |
|---|---|---|
| idle | 3 % | 520 MB |
| 8 tracks, a note each every 1/8 s | 12 % | 520 MB |

The window redraws only the part of the screen that changed, and nothing when a frame is
the same as the last. What drawing the window costs, at 30 frames a second (CPU of one
core):

| | in the window | full screen (1920×1080) |
|---|---|---|
| NORNS, a small part changing (a cursor, a playhead) | 0.5 % | |
| NORNS, the whole screen changing | 2.5 % | 10 % |
| TERM with glow, a small part changing | 0.9 % | 2.4 % |
| TERM with glow, the whole screen changing | 6.6 % | 22 % |

TERM without glow, with the whole screen changing in full screen: 12 %.

Most of the memory is matron with softcut's sample buffers (280 MB) and sclang (130 MB).
The release is built for any 64-bit PC: `make-release.sh` stops if a binary uses AVX, or
if Zyxdrasil's programs are not built for the x86-64 baseline (`GOAMD64=v1`).

## Names

Everything the user sees is named Zyxdrasil: the framework only exists to run it. The name
is set in `matron/src/platform/linux/product.h`, and the plugin's names in
`linux/plugin/DistrhoPluginInfo.h`. norns, the engine inside, is monome's.
