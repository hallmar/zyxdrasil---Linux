# Zyxdrasil for Linux: building and releasing

How to build this framework from source, run a checkout, bring in a new version of
Zyxdrasil, and make a release. To install and use Zyxdrasil, see [readme.md](readme.md).
How the parts fit together (with diagrams): [SYSTEM_DIAGRAM.md](SYSTEM_DIAGRAM.md).

The framework is built and tested on Linux Mint 22 (Ubuntu noble), x86_64, with PipeWire.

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
audiowaveform, and `golang-go`, which builds Zyxdrasil's programs. Ubuntu has no
audiowaveform package, and BBC's release page has no Ubuntu 24.04 build, so setup-deps
installs BBC's Debian 13 `.deb` (pinned, checked with sha256). That build uses the same
library versions as Ubuntu 24.04.

`install.sh --link` symlinks the plugins instead of copying them. `--uninstall` removes
them, and `--no-launcher` skips the menu entry.

To build by hand, run `deps/linux/bin/waf configure --desktop && deps/linux/bin/waf`, then
`make -C linux/plugin` and `linux/build-zyxdrasil.sh`. On x86, `--desktop` turns on the
Linux PC build (`NORNS_LINUX_PC`). `--linux-pc` forces it on other CPUs. This build leaves
out the Pi hardware (GPIO, the SSD1322 OLED, the battery and i2c).

## Run a checkout

```
linux/zyxdrasil.sh              # logs in ~/zyxdrasil/norns.log and sclang.log
linux/zyxdrasil.sh --terminal   # matron's REPL and log in this terminal
```

Zyxdrasil's home is `~/zyxdrasil`; set `NORNS_HOME` to use another folder. Inside it, the
norns engine sees the same layout as `/home/we` on a norns: `norns` (a link to this
repository, made on the first start), `dust`, `matronrc.lua` and the logs (`norns.log`,
`sclang.log`, `plugin_bridge.log`, `plugin_rack.log`; the previous run's as `norns.log.1`,
`sclang.log.1` and `plugin_rack.log.1`).
There is no REPL besides `--terminal`'s, and nothing to open in a browser.

`dust/code/zyxdrasil` is a link to the Zyxdrasil this framework ships: `build/zyxdrasil` in
a checkout, `/opt/zyxdrasil/zyxdrasil` (read-only) from the package. A folder found there
instead (a copy from before) is moved to `~/zyxdrasil/zyxdrasil-old-<date>`, out of `dust`,
so SuperCollider doesn't compile its engine twice.

The package and a checkout can share `~/zyxdrasil`. Whichever one you start moves the
`~/zyxdrasil/norns` and `dust/code/zyxdrasil` links to its own tree. If you use the package,
uninstall plugins you copied with `linux/install.sh` (`linux/install.sh --uninstall`), or
the DAW finds Zyxdrasil twice.

SYSTEM > RESTART and SYSTEM > AUDIO restart norns, and SLEEP quits it.

**Audio.** When PipeWire runs, norns joins it through PipeWire's JACK library, so the sound
card stays shared with the desktop and the DAW. SYSTEM > AUDIO sets the sample rate and
buffer size; `NORNS_JACK_RATE` and `NORNS_JACK_PERIOD` override them. Without PipeWire, or
with `NORNS_JACKD=1`, norns starts its own `jackd` on ALSA (`NORNS_JACK_DEVICE`, default
`hw:0`). The card is then norns' alone.

**The plugin.** `build/plugin` contains `Zyxdrasil.vst3`, `Zyxdrasil.clap` and
`Zyxdrasil.lv2`: a stereo effect with MIDI input. Start Zyxdrasil (`linux/zyxdrasil.sh`),
which also starts `build/linux/plugin_bridge`; the plugin's "norns connected" output turns 1
once the bridge answers.
- **Audio:** the plugin's input appears on norns' inputs and the plugin's output is norns'
  output. Plugin and bridge talk over UDP on 127.0.0.1:10200, in blocks of 128 frames.
- **Different sample rates:** the DAW and norns may run at different sample rates and
  buffer sizes. The bridge resamples with libsamplerate and corrects clock drift.
  `plugin_bridge.log` reports how far apart the two clocks are.
- **Latency:** the plugin reports its latency to the DAW, so tracks stay aligned.
- **MIDI:** the track's MIDI reaches Zyxdrasil as the MIDI device "virtual". The bridge
  subscribes the ALSA sequencer port "Zyxdrasil plugin:DAW" to norns' virtual port.

**The CLAP plugin host.** `build/linux/plugin_rack` (from `linux/rack/`, with the CLAP SDK's
headers in the submodule `third-party/clap`) starts with Zyxdrasil and plays one CLAP plugin
into norns' input (SYSTEM > PLUGIN, the PLUG input; [SYSTEM_DIAGRAM.md](SYSTEM_DIAGRAM.md#4-a-clap-plugin-in-zyxdrasils-input)).
It needs libx11-dev to build (`linux/setup-deps.sh` installs it); without it waf skips the
host and says so. It logs to `plugin_rack.log`. `plugin_rack --scan <file>` lists the
plugins it finds. Its tests use a small test synth, `linux/tests/rack_test_synth.c`.

## The Zyxdrasil script

The script is part of this repository: [zyxdrasil/](zyxdrasil) is a copy of
[hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil), exactly as it runs on a norns.
Never edit it here: change Zyxdrasil in its own repository, then import it again (below).

`linux/import-zyxdrasil.sh <your zyxdrasil checkout>`:
- copies the checkout's last commit: only files git tracks, never local leftovers.
  Uncommitted changes stay behind (it says so);
- leaves out what [linux/zyxdrasil-ignore.txt](linux/zyxdrasil-ignore.txt) lists: the
  norns' installer (`lib/install.sh`) and every prebuilt program;
- stops if another program would come along, and replaces `zyxdrasil/` as a whole;
- records the commit in `zyxdrasil/.source`.

On a norns, Zyxdrasil's installer downloads what it needs. Here the framework provides it:
- **its programs** (auto slices, the CPU meter, the peer link, reloading pages):
  `linux/build-zyxdrasil.sh` builds the ones its `HELPERS` line lists (now `aubiogo`,
  `acrostic`, `oscconnect`, `osccpu` and `oscnotify`) from their Go source in the copy,
  into `build/zyxdrasil/lib/<name>/<name>`, where Zyxdrasil looks for them. `oscnotify`
  gets a small wrapper: `run.sh` gives it the norns' paths (`/home/we/...`), which the
  wrapper turns into this home's. (Lua's own `/home/we` paths are handled by
  `lua/core/virtual_home.lua`, and `require("cjson")` gets the cjson built into matron.)
- **audiowaveform**, which Zyxdrasil draws its waveforms with (Ubuntu has no package of it),
  in `/opt/zyxdrasil/bin`; an audiowaveform installed on the system is used first.
- **aubio** (`aubioonset`, for auto slices) and **sox**, from Ubuntu (package dependencies).

## Releasing a new Zyxdrasil

Every new version of Zyxdrasil reaches users as a new release of this framework. The steps,
from a new Zyxdrasil to the install line giving it to everyone:

1. **Commit Zyxdrasil.** In your Zyxdrasil checkout, commit the changes (push them too, so
   the commit exists on GitHub). The import takes the last commit only. Programs and
   scripts that Zyxdrasil runs directly (`lib/*/run.sh`) must be executable in git
   (`git update-index --chmod=+x <file>`); the build stops if one isn't.

2. **Import it.** In this repository, on the branch you release from (`main`):

   ```
   linux/import-zyxdrasil.sh ~/Documents/GitHub/zyxdrasil
   git status zyxdrasil          # what changed
   ```

   It prints the commit it took, and a note if your checkout had uncommitted changes. If
   it stops because a program would be copied, that file is prebuilt: add it to
   `linux/zyxdrasil-ignore.txt` and import again.

3. **Check what the framework has to follow.** Most releases need nothing here. Look for:
   - **a new or removed Go program** in `zyxdrasil/lib/` (a folder with a `go.mod`): add it
     to or remove it from `HELPERS` in `linux/build-zyxdrasil.sh`.
   - **changed Go modules** (`git diff --stat zyxdrasil/lib/*/go.mod`): update the module
     table in [SECURITY.md](SECURITY.md) (`go version -m build/zyxdrasil/lib/*/*` lists
     them after the build). Their licences are collected by `make-release.sh`.
   - **a new program Zyxdrasil runs from the system** (like `sox` or `aubioonset`): add its
     package to the package list in `linux/make-release.sh` (the loop starting
     `for p in supercollider-language`) and to `PKGS` in
     `linux/setup-deps.sh`.
   - **new network use** (`grep -rn "net\.\|http\|Listen\|Dial" zyxdrasil/lib/*/main.go`,
     `curl`/`wget` in the Lua): describe it in SECURITY.md.
   - **the commit** named in SECURITY.md's "Zyxdrasil" section: the new one, from
     `zyxdrasil/.source`.

4. **Build and try it.**

   ```
   linux/build.sh
   linux/tests/run.sh
   linux/zyxdrasil.sh            # play with it; check norns.log for errors
   ```

5. **Set the version.** Raise `linux/VERSION` (for example `0.1.9` to `0.1.10`). The
   package and the plugin both take it from there, and apt only upgrades to a higher
   version. If you want the release page to say what's new, edit
   [linux/release-notes.md](linux/release-notes.md) now (or the release on GitHub
   afterwards).

6. **Commit and push.**

   ```
   git add -A zyxdrasil linux/VERSION      # and whatever step 3 changed
   git commit -m "Zyxdrasil <short commit>, release <version>"
   git push
   ```

7. **Tag the release.** The tag must be `v` and the version in `linux/VERSION`:

   ```
   git tag v0.1.10
   git push origin v0.1.10
   ```

   GitHub Actions ([.github/workflows/linux-release.yml](.github/workflows/linux-release.yml))
   builds on a clean Ubuntu 24.04 and attaches `zyxdrasil_amd64.deb`,
   `Zyxdrasil-linux-x86_64-plugins.tar.gz` and `SHA256SUMS-linux.txt` to that tag's release.
   It creates the release, with `linux/release-notes.md` as its notes, if there is none yet.
   It stops if the tag doesn't match `linux/VERSION`.

8. **Check it.** On the release page, the three files are there. Then on a computer with
   Zyxdrasil installed, run the install line from [readme.md](readme.md) again, start
   Zyxdrasil, and `cat /opt/zyxdrasil/zyxdrasil/.source` shows the new commit.

## Making the release files yourself

```
linux/make-release.sh               # dist/zyxdrasil_amd64.deb
                                    # dist/Zyxdrasil-linux-x86_64-plugins.tar.gz
                                    # dist/SHA256SUMS-linux.txt
```

This is what the workflow runs; locally it's for trying a package before you tag. It
configures and builds again, then packs the files:
- binaries are stripped and carry no build paths: it stops if any file contains the
  checkout's path or your home folder;
- nothing may use AVX (not every x86-64 PC has it), and Zyxdrasil's programs must be built
  for the x86-64 baseline (`GOAMD64=v1`);
- package dependencies come from the libraries the binaries load. A library it doesn't
  know stops it; add it to `PKG_OF`;
- Zyxdrasil goes in as built (`build/zyxdrasil`, which must be from the copy in
  `zyxdrasil/` as it is), read-only in `/opt/zyxdrasil/zyxdrasil`. The licences of its Go
  modules go into `/usr/share/doc/zyxdrasil/licenses`.

`--no-build` packs the build as it is. Try the package without installing it:
`apt-get install -s ./dist/zyxdrasil_amd64.deb`.

The file names carry no version, so `releases/latest/download/zyxdrasil_amd64.deb` always
points at the newest release: the newest one that isn't a draft or pre-release. So every
release needs the Linux files, or the install line stops working. Running the workflow by
hand (Actions > linux release > Run workflow) only keeps the files as the run's artifact,
nothing is published.

## Tests

```
linux/tests/run.sh
```

runs every test that needs no running Zyxdrasil: the window's drawing and keys, the
virtual grid, arc and crow, importing into dust, the plugin adapter, the CLAP plugin host
(with a test synth), the Zyxdrasil-only lock, the menus and input modes, norns' own lua
tests, and the import and build of the Zyxdrasil script.
CI runs it on every push. Each test also says in its first lines how to run it alone.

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

TERM without glow, with the whole screen changing in full screen: 12 %. On a slow computer
in full screen, turn the glow off (SYSTEM > LOOK).

Most of the memory is matron with softcut's sample buffers (280 MB) and sclang (130 MB).

## Names

Everything the user sees is named Zyxdrasil: the framework only exists to run it. The name
is set in `matron/src/platform/linux/product.h`, and the plugin's names in
`linux/plugin/DistrhoPluginInfo.h`. norns, the engine inside, is monome's; its own readme
is at [monome/norns](https://github.com/monome/norns).
