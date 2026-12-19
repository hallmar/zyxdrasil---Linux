# Zyxdrasil for Linux, rebuilt on upstream norns: the build (waf 2.1, deps/linux/bin/waf).
#
# Run by linux/build.sh, which first makes build/norns-src: a copy of the submodule
# third-party/norns (monome/norns, never changed) with patches/norns applied and the
# stand-ins of src/standins put in. This file builds from that copy:
#   build/waf/norns                    matron + crone + the sidecar, as norns builds them,
#                                      with our window (src/window) in its desktop slots
#                                      and our stand-ins for the Pi's chips
#   build/waf/libzyxdrasil-home-we.so  /home/we for Zyxdrasil (src/home_we)
#   build/waf/plugin_rack              the CLAP plugin host (src/rack), a program of its own
#   build/waf/daw_bridge               the DAW plugin's other end (src/bridge), the same
#
# The DAW plugin itself (src/plugin) is built with DPF's make, by linux/build.sh.
#
# Not built (a norns' own, not used here): the Pi's OLED, gpio and i2c drivers, maiden-repl,
# ws-wrapper, the watcher. The Pi's keys and encoders reader (hardware/input/gpio.cc) is
# plain evdev and is built: norns lists it, and nothing here asks for it.

import os
import subprocess

top = '.'
out = 'build/waf'

NORNS = 'build/norns-src'          # the patched copy (linux/build.sh)
UPSTREAM = 'third-party/norns'     # its third-party code, used as it is


def options(opt):
    opt.load('compiler_c compiler_cxx')
    # linux/build.sh --debug. a release is built without it
    opt.add_option('--debug-devices', action='store_true', default=False,
                   help='a debug build: with the virtual grid and arc (src/window/debug_build.h)')


def norns_commit(conf):
    try:
        return subprocess.check_output(
            ['git', '-C', conf.path.find_dir(UPSTREAM).abspath(), 'rev-parse', '--short', 'HEAD'],
            stderr=subprocess.DEVNULL).decode().strip()
    except (subprocess.CalledProcessError, OSError):
        return ''


def configure(conf):
    conf.load('compiler_c compiler_cxx')

    # norns' own version numbers (it reports 0.0.0 and its commit)
    conf.define('VERSION_MAJOR', 0)
    conf.define('VERSION_MINOR', 0)
    conf.define('VERSION_PATCH', 0)
    conf.define('VERSION_HASH', norns_commit(conf))
    conf.define('_GNU_SOURCE', 1)
    conf.define('NORNS_DESKTOP', True)
    conf.define('HAVE_ABLETON_LINK', True)
    conf.define('HAVE_LUA_CJSON', True)

    conf.env.append_unique('CFLAGS', ['-std=gnu11', '-O2', '-g', '-Wall', '-Wextra'])
    conf.env.append_unique('CXXFLAGS', ['-std=c++14', '-O2', '-g', '-Wall'])
    # keep the build's folder (it has the user name in it) out of the programs
    repo = conf.srcnode.abspath()
    prefix_map = '-ffile-prefix-map=%s=.' % repo
    conf.env.append_unique('CFLAGS', [prefix_map])
    conf.env.append_unique('CXXFLAGS', [prefix_map])

    for pkg in ('alsa', 'libudev', 'libevdev', 'liblo', 'cairo', 'cairo-ft', 'lua53',
                'avahi-compat-libdns_sd', 'sndfile', 'jack', 'sdl2', 'glib-2.0', 'x11', 'samplerate'):
        conf.check_cfg(package=pkg, args=['--cflags', '--libs'])

    # libmonome (linux/setup-deps.sh) installs to /usr/local/lib64 on Ubuntu
    for d in ('/usr/local/lib', '/usr/local/lib64'):
        if os.path.isdir(d):
            conf.env.append_unique('LIBPATH', [d])
            conf.env.append_unique('RPATH', [d])
    conf.env.append_unique('INCLUDES', ['/usr/local/include'])
    conf.check_cc(msg='Checking for libmonome', lib='monome', header_name='monome.h',
                  uselib_store='LIBMONOME')
    conf.check_cc(msg='Checking for nng', lib='nng', header_name='nng/nng.h', uselib_store='NNG')
    conf.check_cc(msg='Checking for atomic', lib='atomic', uselib_store='ATOMIC')
    conf.check_cc(msg='Checking for dl', lib='dl', uselib_store='DL')


def build(bld):
    # the copy of norns, made by linux/build.sh
    if bld.path.find_dir(NORNS + '/matron') is None:
        bld.fatal('no build/norns-src: run linux/build.sh')

    # third-party code of norns, as norns' third-party/wscript builds it
    bld.stlib(features='cxx cxxstlib',
        source=[UPSTREAM + '/third-party/link/extensions/abl_link/src/abl_link.cpp'],
        target='link-c',
        includes=[UPSTREAM + '/third-party/link/extensions/abl_link/include',
                  UPSTREAM + '/third-party/link/include',
                  UPSTREAM + '/third-party/link/modules/asio-standalone/asio/include'],
        cxxflags=['-Wno-multichar', '-Wno-psabi'],
        defines=['LINK_PLATFORM_LINUX'],
        name='LIBLINK_C')
    bld.stlib(features='c cstlib',
        source=[UPSTREAM + '/third-party/lua-cjson/' + f
                for f in ('lua_cjson.c', 'strbuf.c', 'fpconv.c')],
        target='lua-cjson',
        includes=[UPSTREAM + '/third-party/lua-cjson'],
        cflags=['-Wimplicit-fallthrough=0', '-Wno-sign-compare', '-Wno-unused-parameter'],
        defines=['NDEBUG'],
        use=['LUA53'],
        name='LUA_CJSON')

    matron = [NORNS + '/matron/src/' + f for f in (
        'config.cc',
        'device/device.cc',
        'device/device_hid.cc',
        'device/device_list.cc',
        'device/device_midi.cc',
        'device/device_monitor.cc',
        'device/device_monome.cc',
        'device/device_crow.cc',
        'device/device_serial.cc',
        'osc.cc',
        'hardware/battery.cc',
        'hardware/input.cc',
        'hardware/io.cc',
        'hardware/platform.cc',
        'hardware/screen.cc',
        'hardware/stat.cc',
        'hardware/input/gpio.cc',
        'args.cc',
        'events.cc',
        'hello.cc',
        'input.cc',
        'jack_client.cpp',
        'lua_eval.cc',
        'lua_shell.cc',
        'main.cc',
        'metro.cc',
        'oracle.cc',
        'weaver.cc',
        'screen_events.cc',
        'screen_results.cc',
        'snd_file.cc',
        'system_cmd.cc',
        'clock.cc',
        'clocks/clock_internal.cc',
        'clocks/clock_midi.cc',
        'clocks/clock_crow.cc',
        'clocks/clock_scheduler.cc',
        'clocks/clock_link.cc',
        'time_since.cc',
    )]
    crone = [NORNS + '/crone/' + f for f in (
        'src/crone_param_dispatch.cpp',
        'src/crone.cpp',
        'src/main.cpp',
        'src/BufDiskWorker.cpp',
        'src/Commands.cpp',
        'src/MixerClient.cpp',
        'src/OscInterface.cpp',
        'src/SoftcutClient.cpp',
        'src/Taper.cpp',
        'src/Window.cpp',
        'softcut/softcut-lib/src/FadeCurves.cpp',
        'softcut/softcut-lib/src/ReadWriteHead.cpp',
        'softcut/softcut-lib/src/SubHead.cpp',
        'softcut/softcut-lib/src/Svf.cpp',
        'softcut/softcut-lib/src/Voice.cpp',
    )]
    sidecar = [NORNS + '/norns/' + f for f in (
        'main.cpp', 'sidecar.cpp', 'sidecar_lines.cpp', 'sidecar_msg.cpp', 'sidecar_shell.cpp')]
    ours = [
        'src/standins/ssd1322.cc',      # the Pi's OLED chip: nothing (the window shows the screen)
        'src/standins/i2c.cc',          # the Pi's headphone amplifier: nothing
        'src/window/window.c',
        'src/window/keymap.c',
        'src/window/layout.c',
        'src/window/look.c',
        'src/window/paint.c',
        'src/window/norns_slots.cc',    # screen:sdl and input:sdl, and Lua's functions
        'src/norns/call.cc',            # calls into Lua from other threads
        'src/audio/route.c',            # the INPUT switch: which ports, for each mode
        'src/audio/input_router.c',     # and its JACK client, which plugs them into crone
        'src/audio/audio_lua.cc',
        'src/audio/meter.c',            # the window's audio meter (DSP, DROP): what it shows
        'src/rack/rack_link.cc',        # the plugin host's link
    ]
    # a debug build (--debug-devices): the virtual grid and arc. without it none of their
    # code is in norns
    debug = bool(bld.options.debug_devices)
    if debug:
        ours += [
            'src/window/pane.c',        # a window of their own, each
            'src/window/grid_view.c',   # the virtual grid's window: its keys, drawn
            'src/window/grid_window.c', # and opened, played and plugged into norns
            'src/window/arc_view.c',    # the virtual arc's: its rings and knobs
            'src/window/arc_window.c',  # and opened, turned and plugged into norns
            'src/grid/mext.c',          # the virtual devices' side of monome's protocol
            'src/grid/vdevice.c',       # over a pseudo terminal, for libmonome to open
            'src/grid/serial_hook.c',   # which libmonome takes for a monome
        ]

    bld.program(features='c cxx cxxprogram',
        target='norns',
        source=sidecar + matron + crone + ours,
        includes=[NORNS + '/norns',
                  NORNS + '/matron/src',
                  NORNS + '/matron/src/device',
                  NORNS + '/matron/src/hardware',
                  NORNS + '/crone',
                  NORNS + '/crone/src',
                  NORNS + '/crone/softcut/softcut-lib/include',
                  UPSTREAM + '/third-party/concurrentqueue',
                  UPSTREAM + '/third-party/readerwriterqueue',
                  UPSTREAM + '/third-party/link/extensions/abl_link/include',
                  'src/window', 'src/norns', 'src/audio', 'src/rack', 'src/grid'],
        use=['ALSA', 'LIBUDEV', 'LIBEVDEV', 'CAIRO', 'CAIRO-FT', 'LUA53', 'LIBLO', 'LIBMONOME',
             'NNG', 'ATOMIC', 'SNDFILE', 'AVAHI-COMPAT-LIBDNS_SD', 'JACK', 'SDL2', 'GLIB-2.0',
             'LIBLINK_C', 'LUA_CJSON'],
        lib=['pthread', 'm', 'stdc++', 'dl'],
        defines=['ZYXDRASIL_DEBUG=%d' % debug],
        ldflags=['-Wl,-export-dynamic'])

    # /home/we for Zyxdrasil. -U_FORTIFY_SOURCE: it defines open, realpath ... itself, which
    # the C library's fortified headers would turn into inline functions of their own
    bld.shlib(features='c cshlib',
        source=['src/home_we/home_we.c'],
        target='zyxdrasil-home-we',
        cflags=['-U_FORTIFY_SOURCE', '-fvisibility=default'],
        use=['DL'])

    # the CLAP plugin host: one plugin, its sound into crone's input (the PLUG input), its
    # own window. a program of its own, so a plugin that crashes takes only it down. the
    # SDK is third-party/clap (MIT, headers only)
    bld.program(features='c cprogram',
        source=['src/rack/plugin_rack.c', 'src/rack/rack_crash.c', 'src/rack/rack_host.c', 'src/shared/norns_midi.c'],
        target='plugin_rack',
        includes=['src/rack', 'src/shared', 'third-party/clap/include'],
        use=['JACK', 'ALSA', 'X11'],
        lib=['dl', 'm', 'pthread'])

    # the DAW plugin's other end: the track's sound and MIDI into norns, norns' sound back
    # (src/bridge/daw_bridge.c). a program of its own, idle until a DAW plays the plugin
    bld.program(features='c cprogram',
        source=['src/bridge/daw_bridge.c', 'src/bridge/clock_match.c', 'src/shared/norns_midi.c'],
        target='daw_bridge',
        includes=['src/bridge', 'src/shared'],
        use=['JACK', 'ALSA', 'SAMPLERATE'],
        lib=['m', 'pthread'])
