# Security and privacy

What Zyxdrasil for Linux does on your network, what it protects, and where every piece of
its code comes from. Checked on 2026-12-15, with the 0.3.0 package; the method is at the
end, so you can repeat it.

## In short

- **The internet:** never. Zyxdrasil comes in the package, so the app has nothing to
  download: no updates, no tracking, no analytics, no crash reports. A new version of
  Zyxdrasil comes as a new package, which you download and install yourself.
- **Your local network (LAN):** the app announces itself and listens for OSC, as a norns
  does, and Zyxdrasil looks for other norns. Details below.
- **Only this computer:** the DAW bridge, the plugin host's socket, norns' sidecar and the
  internal OSC ports. Nothing listens for code to run: there is no web editor and no code
  REPL.
- **CLAP plugins you load** (SYSTEM > PLUGIN) are programs from their makers. They run in a
  separate process with your rights; what they do is up to them. See
  [CLAP plugins](#clap-plugins).

## The internet

Nothing. norns' WIFI, UPDATE and SETTINGS menus are taken out (patch 10), its "update"
action is refused, and nothing runs through `sudo` (patch 07). Zyxdrasil's own installer
for the norns (`lib/install.sh`, which downloads programs) isn't in the package: the
framework builds those programs from Zyxdrasil's source instead (see
[Zyxdrasil](#zyxdrasil)).

Only building the package uses the internet: apt, the pinned sources below, and the Go
modules of Zyxdrasil's programs.

## Your local network

| What | Port | Notes |
|---|---|---|
| mDNS announcement | 5353/udp, through avahi | at every start norns announces a service called "norns" (`_osc._udp`), so OSC apps on the LAN can find it (norns' `matron/src/osc.cc`). avahi, the system's service, sends it; it never leaves the LAN. |
| OSC in, from the LAN | 10111/udp, all interfaces | how a norns takes OSC from other devices (TouchOSC, other norns, Zyxdrasil's peer link). Anyone on your network can send it OSC messages. As norns has it. |
| SuperCollider's language | 57120/udp, all interfaces | sclang has no setting to listen on one address. scsynth, which sclang starts, holds the same socket. Only the app's own programs use it. |
| Ableton Link | 20808/udp, multicast (224.76.78.75) | **off unless you choose "link" as the clock source** (PARAMS > CLOCK). Then it finds Link apps on the LAN. |
| Zyxdrasil's peer link (`oscconnect`) | 9889/udp multicast, 8765/udp in | Zyxdrasil's own program, see [For Zyxdrasil](#for-zyxdrasil). |

## Only this computer

| What | Where | Notes |
|---|---|---|
| matron's internal OSC | 8888/udp, loopback only | from crone and SuperCollider ([Protection](#protection)). |
| crone's internal OSC | 9999/udp, loopback only | the same. |
| scsynth | 127.0.0.1:57110/udp | SuperCollider's sound server (its default address). |
| the DAW bridge | 127.0.0.1:10200/udp | the DAW plugin's other end ([The DAW bridge](#the-daw-bridge)). |
| the plugin host | `~/zyxdrasil/.plugin-rack.sock` (UNIX socket) | between norns and `plugin_rack`: load, unload, open the window. Made with umask 077: only you can connect. |
| norns' sidecar | `$XDG_RUNTIME_DIR/zyxdrasil-sidecar.ipc` (UNIX socket; `/run/user/<uid>`) | matron's way of running shell commands (`os.execute`, `util.os_capture`) without forking itself. Mode 600: only you can connect ([Protection](#protection)). |

The input router in norns (`src/audio/input_router.c`) runs one program itself, not through
the sidecar and without a shell: WirePlumber's `wpctl inspect @DEFAULT_AUDIO_SOURCE@`, to
learn the default input's name for SYSTEM > AUDIO. Its arguments are fixed, it only
reads, and it is stopped after a second.

Zyxdrasil's other programs (`aubiogo`, `osccpu`) listen on nothing; they send
their results as OSC to 127.0.0.1:10111.

matron and sclang run without a REPL. `norns.log` and `sclang.log` in `~/zyxdrasil` are
their logs (the previous run's as `norns.log.1` and `sclang.log.1`); they stay on your
computer. `zyxdrasil --terminal` gives matron's Lua prompt in that terminal only.

## Protection

Programs that run as you can already do anything you can, so this is about **other
devices on your network**, and other users of this computer.

**The internal OSC ports take nothing from the LAN** (patch 06). Ports 8888 and 9999 carry
commands between the app's own programs (audio levels, softcut, events into Lua). norns
listens for them on every interface, so any device on your network could send them
commands. liblo can't bind one address, so each socket is tied to the loopback interface
(`SO_BINDTODEVICE "lo"`); `ss -ulpn` shows them as `0.0.0.0%lo:8888` and
`0.0.0.0%lo:9999`.

> **Opening them again:** if a feature ever needs OSC from the LAN on 8888 or 9999, take
> `patches/norns/06-loopback-osc.patch` out. OSC from the LAN is meant for port 10111,
> which stays open.

**norns' sidecar is yours alone** (patch 21). The sidecar runs the shell commands matron
asks for. norns has its socket at `/tmp/norns-sidecar.ipc`, a fixed name in a folder
every user of the computer can write to: another user who made that name first would keep
the sidecar from starting, or receive matron's commands. Here it is in your own
`/run/user/<uid>` (`$XDG_RUNTIME_DIR`), or else in `~/zyxdrasil`, with mode 600.

**Only Zyxdrasil runs** (patch 09): norns refuses any other script, and mods are off, so
nothing in `~/zyxdrasil/dust` runs unless it is the Zyxdrasil the package brings.

**A release has no virtual grid or arc.** Their code is only in a debug build
(`linux/build.sh --debug`). There they are pseudo terminals only you can open
(`/dev/pts/N`, mode 600), while their windows are open.

## The DAW bridge

`daw_bridge` listens on UDP 127.0.0.1:10200, so nothing off this computer can reach it.
Any program on this computer can, and so can any other user of it: one that sends it sound
in the DAW plugin's format gets Zyxdrasil's sound back and can play MIDI into it, as a DAW
does. It answers one sender at a time; the others get nothing until that one stops. It
doesn't run code or touch files: what it takes is checked (a fixed header, the sizes of
each kind of message) and the rest is dropped.

## CLAP plugins

The plugin host (`plugin_rack`) loads only the `.clap` files you installed, from
`~/.clap`, `/usr/lib/clap` and `/usr/local/lib/clap` (and `CLAP_PATH`). It loads one only
when you pick it in SYSTEM > PLUGIN, or at the start when you picked it last time. It
doesn't download plugins, and has nothing on the network itself.

A plugin is native code: once loaded, it can do anything you can, like any program you
install. Install plugins only from makers you trust. What a plugin does on the network is
its own business; the host doesn't limit it. It runs in its own process, outside norns, with
your real home (where plugins keep their settings and ROMs). The host's own files are in
`~/zyxdrasil/rack`, readable only by you: the plugin's path, its saved state, and the list
of plugins found.

## Where the code comes from

### norns and this framework

norns is `third-party/norns`, monome/norns at **v3.0.2**
(`cc4ba9e75ff6e97165895421780a6a9e0a8e284b`), never changed: `linux/tests/run.sh` checks
that it is untouched and at that tag. Every change to it is a patch in `patches/norns/`,
each with a header saying why. The rest is this repository's own code (`src/`, `lua/`,
`linux/`).

### Zyxdrasil

The script is a copy of Zyxdrasil (`github.com/hallmar/zyxdrasil`) in `zyxdrasil/`, made by
`linux/import-zyxdrasil.sh` from one commit; `zyxdrasil/.source` names it (now
`8e9bfd86340710d6e07ad110bbf6d3362499c8a6`). The import:
- copies only files git tracks at that commit, never local leftovers or uncommitted changes;
- leaves out what `linux/zyxdrasil-ignore.txt` lists: the norns installer and every
  prebuilt program (ARM builds, `cjson.so`, `audiowaveform`, aubio);
- stops if any other program (an ELF file) would come along.

So the package holds no program that can't be checked against its source. Its three
programs (`aubiogo`, `oscconnect`, `osccpu`) are built from the Go source in the copy, by
`linux/build-zyxdrasil.sh`:
- with Ubuntu's Go (`golang-go`, 1.22), and never another one (`GOTOOLCHAIN=local`);
- with `-mod=readonly`: only the module versions in each `go.mod`, and each download must
  match its hash in `go.sum`;
- as static programs (`CGO_ENABLED=0`), for any 64-bit PC (`GOAMD64=v1`).

On your computer the script is `/opt/zyxdrasil/build/zyxdrasil`, owned by root, so the app
can't change it. `~/zyxdrasil/dust/code/zyxdrasil` is a link to it.

The Go modules in those programs (as `go version -m` lists them), each fixed by `go.sum`:

| Module | Version |
|---|---|
| github.com/hypebeast/go-osc | v0.0.0-20220308234300-cec5a8a1e5f5 |
| github.com/mitchellh/go-ps | v1.0.0 |
| github.com/schollz/logger | v1.2.0 |
| github.com/schollz/peerdiscovery | v1.6.12 |
| golang.org/x/net | v0.0.0-20220706163947-c90051bbdb60 |
| golang.org/x/sys | v0.0.0-20220704084225-05e143d24a9e |

Their licences are in the package (`/usr/share/doc/zyxdrasil/licenses`).

### Pinned sources

Everything that isn't from your distribution's archive is pinned by git commit or by
sha256, so a changed download stops the build.

| What | Pinned at | From |
|---|---|---|
| norns v3.0.2 | `cc4ba9e75ff6e97165895421780a6a9e0a8e284b` | github.com/monome/norns |
| softcut (in norns) | `ce870c55fae1b58fd357ca639bbfe0754c0760e4` | github.com/monome/softcut-lib |
| Ableton Link (in norns) | `adbbb529831c22edecba20e983343b3b23a73f60` | github.com/Ableton/link |
| lua-cjson (in norns) | `e8972ac754788d3ef10a57a36016d6c3e85ba20d` | github.com/mpx/lua-cjson |
| concurrentqueue (in norns) | `593df78ec309be7a7b456b3334025ccade1d2d66` | github.com/cameron314/concurrentqueue |
| readerwriterqueue (in norns) | `211616e0554f93152ab3108b8d93fbc23174a9d9` | github.com/cameron314/readerwriterqueue |
| DPF (the DAW plugin) | `4238e1c7f0351bbe488d79f0899c540543ac7583` | github.com/DISTRHO/DPF |
| CLAP SDK 1.2.9 (the plugin host; headers only, MIT) | `cd94482ba5941ae410809b6fbaed3bc851044270` | github.com/free-audio/clap |
| libmonome v1.4.11 | `9055ea22fd824839be821c10f6e9b13e9d2aa3cd` | github.com/monome/libmonome |
| waf 2.1.9 (build tool) | sha256 `e235eeac6d34f039834e355a738298416a92a17defd1b6e1eae48488ba4a6864` | waf.io |
| audiowaveform 1.10.2 (amd64) | sha256 `4208706c6ae5ffb5761dddf8294eaf648c7ba9fb4d6fc6ec9f021d1bb109ea6e` | github.com/bbc/audiowaveform releases |

norns' own submodules are at the commits norns v3.0.2 pins (its doctest and trompeloeil
are for its tests, and aren't built here).

### GitHub Actions

The release and test workflows (`.github/workflows/`) use actions pinned by commit, so a
moved tag can't change what runs:

| Action | Commit | Tag |
|---|---|---|
| actions/checkout | `3d3c42e5aac5ba805825da76410c181273ba90b1` | v7.0.1 |
| actions/upload-artifact | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` | v7.0.2 |

### Package dependencies

The `.deb` depends only on packages from Ubuntu's archive (Linux Mint uses the same), which
apt checks against the archive's signing keys. `linux/make-release.sh` works most of them
out from the libraries the programs load. Each one, and why:

| Package | Needed by |
|---|---|
| libc6, libstdc++6, libgcc-s1 | every program (the C and C++ runtime) |
| libsdl2-2.0-0 | the window |
| libcairo2, libfreetype6, fonts-dejavu-core | drawing the screen; the window's font |
| liblua5.3-0 | matron, which runs Zyxdrasil (Lua) |
| liblo7 | OSC |
| libnng1 | norns' sidecar |
| libjack-jackd2-0 \| libjack0, jackd2, pipewire-jack | audio (PipeWire's JACK library; jackd2 for `jack_lsp`) |
| wireplumber | `wpctl`: the default input's name for SYSTEM > AUDIO (PipeWire's session manager, on every Ubuntu and Mint desktop) |
| libasound2t64 | MIDI |
| libudev1, libevdev2 | finding grids, MIDI devices and keyboards |
| libsndfile1 | reading and writing audio files |
| libsamplerate0 | the DAW bridge (matching the DAW's clock) |
| libx11-6 | the plugin host: a CLAP plugin's own window |
| libavahi-compat-libdnssd1 | the mDNS announcement |
| supercollider-language, supercollider-server, sc3-plugins-language, sc3-plugins-server | the sound engine |
| libgd3, libmad0, libid3tag0, libboost-program-options1.83.0, libboost-filesystem1.83.0 | audiowaveform (waveform pictures) |
| aubio-tools | auto slices (onset detection, through `aubiogo`); it also brings libavcodec and libavformat, which Zyxdrasil checks for |
| sox | sample conversion (`aubiogo`) |
| procps, util-linux | `pgrep`, `pkill` and `flock` in the launcher |

None is needed only for building. The package also ships libmonome (built from the pinned
commit above, in `/opt/zyxdrasil/lib`), audiowaveform (BBC's build, pinned above, in
`/opt/zyxdrasil/bin`) and Zyxdrasil with its programs.

## For Zyxdrasil

Notes on the Zyxdrasil script (`github.com/hallmar/zyxdrasil`), which this framework ships
unchanged. They are for its author; nothing here changes it.

1. **Peer discovery (`lib/oscconnect`).** At start it looks for other norns on the LAN for
   30 minutes: every 2 seconds it sends a 5-byte "norns" packet to the multicast group
   239.255.255.250, port 9889 (the `peerdiscovery` library). It listens on port 9889 and, for
   OSC, on port 8765, both on every interface (IPv4 and IPv6), and sends its own LAN address
   to each norns it finds. It runs here as on a norns: the package builds it, and Zyxdrasil
   starts it at every start.
2. **`lib/install.sh`** runs `sudo apt`, copies the prebuilt aubio from `lib/aubio/` into
   `/usr/local`, and downloads the demo samples (`schollz/zxcvbn`'s data pack) without
   checking them. It isn't in the package (the import leaves it out), so it never runs
   here. On a norns, pinning that download by sha256 would be safer.
3. **Prebuilt programs in git.** `lib/` holds compiled programs (ARM builds of the helpers,
   `audiowaveform`, `cjson.so`, aubio's `aubioonset` and `libaubio.so`) that can't be
   checked against their source. This framework doesn't use them (it builds the helpers
   from their Go source); on a norns they are what runs. Building them in Zyxdrasil's CI
   would make them checkable.

## How this was checked

On Ubuntu 24.04 (amd64), 2026-12-15, with the 0.3.0 package (`linux/make-release.sh`)
unpacked into a scratch folder and run from there, with an empty home:

1. **The code.** The patches, `src/` and `linux/` were searched for sockets, `curl`,
   `wget`, URLs, `exec` and `sudo`; Zyxdrasil's programs as before: `aubiogo` runs
   `aubioonset` and `sox`, `osccpu` runs `getconf`, `oscconnect` is the peer link, and the
   others only send OSC to 127.0.0.1. `linux/tests/run.sh` checks that no program has
   `sudo` or a build path in it.
2. **The running app,** under `strace -f -e trace=connect,sendto,sendmsg,bind` for the
   whole run (the launcher and everything it starts): start, Zyxdrasil and its
   SuperCollider engine loaded, its programs running, about 45 seconds, then a normal quit,
   after which no process was left.
3. **The results:**
   - **The internet:** nothing. Every address sent to was 127.0.0.1, except
     `oscconnect`'s multicast (239.255.255.250:9889). No program of the app sent a DNS
     query; their name lookups went to the system's name service cache (nscd), as every
     program's do.
   - **UNIX sockets:** PipeWire, D-Bus (avahi's announcement among others), the plugin
     host's socket, the sidecar's, the system log. (This run was before patch 21; with
     it, the sidecar's socket is `/run/user/<uid>/zyxdrasil-sidecar.ipc`, mode 600,
     checked in a run of its own.)
   - **Listening (`ss -tulpn`):** exactly the ports in the tables above, with 8888 and 9999
     as `0.0.0.0%lo`.
   - **Files:** the home got only `~/zyxdrasil`; nothing was written into the script folder.
4. **The pins.** norns is checked by the tests (untouched, at v3.0.2). The commits of
   DPF, the CLAP SDK and libmonome are those checked against their projects' histories on
   2026-12-12, and the sha256 sums are checked at every download. The Go modules are
   checked against `go.sum` at every build.
5. **The tests.** `linux/tests/run.sh`.

A packet capture (`tcpdump`, which needs root) wasn't made for this version. To make one:
start `sudo tcpdump -i any -w capture.pcap 'not (net 127.0.0.0/8 or host ::1)'`, start
Zyxdrasil, use it, stop both, and read the capture with `tcpdump -nn -r capture.pcap`. The
capture includes your other programs' traffic too.

## Reporting a problem

Open an issue on this repository's GitHub page. For something that shouldn't be public
yet, ask there for a private way to send it first.
