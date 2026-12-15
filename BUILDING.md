# Zyxdrasil for Linux: building and releasing

How to build this framework from source, run a checkout, bring in a new version of
Zyxdrasil, and make a release. To install and use Zyxdrasil, see [readme.md](readme.md).
How the parts fit together: [SYSTEM_DIAGRAM.md](SYSTEM_DIAGRAM.md). What it does on the
network: [SECURITY.md](SECURITY.md).

Built and tested on Ubuntu 24.04 and Linux Mint 22 (x86_64), with PipeWire.

## Setup and build

```
linux/setup-deps.sh       # once: apt packages (sudo), the submodules, waf 2.1, libmonome
linux/build.sh            # into build/; --debug: with the virtual grid and arc
linux/tests/run.sh        # the tests
linux/zyxdrasil.sh        # run it; --terminal: norns' Lua prompt in this terminal
linux/dev.sh [--debug] [--terminal]   # all three: build, test, run
linux/install.sh          # the DAW plugin into ~/.vst3 ~/.clap ~/.lv2, and a menu entry
```

`setup-deps.sh` installs the build packages, SuperCollider, `pipewire-jack` and `jackd2`,
and what Zyxdrasil's programs use: `aubio-tools`, `sox`, audiowaveform, and `golang-go`
to build them. Ubuntu has no audiowaveform package, and BBC's release page has no Ubuntu
24.04 build, so it installs BBC's Debian 13 `.deb` (pinned by sha256; the same library
versions as Ubuntu 24.04). waf goes into `deps/linux` (the waf in norns doesn't run on
Python 3.12), and libmonome, pinned at the top of the script, into `/usr/local`.
`--no-apt` skips what needs apt.

`build.sh`:
1. copies `third-party/norns` (monome/norns v3.0.2, never changed) to `build/norns-src`,
   applies `patches/norns/` in order, and adds `src/standins` and `lua/`;
2. builds norns, the `/home/we` library, the plugin host and the DAW bridge with waf
   (`wscript`) into `build/waf`; configured again when `wscript` changed;
3. builds Zyxdrasil's programs into `build/zyxdrasil` (`linux/build-zyxdrasil.sh`);
4. builds the DAW plugin with DPF into `build/daw-plugin` (`src/plugin/Makefile`; its log
   is `build/daw-plugin.log`).

`build/waf/build-kind` says whether it was a release or a debug build. Only a debug build
(`--debug`) has the virtual grid and arc; the tests check the program against it.

`install.sh` makes links, so a new build is picked up; `--uninstall` takes them away.
Don't use it beside the package: the DAW would find the plugin twice.

## Run a checkout

```
linux/zyxdrasil.sh              # logs in ~/zyxdrasil
linux/zyxdrasil.sh --terminal   # norns' Lua prompt and log in this terminal
```

Zyxdrasil's home is `~/zyxdrasil` (`ZYXDRASIL_HOME` for another folder). norns and
SuperCollider run with it as their `HOME`, laid out as a norns' `/home/we`: `norns` (a link
to `build/norns-src`), `dust` (with `dust/code/zyxdrasil` a link to `build/zyxdrasil`),
`matronrc.lua`, `audio.conf`, `rack/`, and the logs: `norns.log`, `sclang.log`,
`plugin_rack.log`, `daw_bridge.log`, the run before's as `<name>.1`. The package and a
checkout can share the home: whichever starts moves the two links to its own files.

SYSTEM > RESTART and SYSTEM > AUDIO's APPLY start norns and SuperCollider again; SLEEP
and closing the window quit.

**Audio.** norns joins PipeWire through its JACK library, so the sound card stays shared
with the desktop and the DAW. SYSTEM > AUDIO sets the sample rate and buffer
(`~/zyxdrasil/audio.conf`, read at every start).

**The DAW plugin.** `build/daw-plugin` has `Zyxdrasil.vst3`, `Zyxdrasil.clap` and
`Zyxdrasil.lv2`: a stereo effect that takes MIDI. The launcher starts `daw_bridge` with
norns; the plugin's "Zyxdrasil answers" output is 1 while the bridge answers.
- **Sound:** while a DAW plays the plugin, the track's sound is Zyxdrasil's input and
  Zyxdrasil's sound goes back to the track (`src/audio/input_router.c`). When it stops, the
  connections are as before.
- **Clocks:** the DAW and PipeWire run on clocks of their own, often at different rates.
  The bridge resamples between them with libsamplerate and follows the drift
  (`src/bridge/clock_match.c`); `daw_bridge.log` says how far apart they were.
- **Latency:** the DAW's buffer and 128 frames, which the plugin reports to the DAW.
- **MIDI:** the track's MIDI comes from the ALSA port "Zyxdrasil DAW:DAW", connected to
  "Zyxdrasil:Zyxdrasil MIDI", norns' "virtual" device.

**The CLAP plugin host.** `build/waf/plugin_rack` (`src/rack`, with the CLAP SDK's headers
in `third-party/clap`) starts with norns and plays one CLAP plugin into Zyxdrasil's input
(SYSTEM > PLUGIN, the PLUG input). It logs to `plugin_rack.log`; `plugin_rack --scan
<file>` lists the plugins it finds. Its tests use a small test synth,
`linux/tests/rack_test_synth.c`.

## Changing norns

`third-party/norns` stays as monome published it. A change to norns is a patch in
`patches/norns/`, one purpose each, numbered in the order they apply, starting with the
header the others have (what it changes and why). To make one: change the copy in
`build/norns-src`, diff it against `third-party/norns`, and keep only that change's lines.
`linux/tests/run.sh` checks that norns is untouched, that every patch applies exactly
(no fuzz) and has its header. Our own Lua goes in `lua/`, beside norns' files, never in
place of one.

`linux/check-provenance.py --verdandi <checkout>` checks that none of this repository's
code is Verdandi's (an earlier macOS port of norns), at the commit its header names; the
test workflow runs it. Write new code; a plain line that matches by chance goes into
`linux/provenance-allow.txt` with its reason.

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
  gets a small wrapper that turns the norns' paths (`/home/we/...`) into this home's.
- **`/home/we`:** Zyxdrasil names it in places. `src/home_we` is a small library the
  launcher preloads into norns and SuperCollider: it turns `/home/we` into Zyxdrasil's
  home. Nothing is made at `/home/we`.
- **cjson:** `require("cjson")` gets the lua-cjson built into norns (patch 13).
- **audiowaveform**, which Zyxdrasil draws its waveforms with; in the package it is in
  `/opt/zyxdrasil/bin`, and one of the system's own is used first.
- **aubio** (`aubioonset`, for auto slices) and **sox**, from Ubuntu.

## Releasing a new Zyxdrasil

Every new version of Zyxdrasil reaches users as a new release of this framework:

1. **Commit Zyxdrasil.** In your Zyxdrasil checkout, commit the changes (push them too, so
   the commit exists on GitHub). The import takes the last commit only. Programs and
   scripts that Zyxdrasil runs directly (`lib/*/run.sh`) must be executable in git
   (`git update-index --chmod=+x <file>`); the build stops if one isn't.

2. **Import it,** on `main`:

   ```
   linux/import-zyxdrasil.sh ~/Documents/GitHub/zyxdrasil
   git status zyxdrasil          # what changed
   ```

   If it stops because a program would be copied, that file is prebuilt: add it to
   `linux/zyxdrasil-ignore.txt` and import again.

3. **Check what the framework has to follow.** Most releases need nothing here. Look for:
   - **a new or removed Go program** in `zyxdrasil/lib/` (a folder with a `go.mod`): add it
     to or remove it from `HELPERS` in `linux/build-zyxdrasil.sh`.
   - **changed Go modules** (`git diff --stat zyxdrasil/lib/*/go.mod`): update the module
     table in [SECURITY.md](SECURITY.md) (`go version -m build/zyxdrasil/lib/*/*` lists
     them after the build). `make-release.sh` collects their licences.
   - **a new program Zyxdrasil runs from the system** (like `sox` or `aubioonset`): add its
     package to the list in `linux/make-release.sh` (the loop starting
     `for p in supercollider-language`) and to the apt list in `linux/setup-deps.sh`.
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

5. **Set the version.** Raise `linux/VERSION` (for example `0.3.0` to `0.3.1`). The
   package and the plugin take it from there, and apt only upgrades to a higher version.
   For the release page, edit [linux/release-notes.md](linux/release-notes.md) now (or the
   release on GitHub afterwards).

6. **Commit and push.**

   ```
   git add -A zyxdrasil linux/VERSION      # and whatever step 3 changed
   git commit -m "Zyxdrasil <short commit>, release <version>"
   git push
   ```

7. **Tag the release.** The tag is `v` and the version in `linux/VERSION`:

   ```
   git tag v0.3.1
   git push origin v0.3.1
   ```

   GitHub Actions ([.github/workflows/linux-release.yml](.github/workflows/linux-release.yml))
   builds a release on a clean Ubuntu 24.04, runs the tests, and attaches
   `zyxdrasil_amd64.deb`, `Zyxdrasil-linux-x86_64-plugins.tar.gz` and
   `SHA256SUMS-linux.txt` to that tag's release. It makes the release, with
   `linux/release-notes.md` as its notes, if there is none yet. It stops if the tag
   doesn't match `linux/VERSION`.

8. **Check it.** On the release page, the three files are there. Then on a computer with
   Zyxdrasil installed, run the install line from [readme.md](readme.md) again, start
   Zyxdrasil, and `cat /opt/zyxdrasil/build/zyxdrasil/.source` shows the new commit.

## Making the release files yourself

```
linux/make-release.sh               # dist/zyxdrasil_amd64.deb
                                    # dist/Zyxdrasil-linux-x86_64-plugins.tar.gz
                                    # dist/SHA256SUMS-linux.txt
```

What the workflow runs; locally it's for trying a package before you tag. It builds a
release (`linux/build.sh`, no `--debug`; the DAW plugin anew), then packs the files:
- `/opt/zyxdrasil` is laid out as a checkout (`linux/`, `build/waf`, the parts of
  `build/norns-src` that run, `build/zyxdrasil`), with libmonome in `lib/` and
  audiowaveform in `bin/`, so the launcher runs from it unchanged;
- binaries are stripped and carry no build paths: it stops if any file contains the
  checkout's path or your home folder;
- nothing may use AVX (not every x86-64 PC has it), and Zyxdrasil's programs must be built
  for the x86-64 baseline (`GOAMD64=v1`);
- the dependencies come from the libraries the binaries load; a library it doesn't know
  stops it: add it to `PKG_OF`;
- the licences go into `/usr/share/doc/zyxdrasil`, those of Zyxdrasil's Go modules too.

`--no-build` packs `build/` as it is (it must be a release build). Try the package
without installing it: `apt-get install -s ./dist/zyxdrasil_amd64.deb`; or unpack it
(`dpkg-deb -x`) and run `opt/zyxdrasil/linux/zyxdrasil.sh` from there.

The file names carry no version, so `releases/latest/download/zyxdrasil_amd64.deb` always
points at the newest release that isn't a draft or pre-release. So every release needs the
Linux files, or the install line stops working. Running the workflow by hand (Actions >
linux release > Run workflow) only keeps the files as the run's artifact.

## Tests

```
linux/tests/run.sh [--no-build] [--verdandi <checkout>]
```

norns untouched and the patches; the window's drawing, keys and looks; the INPUT switch's
ports; the plugin host with a test synth; the DAW bridge's clock matching and the built
plugin against a stand-in bridge; the Zyxdrasil-only lock, the menu pages and audio
controls; the import and programs of the shipped Zyxdrasil; no build paths or `sudo` in
the programs; the build's kind (no virtual grid or arc in a release); with a debug build,
the virtual grid and arc. `--no-build` runs what needs no build (the test workflow, on
every push); `--verdandi` adds the provenance check.

## Names

Everything the user sees is named Zyxdrasil: the framework exists only to run it. norns,
the engine inside, is monome's; its own readme is at
[monome/norns](https://github.com/monome/norns).
