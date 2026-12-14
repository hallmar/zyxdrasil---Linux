# Security and privacy

What Zyxdrasil for Linux does on your network, what it protects, and where every piece of
its code comes from. Checked on 2026-12-12; the method is at the end, so you can repeat it.

## In short

- **The internet:** never. The Zyxdrasil script comes in the package, so the app has
  nothing to download: no updates, no tracking, no analytics, no crash reports. A new
  version of Zyxdrasil comes as a new package, which you download and install yourself.
- **Your local network (LAN):** the app announces itself and listens for OSC, as a norns
  does, and Zyxdrasil looks for other norns. Details below.
- **Only this computer:** the plugin bridge, the plugin host's control socket and the app's
  internal OSC ports. Nothing listens for code to run: there is no web editor and no code
  REPL.
- **CLAP plugins you load** (SYSTEM > PLUGIN) are programs from their makers. They run in a
  separate process with your rights; what they do is up to them. See
  [CLAP plugins](#clap-plugins).

## The internet

Nothing. The norns update checker (`lua/core/menu/update.lua`, which asks GitHub for norns
releases) is hidden: its menu isn't reachable here, and nothing calls it. Zyxdrasil's own
installer for the norns (`lib/install.sh`, which downloads programs) isn't in the package:
the framework builds those programs from Zyxdrasil's source instead (see
[Zyxdrasil](#zyxdrasil)).

Only building the package uses the internet: apt, the pinned sources below, and the Go
modules of Zyxdrasil's programs.

## Your local network

| What | Port | Notes |
|---|---|---|
| mDNS announcement | 5353/udp (avahi) | at every start, announces a service called "norns" (`_osc._udp`) so OSC apps on the LAN can find it (`matron/src/osc.cc`). Never leaves the LAN. |
| OSC in, from the LAN | 10111/udp, all interfaces | how a norns takes OSC from other devices (TouchOSC, other norns, Zyxdrasil's peer link). Anyone on your network can send it OSC messages. |
| SuperCollider's language | 57120/udp, all interfaces | sclang has no setting to listen on one address. The app's own processes use it. |
| Ableton Link | 20808/udp, multicast (224.76.78.75) | **off unless you choose "link" as the clock source** in PARAMS > CLOCK (`matron/src/clocks/clock_link.cc`). Then it finds Link apps on the LAN. |
| Zyxdrasil's peer link (`oscconnect`) | 9889/udp multicast, 8765/udp in | Zyxdrasil's own program, see [For Zyxdrasil](#for-zyxdrasil). |

## Only this computer

| What | Port | Notes |
|---|---|---|
| matron's internal OSC | 8888/udp, loopback only | for crone and sclang (see [Protection](#protection)). |
| crone's internal OSC | 9999/udp, loopback only | for matron and sclang (the same). |
| plugin bridge | 127.0.0.1:10200/udp | between the DAW plugin and the app. |
| scsynth | 127.0.0.1:57110/udp | SuperCollider's sound server (its default address). |
| the plugin host | `~/zyxdrasil/.plugin-rack.sock` (UNIX socket) | between Zyxdrasil and `plugin_rack`. Made with umask 077: only you can connect. Not a network port. |

Zyxdrasil's other programs (`aubiogo`, `osccpu`, `oscnotify`) listen on nothing; they send
their results as OSC to the app at 127.0.0.1:10111.

matron and sclang run without a REPL. `norns.log` and `sclang.log` in `~/zyxdrasil` are
their logs (the previous run's are kept as `norns.log.1` and `sclang.log.1`); they stay on
your computer. `zyxdrasil --terminal` gives matron's Lua REPL in that terminal only.

## Protection

Programs that run as you can already do anything you can, so this is about **other
devices on your network**.

**The internal OSC ports take nothing from the LAN** (`matron/src/oracle.cc`,
`crone/src/OscInterface.cpp`). Ports 8888 and 9999 carry commands between the app's own
processes (audio levels, softcut, events into Lua). They listened on every interface, so
any device on your network could send them commands. liblo can't bind one address, so each
socket is tied to the loopback interface (`SO_BINDTODEVICE "lo"`); `ss -ulpn` shows them as
`0.0.0.0%lo:8888` and `0.0.0.0%lo:9999`.

> **Opening them again:** if a feature ever needs OSC from the LAN on 8888 or 9999, remove
> the `SO_BINDTODEVICE` lines in those two files (each has a comment that points here).
> OSC from the LAN is meant for port 10111, which stays open.

Earlier versions also had maiden (a web editor on 127.0.0.1:5000) and two code REPLs
(127.0.0.1:5555 and 5556), each guarded against web pages. They are gone, with their
guards.

## CLAP plugins

The plugin host (`plugin_rack`, see [SYSTEM_DIAGRAM.md](SYSTEM_DIAGRAM.md#4-a-clap-plugin-in-zyxdrasils-input))
loads only the `.clap` files you installed, from `~/.clap`, `/usr/lib/clap` and
`/usr/local/lib/clap` (and `CLAP_PATH`). It loads one only when you pick it in SYSTEM >
PLUGIN, or at the start when you picked it last time. It doesn't download plugins, and has
nothing on the network itself.

A plugin is native code: once loaded, it can do anything you can, like any program you
install. Install plugins only from makers you trust. What a plugin does on the network is
its own business; the host doesn't limit it. It runs in its own process, outside norns, with
your real home (where plugins keep their settings and ROMs). The host's own files are in
`~/zyxdrasil/rack`, readable only by you: the plugin's path, its saved state, and the list
of plugins found.

## Where the code comes from

### Zyxdrasil

The script is a copy of Zyxdrasil (`github.com/hallmar/zyxdrasil`) in `zyxdrasil/`, made by
`linux/import-zyxdrasil.sh` from one commit; `zyxdrasil/.source` names it (now
`171d992f9a925bb38b345a39f4329525a0005097`). The import:
- copies only files git tracks at that commit, never local leftovers or uncommitted changes;
- leaves out what `linux/zyxdrasil-ignore.txt` lists: the norns installer and every
  prebuilt program (ARM builds, `cjson.so`, `audiowaveform`, aubio);
- stops if any other program (an ELF file) would come along.

So the package holds no program that can't be checked against its source. Its five
programs (`aubiogo`, `acrostic`, `oscconnect`, `osccpu`, `oscnotify`) are built from the Go
source in the copy, by `linux/build-zyxdrasil.sh`:
- with Ubuntu's Go (`golang-go`, 1.22), and never another one (`GOTOOLCHAIN=local`);
- with `-mod=readonly`: only the module versions in each `go.mod`, and each download must
  match its hash in `go.sum`;
- as static programs (`CGO_ENABLED=0`), for any 64-bit PC (`GOAMD64=v1`).

On your computer the script is `/opt/zyxdrasil/zyxdrasil`, owned by root, so the app can't
change it. `~/zyxdrasil/dust/code/zyxdrasil` is a link to it.

The Go modules in those programs (as `go version -m` lists them), each fixed by `go.sum`:

| Module | Version |
|---|---|
| github.com/bep/debounce | v1.2.1 |
| github.com/hypebeast/go-osc | v0.0.0-20220308234300-cec5a8a1e5f5 |
| github.com/mitchellh/go-ps | v1.0.0 |
| github.com/rjeczalik/notify | v0.9.2 |
| github.com/schollz/logger | v1.2.0 |
| github.com/schollz/peerdiscovery | v1.6.12 |
| golang.org/x/net | v0.0.0-20220706163947-c90051bbdb60 |
| golang.org/x/sys | v0.0.0-20220412211240-33da011f77ad, v0.0.0-20220704084225-05e143d24a9e |

Their licences are in the package (`/usr/share/doc/zyxdrasil/licenses`).

### Pinned sources

Everything that isn't from your distribution's archive is pinned by git commit or by
sha256, so a changed download stops the build. Each commit below is in the main history of
its project's official repository (checked 2026-12-12).

| What | Pinned at | From |
|---|---|---|
| softcut (crone) | `ce870c55fae1b58fd357ca639bbfe0754c0760e4` | github.com/monome/softcut-lib |
| DPF (the plugin) | `4238e1c7f0351bbe488d79f0899c540543ac7583` | github.com/DISTRHO/DPF |
| CLAP SDK 1.2.9 (the plugin host; headers only, MIT) | `cd94482ba5941ae410809b6fbaed3bc851044270` | github.com/free-audio/clap |
| Ableton Link | `adbbb529831c22edecba20e983343b3b23a73f60` | github.com/Ableton/link |
| lua-cjson | `e8972ac754788d3ef10a57a36016d6c3e85ba20d` | github.com/mpx/lua-cjson |
| concurrentqueue | `593df78ec309be7a7b456b3334025ccade1d2d66` | github.com/cameron314/concurrentqueue |
| readerwriterqueue | `211616e0554f93152ab3108b8d93fbc23174a9d9` | github.com/cameron314/readerwriterqueue |
| doctest (tests only) | `1da23a3e8119ec5cce4f9388e91b065e20bf06f5` | github.com/doctest/doctest |
| trompeloeil (tests only) | `2a633b923f32cebc336dc8a6a77e4c04f2238106` | github.com/rollbear/trompeloeil |
| libmonome | `9055ea22fd824839be821c10f6e9b13e9d2aa3cd` (v1.4.11) | github.com/monome/libmonome |
| waf 2.1.9 (build tool) | sha256 `e235eeac6d34f039834e355a738298416a92a17defd1b6e1eae48488ba4a6864` | waf.io |
| audiowaveform 1.10.2 (amd64) | sha256 `4208706c6ae5ffb5761dddf8294eaf648c7ba9fb4d6fc6ec9f021d1bb109ea6e` | github.com/bbc/audiowaveform releases |
| audiowaveform 1.10.2 (arm64) | sha256 `9c7ef10c97ef86422192583ac108d66d1a7ee6f29f049b28a3bb7f88b67ec0d1` | the same |

### GitHub Actions

The release and test workflows (`.github/workflows/`) use actions pinned by commit, so a
moved tag can't change what runs:

| Action | Commit | Tag |
|---|---|---|
| actions/checkout | `3d3c42e5aac5ba805825da76410c181273ba90b1` | v7.0.1 |
| actions/upload-artifact | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` | v7.0.2 |

### Package dependencies

The `.deb` depends only on packages from Ubuntu's archive (Linux Mint uses the same), which
apt checks against the archive's signing keys. Each one, and why:

| Package | Needed by |
|---|---|
| libc6, libstdc++6, libgcc-s1 | every program (the C and C++ runtime) |
| libsdl2-2.0-0 | the window |
| libcairo2, libfreetype6, fonts-dejavu-core | drawing the screen; the TERM look's font |
| liblua5.3-0 | matron, which runs Zyxdrasil (Lua) |
| liblo7 | OSC |
| libnng1 | matron (its internal messaging) |
| libjack-jackd2-0 \| libjack0, jackd2, pipewire-jack | audio (JACK, through PipeWire or jackd) |
| libasound2t64 | MIDI |
| libudev1, libevdev2 | finding grids, MIDI devices and keyboards |
| libsndfile1 | reading and writing audio files |
| libsamplerate0 | the plugin bridge (sample rate conversion) |
| libx11-6 | the plugin host: a CLAP plugin's own window |
| libavahi-compat-libdnssd1 | the mDNS announcement |
| supercollider-language, supercollider-server, sc3-plugins-language, sc3-plugins-server | the sound engine |
| libgd3, libmad0, libid3tag0, libboost-program-options1.83.0, libboost-filesystem1.83.0 | audiowaveform (waveform pictures) |
| aubio-tools | auto slices (onset detection, through `aubiogo`); it also brings libavcodec and libavformat, which Zyxdrasil checks for |
| sox | sample conversion (`aubiogo`) |
| procps | `pgrep`/`pkill` in the launcher (stopping helpers) |
| xdg-utils (recommended) | opening a folder of `dust` in your file manager, from the window |

None is needed only for building. The package also ships libmonome (built from the pinned
commit above), audiowaveform (BBC's build, pinned above) and Zyxdrasil with its programs
(above) in `/opt/zyxdrasil`.

## Kept as they are

- **The hidden norns menus.** The WIFI and UPDATE pages and their code are still in
  `lua/core` but aren't in the menu on Linux (`lua/core/menu/system.lua`).
- **The wifi code doesn't run.** On a norns, every start lists the saved network
  connections (`nmcli`) and prints them into the log. Here that's skipped
  (`lua/core/startup.lua`), so your connections and IP don't end up in `norns.log`.
- **sclang on all interfaces** (57120): SuperCollider has no setting for it.

## For Zyxdrasil

Notes on the Zyxdrasil script (`github.com/hallmar/zyxdrasil`), which this framework ships
unchanged. They are for its author; nothing here changes it.

1. **Peer discovery (`lib/oscconnect`).** At start it looks for other norns on the LAN for
   30 minutes: every 2 seconds it sends a 5-byte "norns" packet to the multicast group
   239.255.255.250, port 9889 (the `peerdiscovery` library). It listens on port 9889 and, for
   OSC, on port 8765, both on every interface (IPv4 and IPv6), and sends its own LAN address to
   each norns it finds. It runs here as on a norns: the package builds it, and Zyxdrasil
   starts it at every start. Checked by running it under `strace` and `ss`.
2. **`lib/install.sh`** runs `sudo apt`, copies the prebuilt aubio from `lib/aubio/` into
   `/usr/local`, and downloads the demo samples (`schollz/zxcvbn`'s data pack) without
   checking them. It isn't in the package (the import leaves it out), so it never runs
   here. On a norns, pinning that download by sha256 would be safer.
3. **Prebuilt programs in git.** `lib/` holds compiled programs (ARM builds of the helpers,
   `audiowaveform`, `cjson.so`, aubio's `aubioonset` and `libaubio.so`) that can't be
   checked against their source. This framework
   doesn't use them (it builds the helpers from their Go source); on a norns they are what
   runs. Building them in Zyxdrasil's CI would make them checkable.

## How this was checked

Run on Ubuntu 24.04 (amd64), 2026-12-12.

1. **The code.** Searched the C/C++, Lua, shell and Go for sockets, `curl`, `wget`, URLs,
   `exec` and `os.execute`, Zyxdrasil's programs included: `aubiogo` runs `aubioonset` and
   `sox`, `osccpu` runs `getconf`, `oscconnect` is the peer link, and the others only send
   OSC to 127.0.0.1. Found what the tables above list, and nothing else.
2. **The running app.** From an empty home (nothing of Zyxdrasil's there yet), with the
   script folder read-only as in the package:
   - start; Zyxdrasil and its SuperCollider engine loaded, and all four of its programs
     that run in the background started (`oscnotify` twice, `oscconnect`, `osccpu`);
   - a file written into Zyxdrasil's pages folder, which `oscnotify` reported;
   - about 2 minutes in all, then a normal stop, after which no process was left;
   - a second start and stop (the logs kept the previous run's as `.1`).

   It was watched with `strace -f -e trace=connect,bind,sendto,sendmsg` on the whole
   process tree, for every network call. `aubiogo` was checked on its own: on a drum loop it
   found the onsets and sent them as OSC.
3. **The results:**
   - **The internet:** nothing. Every connection went to 127.0.0.1, and there was no DNS
     lookup.
   - **The LAN:** the only packets the app sent off this computer were `oscconnect`'s
     multicast (239.255.255.250:9889). avahi, the system's own service, sends the mDNS
     announcement; it isn't part of the app's processes.
   - **Listening (`ss -tulpn`):** exactly the ports in the tables above, with 8888 and 9999
     as `0.0.0.0%lo`.
   - **Files:** nothing was written into the script folder. The home folder got only
     `~/zyxdrasil`; no other folder was made.
4. **The pins.** Each commit in the table was checked against its project's main history,
   with a treeless clone of the official repository. Each sha256 was checked against a
   fresh download. The two Actions were checked against their tags. The Go modules are
   checked against `go.sum` at every build.
5. **The tests.** `linux/tests/run.sh`, which includes the import (`zyxdrasil_ship`) and the
   build of Zyxdrasil's programs (`zyxdrasil_build`).

A packet capture (`tcpdump`, which needs root) wasn't repeated for this version. The
previous one, with maiden, showed internet traffic only for the GitHub clone and update of
Zyxdrasil, which are gone now. To make one: start
`sudo tcpdump -i any -w capture.pcap 'not (net 127.0.0.0/8 or host ::1)'`, start
Zyxdrasil, use it, stop both, and read the capture with `tcpdump -nn -r capture.pcap`. The
capture includes your other programs' traffic too.

## Reporting a problem

Open an issue on this repository's GitHub page. For something that shouldn't be public
yet, ask there for a private way to send it first.
