# Security and privacy

What Zyxdrasil for Linux does on your network, what it protects, and where every piece of
its code comes from. Checked on 2026-12-12; the method is at the end, so you can repeat it.

## In short

- **The internet:** only GitHub, and only for Zyxdrasil itself. The first start clones
  Zyxdrasil from `github.com/hallmar/zyxdrasil`, and maiden updates it from there when you
  ask. Nothing else goes to the internet: no tracking, no analytics, no update checks, no
  crash reports.
- **Your local network (LAN):** the app announces itself and listens for OSC, as a norns
  does, and Zyxdrasil looks for other norns. Details below.
- **Only this computer:** maiden (the web editor), its two code REPLs, the plugin bridge and
  the app's internal OSC ports. Web pages in your browser can't use them (see
  [Protections](#protections)).

## The internet

| What | When | Where |
|---|---|---|
| Clone Zyxdrasil | first start, once | `github.com/hallmar/zyxdrasil` (git over HTTPS) |
| Update Zyxdrasil | only when you update it in maiden | the same repository |

That's all. The norns update checker (`lua/core/menu/update.lua`, which asks GitHub for
norns releases) is hidden: its menu isn't reachable here, and nothing calls it. maiden's
script catalog, which downloads lists of other scripts, is turned off
(`linux/patches/maiden-lock.patch`), and maiden installs nothing but Zyxdrasil.

## Your local network

| What | Port | Notes |
|---|---|---|
| mDNS announcement | 5353/udp (avahi) | at every start, announces a service called "norns" (`_osc._udp`) so OSC apps on the LAN can find it (`matron/src/osc.cc`). Never leaves the LAN. |
| OSC in, from the LAN | 10111/udp, all interfaces | how a norns takes OSC from other devices (TouchOSC, other norns, Zyxdrasil's peer link). Anyone on your network can send it OSC messages. |
| SuperCollider's language | 57120/udp, all interfaces | sclang has no setting to listen on one address. The app's own processes use it. |
| Ableton Link | 20808/udp, multicast (224.76.78.75) | **off unless you choose "link" as the clock source** in PARAMS > CLOCK (`matron/src/clocks/clock_link.cc`). Then it finds Link apps on the LAN. |
| Zyxdrasil's peer link (`oscconnect`) | 9889/udp multicast, 8765/udp in | Zyxdrasil's own helper, see [For Zyxdrasil](#for-zyxdrasil). |

## Only this computer

| What | Port | Notes |
|---|---|---|
| maiden | 127.0.0.1:5000/tcp | the web editor. Answers only to its own page (protection B). |
| matron REPL | 127.0.0.1:5555/tcp | websocket; runs Lua. Only maiden's page and programs on this computer may connect (protection A). |
| sclang REPL | 127.0.0.1:5556/tcp | websocket; runs SuperCollider code. The same as matron's. |
| matron's internal OSC | 8888/udp, loopback only | for crone and sclang (protection C). |
| crone's internal OSC | 9999/udp, loopback only | for matron and sclang (protection C). |
| plugin bridge | 127.0.0.1:10200/udp | between the DAW plugin and the app. |
| scsynth | 127.0.0.1:57110/udp | SuperCollider's sound server (its default address). |

## Protections

Programs that run as you can already do anything you can, so these protections are about
other sources: **web pages in your browser**, and **other devices on your network**.

**A. The REPLs refuse web pages** (`ws-wrapper/src/main.c`). The REPLs run any code they
are sent, as you. A browser can open a websocket to 127.0.0.1, so before this, any web page
open while Zyxdrasil ran could run commands on your computer. Now a connection that a
browser makes (it carries an `Origin` header) is refused unless it comes from maiden's own
page (`http://127.0.0.1:5000` or `http://localhost:5000`, set in `linux/zyxdrasil.sh` as
`WS_ALLOWED_ORIGINS`). Programs on this computer send no `Origin` and still connect. Tested
by `linux/tests/ws_origin_test.py`.

**B. maiden answers only to its own page** (`linux/patches/maiden-page-only.patch`).
maiden's API writes, renames and deletes files in `dust/`, installs and updates Zyxdrasil,
and starts and stops system services. It now refuses:
- a request whose `Host` isn't one of maiden's own addresses (a web page using DNS
  rebinding, i.e. its own name pointed at 127.0.0.1);
- a request whose `Origin` is another page (a form or a fetch from another site);
- a request the browser marks as coming from another site (`Sec-Fetch-Site`), such as an
  image tag pointing at the API. Following a link to maiden's page itself still opens it.

Tested by the patch's Go test (`cmd/pageonly_test.go`, 15 cases).

**C. The internal OSC ports take nothing from the LAN** (`matron/src/oracle.cc`,
`crone/src/OscInterface.cpp`). Ports 8888 and 9999 carry commands between the app's own
processes (audio levels, softcut, events into Lua). They listened on every interface, so
any device on your network could send them commands. liblo can't bind one address, so each
socket is tied to the loopback interface (`SO_BINDTODEVICE "lo"`); `ss -ulpn` shows them as
`0.0.0.0%lo:8888` and `0.0.0.0%lo:9999`.

> **Opening them again:** if a feature ever needs OSC from the LAN on 8888 or 9999, remove
> the `SO_BINDTODEVICE` lines in those two files (each has a comment that points here).
> OSC from the LAN is meant for port 10111, which stays open.

## Where the code comes from

### Pinned sources

Everything that isn't from your distribution's archive is pinned by git commit or by
sha256, so a changed download stops the build. Each commit below is in the main history of
its project's official repository (checked 2026-12-12).

| What | Pinned at | From |
|---|---|---|
| softcut (crone) | `ce870c55fae1b58fd357ca639bbfe0754c0760e4` | github.com/monome/softcut-lib |
| DPF (the plugin) | `4238e1c7f0351bbe488d79f0899c540543ac7583` | github.com/DISTRHO/DPF |
| Ableton Link | `adbbb529831c22edecba20e983343b3b23a73f60` | github.com/Ableton/link |
| lua-cjson | `e8972ac754788d3ef10a57a36016d6c3e85ba20d` | github.com/mpx/lua-cjson |
| concurrentqueue | `593df78ec309be7a7b456b3334025ccade1d2d66` | github.com/cameron314/concurrentqueue |
| readerwriterqueue | `211616e0554f93152ab3108b8d93fbc23174a9d9` | github.com/cameron314/readerwriterqueue |
| doctest (tests only) | `1da23a3e8119ec5cce4f9388e91b065e20bf06f5` | github.com/doctest/doctest |
| trompeloeil (tests only) | `2a633b923f32cebc336dc8a6a77e4c04f2238106` | github.com/rollbear/trompeloeil |
| libmonome | `9055ea22fd824839be821c10f6e9b13e9d2aa3cd` (v1.4.11) | github.com/monome/libmonome |
| maiden | `2e64f7d59284962ac68055dd556e3fd8515462f8`, plus the three patches in `linux/patches/` | github.com/monome/maiden |
| waf 2.1.9 (build tool) | sha256 `e235eeac6d34f039834e355a738298416a92a17defd1b6e1eae48488ba4a6864` | waf.io |
| audiowaveform 1.10.2 (amd64) | sha256 `4208706c6ae5ffb5761dddf8294eaf648c7ba9fb4d6fc6ec9f021d1bb109ea6e` | github.com/bbc/audiowaveform releases |
| audiowaveform 1.10.2 (arm64) | sha256 `9c7ef10c97ef86422192583ac108d66d1a7ee6f29f049b28a3bb7f88b67ec0d1` | the same |
| node 16.20.2 (builds maiden's web page; not shipped) | sha256 `874463523f26ed528634580247f403d200ba17a31adf2de98a7b124c6eb33d87` (x64), `e88d86154d1ce53dc52fd74d79d4bfdf0b05f58c0bb2639adfa36e9378b770c4` (arm64) | nodejs.org; the checksum list's signature checks against node's release keys (key `890C08DB8579162FEE0DF9DB8BEAB4DFCF555EF4`) |

Not audited: maiden's web page is built from its own `yarn.lock` (node packages, at build
time only), as in Skuld. Node 16 is past its end of life, but it only runs during the
build, never in the app.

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
| libnng1 | the REPL websockets (`ws-wrapper`) and matron |
| libjack-jackd2-0 \| libjack0, jackd2, pipewire-jack | audio (JACK, through PipeWire or jackd) |
| libasound2t64 | MIDI |
| libudev1, libevdev2 | finding grids, MIDI devices and keyboards |
| libsndfile1 | reading and writing audio files |
| libsamplerate0 | the plugin bridge (sample rate conversion) |
| libavahi-compat-libdnssd1 | the mDNS announcement |
| supercollider-language, supercollider-server, sc3-plugins-language, sc3-plugins-server | the sound engine |
| libgd3, libmad0, libid3tag0, libboost-program-options1.83.0, libboost-filesystem1.83.0 | audiowaveform (waveform pictures) |
| aubio-tools | auto slices (onset detection) |
| sox | sample conversion in Zyxdrasil |
| procps | `pgrep`/`pkill` in the launcher (stopping helpers) |
| xdg-utils (recommended) | opening maiden in your browser |

None is needed only for building. The package also ships libmonome (built from the pinned
commit above) and audiowaveform (BBC's build, pinned above) in `/opt/zyxdrasil`.

## Kept as they are

- **The hidden norns menus.** The WIFI and UPDATE pages and their code are still in
  `lua/core` but aren't in the menu on Linux (`lua/core/menu/system.lua`).
- **The wifi code doesn't run.** On a norns, every start lists the saved network
  connections (`nmcli`) and prints them into the log. Here that's skipped
  (`lua/core/startup.lua`), so your connections and IP don't end up in `norns.log`.
- **sclang on all interfaces** (57120): SuperCollider has no setting for it.

## For Zyxdrasil

Notes on the Zyxdrasil script (`github.com/hallmar/zyxdrasil`), which this framework runs
unchanged. They are for its author; nothing here changes it.

1. **Peer discovery (`lib/oscconnect`).** At start it looks for other norns on the LAN for
   30 minutes: every 2 seconds it sends a 5-byte "norns" packet to the multicast group
   239.255.255.250, port 9889 (the `peerdiscovery` library). It listens on port 9889 and, for
   OSC, on port 8765, both on every interface (IPv4 and IPv6), and sends its own LAN address to
   each norns it finds. Runs on a PC too (the `.x86_64` build). Checked by running it under
   `strace` and `ss`.
2. **`lib/install.sh`** runs `sudo apt` and downloads unverified tarballs from
   `schollz/zyxdrasil` releases into `/usr/local/lib`. Since Zyxdrasil commit `c3fa0bf` it
   runs only on a real norns (`Installer.on_norns()` is false when `NORNS_PLATFORM` is set,
   which this framework does), so never here. On a norns, pinning those downloads by sha256
   would be safer.
3. **The helpers aren't executable since commit `c3fa0bf`.** It turned the executable bit
   that `6ddd0e0` added back off (`lib/*/*.x86_64`, `lib/build-pc.sh`), so on a fresh install
   no helper starts: auto slices, the CPU meter, live reload and the peer link are off.
   `git update-index --chmod=+x` on those files, and a commit, brings them back. The
   framework can't do it for you: changing a file's mode in the clone makes maiden's next
   update (go-git) move to the new commit but leave the old files in place, silently. Tested,
   with and without `core.fileMode false`.
4. **Prebuilt helpers in git.** `lib/*/` holds compiled programs (ARM and x86_64) that
   can't be checked against their Go source. Building them from source in Zyxdrasil's CI
   would make them checkable.

## How this was checked

Run on Ubuntu 24.04 (amd64), 2026-12-12, with a fresh home, so the first start cloned
Zyxdrasil.

1. **The code.** Searched the C/C++, Lua, shell and Go for sockets, `curl`, `wget`, URLs,
   `exec` and `os.execute`. Found what the tables above list, and nothing else.
2. **The running app.** It ran for 4 minutes:
   - start;
   - the first-start clone;
   - the checks below;
   - an update of Zyxdrasil through maiden;
   - 3 idle minutes;
   - a normal stop, after which no process was left.

   It was watched two ways:
   - `strace -f -e trace=connect,bind,listen,sendto,sendmsg` on the whole process tree, for
     every network call;
   - `sudo tcpdump -i any 'not (net 127.0.0.0/8 or host ::1)'`, for every packet leaving or
     reaching the computer.
3. **The results:**
   - **The internet:** two HTTPS connections, both to GitHub (140.82.121.3 and
     140.82.121.4, port 443): the clone at start and the update. Before each, a DNS lookup
     of `github.com` through the system's resolver. Nothing else.
   - **The LAN:** the mDNS announcement of `norns._osc._udp` at start, from avahi.
     Nothing else was sent; nothing from outside reached the app's ports.
   - **Listening (`ss -tulpn`):** exactly the ports in the tables above, with 8888 and 9999
     as `0.0.0.0%lo`.
   - Zyxdrasil's helpers didn't run in this test (item 3 of [For Zyxdrasil](#for-zyxdrasil)).
     `oscconnect` was checked on its own instead, as described there.
4. **The protections, on the running app:** 15 checks, all as expected.
   - maiden answered a program (200) and its own page (200).
   - maiden refused (403) a DNS-rebinding Host, a form from another site, and an image tag
     from another site pointing at `/api/v1/unit`.
   - Each REPL (matron, sclang) ran code from a program and from maiden's page, at either
     address. It refused a page at `https://evil.example` and one with `Origin: null`.
5. **The pins.** Each commit in the table was checked against its project's main history,
   with a treeless clone of the official repository. Each sha256 was checked against a
   fresh download. The two Actions were checked against their tags.
6. **The tests.** `linux/tests/run.sh` (which includes `ws_origin`), and maiden's tests with
   the patches applied. Seven of maiden's own tests fail, with or without
   `maiden-page-only.patch`: they test the script catalog and installing other scripts,
   which `maiden-lock.patch` turns off on purpose.

To repeat the network check: start `tcpdump` as above, start Zyxdrasil, use it, stop both,
and read the capture with `tcpdump -nn -r <file>`. The capture includes your other
programs' traffic too.

## Reporting a problem

Open an issue on this repository's GitHub page. For something that shouldn't be public
yet, ask there for a private way to send it first.
