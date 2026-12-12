#include <exception>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#include "crone_main.h"
#include "matron_main.h"

#include "sidecar.h"

#ifdef NORNS_LINUX_PC
// the device window (screen, grid, arc, keys, crow): the main thread runs it, norns runs beside it
#define NORNS_BRIDGE 1
#include "platform/linux/sdl_bridge.h"

static int norns_argc;
static char **norns_argv;
#endif

#ifdef NORNS_BRIDGE
// matron and crone run off the main thread; the main thread belongs to the window
static void crone_at_exit(void) {
    crone_stop();
    // and end here, before exit() runs the static destructors: crone's disk worker thread
    // (BufDiskWorker) is detached and still waits on its static condition variable, and
    // glibc's pthread_cond_destroy waits for that waiter forever, so norns would never exit
    fflush(NULL);
    _exit(0);
}

static void *norns_thread(void *p) {
    (void)p;
    try {
        crone_main();
    } catch (const std::exception &e) {
        // no jack server (norns started on its own, jackd gone): a message, not a crash report
        fprintf(stderr, "norns: cannot start audio: %s\n", e.what());
        _exit(1);
    }
    // matron_cleanup() ends with exit(): stop crone's jack clients before exit tears down the
    // objects their process callbacks use
    atexit(crone_at_exit);
    matron_main(norns_argc, norns_argv);
    matron_cleanup();
    crone_cleanup();
    sidecar_client_cleanup();
    exit(0);
    return NULL;
}
#endif

int main(int argc, char **argv) {
    // update.sh gates the final reboot on this. exiting 0 before any
    // fork/jack/hardware init proves the new binary links
    if (argc > 1 && strcmp(argv[1], "--check") == 0) {
        printf("norns: --check ok\n");
        return 0;
    }

    int exec_name_size = strlen(argv[0]);

    int sync_pipe[2];
    if (pipe(sync_pipe) == -1) {
        perror("pipe");
        return 1;
    }

    if (fork() == 0) {
        close(sync_pipe[0]);

        strncpy(argv[0], "sidecar [norns]", exec_name_size);

        // child, set the thread name to sidecar for added clarity in gdb
        if (prctl(PR_SET_NAME, (unsigned long)"sidecar") < 0) {
            perror("prctl(PR_SET_NAME)");
        }

        // arrange to receive SIGHUP when the thread which forked the child exits
        if (prctl(PR_SET_PDEATHSIG, SIGHUP) < 0) {
            perror("prctl(PR_SET_PDEATHSIG)");
        }

        // detach this processes stdin from parent
        int fd = open("/dev/null", O_RDONLY);
        dup2(fd, 0);

        sidecar_server_main(sync_pipe[1]);
    } else {
        close(sync_pipe[1]); // Parent closes write end

        // block here until the child writes a byte (meaning NNG listener is up)
        char b;
        read(sync_pipe[0], &b, 1);
        close(sync_pipe[0]);

        // parent
        sidecar_client_init();

#ifdef NORNS_BRIDGE
        norns_argc = argc;
        norns_argv = argv;
        sdl_bridge_init();
        pthread_t tid;
        pthread_create(&tid, NULL, norns_thread, NULL);
        sdl_bridge_run();
#endif
        crone_main();
        matron_main(argc, argv);

        matron_cleanup();
        crone_cleanup();
        sidecar_client_cleanup();
    }
    return 0;
}