import os
import sys

from waflib.Build import BuildContext
from waflib.Tools import waf_unit_test

top = '.'
out = 'build'


class TestContext(BuildContext):
    cmd = 'test'
    fun = 'test'

def get_version_hash():
    import subprocess
    try:
        return subprocess.check_output([
            'git', 'rev-parse', '--verify', '--short', 'HEAD'
        ]).decode().strip()
    except subprocess.CalledProcessError:
        return ''

def options(opt):
    opt.load('compiler_c compiler_cxx waf_unit_test')
    opt.add_option('--desktop', action='store_true', default=False)
    opt.add_option('--linux-pc', action='store_true', default=False,
        help='linux computer without norns hardware (no oled, gpio, battery, i2c); '
             'implied by --desktop on x86 (see BUILDING.md)')
    opt.add_option('--release', action='store_true', default=False,
        help='enable specific arm target architecture optimizations')
    opt.add_option('--enable-debug', action='store_true', default=False,
        help='enable debug code and emit symbols')
    opt.add_option('--enable-profile', action='store_true', default=False,
        help='emit gprof profiling data')
    opt.add_option('--enable-ableton-link', action='store_true', default=True)
    opt.add_option('--enable-lua-cjson', action='store_true', default=True)
    opt.add_option('--profile-matron', action='store_true', default=False)
    # ensure doctest prints success lines by default
    opt.parser.set_defaults(testcmd='%s --success')
    opt.add_option(
        '--test-dry-run',
        action='store_true',
        default=False,
        help='preview discovered tests without building',
    )
    opt.add_option(
        '--skip-self-test',
        action='store_true',
        default=False,
        help='skip test runner self-test validation',
    )


def configure(conf):
    conf.load('compiler_c compiler_cxx waf_unit_test')

    conf.define('VERSION_MAJOR', 0)
    conf.define('VERSION_MINOR', 0)
    conf.define('VERSION_PATCH', 0)
    conf.define('VERSION_HASH', get_version_hash())

    conf.env.append_unique('CFLAGS', ['-std=gnu11', '-Wall', '-Wextra', '-Werror'])
    conf.env.append_unique('CFLAGS', ['-g'])
    conf.env.append_unique('CXXFLAGS', ['-std=c++14', '-faligned-new'])
    conf.define('_GNU_SOURCE', 1)

    # a linux computer (not the pi): the device window, no norns hardware
    conf.env.NORNS_LINUX_PC = bool(
        conf.options.linux_pc or (conf.options.desktop and conf.env.DEST_CPU in ('x86', 'x86_64')))
    conf.check_cfg(package='alsa', args=['--cflags', '--libs'])
    conf.check_cfg(package='libudev', args=['--cflags', '--libs'])
    conf.check_cfg(package='libevdev', args=['--cflags', '--libs'])
    if conf.env.NORNS_LINUX_PC:
        configure_linux_pc(conf)
    else:
        conf.check_cfg(package='libgpiod', args=['--cflags', '--libs'])
    conf.check_cfg(package='liblo', args=['--cflags', '--libs'])
    conf.check_cfg(package='cairo', args=['--cflags', '--libs'])
    conf.check_cfg(package='cairo-ft', args=['--cflags', '--libs'])
    conf.check_cfg(package='lua53', args=['--cflags', '--libs'])

    conf.check_cfg(package='avahi-compat-libdns_sd', args=['--cflags', '--libs'])
    conf.check_cfg(package='sndfile', args=['--cflags', '--libs'])
    conf.check_cfg(package='jack', args=['--cflags', '--libs'])

    conf.check_cc(msg='Checking for libmonome',
        define_name='HAVE_LIBMONOME',
        mandatory=True,
        lib='monome',
        header_name='monome.h',
        uselib_store='LIBMONOME')

    conf.check_cc(msg='Checking for nng',
        define_name='HAVE_NNG',
        mandatory=True,
        lib='nng',
        header_name='nng/nng.h',
        uselib_store='NNG')

    conf.check_cc(msg='Checking for atomic',
        define_name='HAVE_ATOMIC',
        mandatory=True,
        lib='atomic',
        uselib_store='ATOMIC')

    if conf.options.desktop:
        conf.check_cfg(package='sdl2', args=['--cflags', '--libs'])
        conf.define('NORNS_DESKTOP', True)

    conf.env.NORNS_DESKTOP = conf.options.desktop

    if conf.options.release:
        conf.define('NORNS_RELEASE', True)
    conf.env.NORNS_RELEASE = conf.options.release

    if conf.options.enable_debug:
        conf.define('NORNS_DEBUG', True)
    conf.env.NORNS_DEBUG = conf.options.enable_debug

    conf.env.NORNS_PROFILE = conf.options.enable_profile

    conf.env.ENABLE_ABLETON_LINK = conf.options.enable_ableton_link
    conf.define('HAVE_ABLETON_LINK', conf.options.enable_ableton_link)

    conf.env.ENABLE_LUA_CJSON = conf.options.enable_lua_cjson
    conf.define('HAVE_LUA_CJSON', conf.options.enable_lua_cjson)

def configure_linux_pc(conf):
    # the window is always there (screen:sdl), see BUILDING.md
    conf.options.desktop = True
    conf.define('NORNS_LINUX_PC', True)
    # libmonome's default install goes to /usr/local/lib64 on some distributions
    for d in ('/usr/local/lib', '/usr/local/lib64'):
        if os.path.isdir(d):
            conf.env.append_unique('LIBPATH', [d])
            conf.env.append_unique('RPATH', [d])
    conf.env.append_unique('INCLUDES', ['/usr/local/include'])
    # the plugin bridge (linux/wscript) resamples between the DAW's clock and jack's
    conf.check_cfg(package='samplerate', args=['--cflags', '--libs'], mandatory=False)
    # the plugin host (linux/rack) shows a CLAP plugin's own window, which needs X11
    # (XWayland on a Wayland desktop)
    conf.check_cfg(package='x11', args=['--cflags', '--libs'], mandatory=False)
    # keep build paths (they contain the user name) out of the binaries
    for flags in ('CFLAGS', 'CXXFLAGS'):
        conf.env.append_value(flags, ['-ffile-prefix-map=%s=/build/norns' % conf.path.abspath()])
    conf.msg('linux pc (no norns hardware)', 'yes')

def build(bld):
    #bld.recurse('matron')
    #bld.recurse('crone')
    bld.recurse('third-party')
    if bld.env.NORNS_LINUX_PC:
        bld.recurse('linux')
    else:
        # pi-only: watches the hardware power/keys
        bld.recurse('watcher')
    bld.recurse('norns')

def test(bld):
    bld.recurse('tests')
    bld.add_post_fun(waf_unit_test.summary)
    bld.add_post_fun(waf_unit_test.set_exit_code)
