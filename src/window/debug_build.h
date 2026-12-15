// A debug build (linux/build.sh --debug): with the virtual grid and arc, for working on
// Zyxdrasil without the hardware. A release, and any build without --debug, has neither:
// their code isn't built in, and the window shows no GRID or ARC.

#pragma once

#ifndef ZYXDRASIL_DEBUG
#define ZYXDRASIL_DEBUG 0
#endif
