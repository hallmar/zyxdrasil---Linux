/*
 * rack_proto.h: what plugin_rack (linux/rack/plugin_rack.c) and matron
 * (matron/src/platform/linux/plugin_rack_ctl.cc) say to each other: one line of text per
 * message, fields split by tabs, over a UNIX seqpacket socket in the Zyxdrasil home (only
 * this user can open it; nothing on the network).
 *
 * matron -> plugin_rack
 *   status                    the status, again
 *   scan                      look for plugins again (then "list")
 *   load <path> <id>          the plugin to use, with the state it had last time here
 *   unload                    none
 *   gui [1|0]                 its window open / closed (without 1 or 0: the other way)
 *
 * plugin_rack -> matron
 *   status <loaded 0|1> <name> <gui open 0|1> <has a window 0|1> <error, or empty>
 *   list                      <home>/rack/plugins.tsv is new: name, vendor, path, id
 */

#pragma once

#define RACK_SOCKET ".plugin-rack.sock" // in the Zyxdrasil home
#define RACK_DIR "rack"                 // in the Zyxdrasil home: current, plugins.tsv, state/
#define RACK_LIST "plugins.tsv"
#define RACK_MSG_MAX 8192
