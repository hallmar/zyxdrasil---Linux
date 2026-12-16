/*
 * rack_crash_test.c: what the plugin host does at its start after a plugin took it down
 * (src/rack/rack_crash.c): which plugin it loads, and what it says.
 *
 *   cc -I src/rack linux/tests/rack_crash_test.c src/rack/rack_crash.c -o rack_crash_test
 */

#include <stdio.h>
#include <string.h>

#include "rack_crash.h"

static int wrong = 0;

static void check(int ok, const char *what) {
    if (!ok) {
        printf("FAIL %s\n", what);
        wrong++;
    }
}

#define OSIRUS "/home/me/.clap/Osirus.clap"
#define TRIPLEX "/home/me/.clap/Triplex-D-330.clap"

int main(void) {
    rack_restore_t r;

    // no crash: the plugin of last time, nothing said
    rack_restore(NULL, OSIRUS "\tcom.tus.TusV\n", &r);
    check(r.load && strcmp(r.current_path, OSIRUS) == 0 && strcmp(r.current_id, "com.tus.TusV") == 0,
          "no crash: the plugin of last time is loaded");
    check(r.error[0] == '\0' && r.log[0] == '\0', "no crash: nothing said");
    rack_restore("", OSIRUS "\tcom.tus.TusV\n", &r);
    check(r.load && r.error[0] == '\0', "an empty running file is no crash");
    check(!r.forget, "no crash: nothing forgotten");

    // nothing at all
    rack_restore(NULL, NULL, &r);
    check(!r.load && r.error[0] == '\0', "no plugin of last time: none loaded");
    rack_restore(NULL, "nonsense\n", &r);
    check(!r.load, "a current file without an id: none loaded");

    // today's case: Triplex played, Osirus was picked and crashed while it loaded
    rack_restore("loading\t" OSIRUS "\tcom.tus.TusV\n", TRIPLEX "\tcom.tus.Tsde\n", &r);
    check(r.load && strcmp(r.current_path, TRIPLEX) == 0, "crash while loading: the one before plays again");
    check(!r.forget, "crash while loading: the one before is kept");
    check(strcmp(r.error, "Osirus crashed while loading") == 0, "crash while loading: said, by name");
    check(strstr(r.log, OSIRUS) && strstr(r.log, "while loading") && strstr(r.log, "Triplex-D-330, the one before"),
          "crash while loading: the log names both");

    // the first plugin ever, crashed while loading: none
    rack_restore("loading\t" OSIRUS "\tcom.tus.TusV\n", NULL, &r);
    check(!r.load && strcmp(r.error, "Osirus crashed while loading") == 0, "crash on the first load: none loaded");

    // crashed while it played (it is the current one): not loaded again
    rack_restore("playing\t" OSIRUS "\tcom.tus.TusV\n", OSIRUS "\tcom.tus.TusV\n", &r);
    check(!r.load, "crash while playing: not loaded again");
    check(strcmp(r.error, "Osirus crashed: pick again") == 0, "crash while playing: said");
    check(r.forget, "crash while playing: forgotten, so a later start doesn't load it");

    // crashed while it was closed (switching to another): not loaded again
    rack_restore("closing\t" TRIPLEX "\tcom.tus.Tsde\n", TRIPLEX "\tcom.tus.Tsde\n", &r);
    check(!r.load && strcmp(r.error, "Triplex-D-330 crashed while closing") == 0, "crash while closing");
    check(r.forget, "crash while closing: forgotten");

    // a load without an id (load <path>): the path decides
    rack_restore("loading\t" OSIRUS "\t\n", OSIRUS "\tcom.tus.TusV\n", &r);
    check(!r.load, "crash while loading the current one (no id given): not loaded again");

    // the running file of an older host: only the id, of the current plugin
    rack_restore("com.tus.TusV", OSIRUS "\tcom.tus.TusV\n", &r);
    check(!r.load && strcmp(r.error, "Osirus crashed: pick again") == 0, "an older running file");

    // names: no .clap, no path
    rack_restore("playing\t\tcom.tus.TusV\n", NULL, &r);
    check(strcmp(r.error, "com.tus.TusV crashed: pick again") == 0, "no path: the id names it");
    rack_restore("playing\t/x/My.Synth.so\tid\n", NULL, &r);
    check(strcmp(r.error, "My.Synth.so crashed: pick again") == 0, "a name without .clap stays whole");

    if (wrong == 0) {
        printf("ok\n");
    }
    return wrong != 0;
}
