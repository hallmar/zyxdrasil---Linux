/*
 * plugin_rack_ctl.h: matron's side of the plugin host (plugin_rack_ctl.cc)
 */

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// the thread that talks to the host; once, at start
void plugin_rack_ctl_start(void);
// one message (linux/rack/rack_proto.h); false while the host is not there
bool plugin_rack_send(const char *msg);

#ifdef __cplusplus
}
#endif
