/*
 * open_url.c: see open_url.h
 */

#include <pthread.h>
#include <pwd.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#include "open_url.h"

extern char **environ;

static int allowed(const char *url) {
    if (strncmp(url, "https://", 8) != 0 && strncmp(url, "http://", 7) != 0 && url[0] != '/') {
        return 0;
    }
    for (const unsigned char *c = (const unsigned char *)url; *c; c++) {
        if (*c < 0x20 || *c == 0x7f) {
            return 0;
        }
    }
    return 1;
}

static void *reap(void *p) {
    waitpid((pid_t)(intptr_t)p, NULL, 0);
    return NULL;
}

// linux: xdg-open with the user's own HOME (norns runs with HOME = the norns home, and a
// browser started with that would make a new profile there)
static char **user_environ(void) {
    static char *env[512];
    static char home[1100];
    struct passwd *pw = getpwuid(getuid());
    int n = 0;
    if (pw != NULL && pw->pw_dir != NULL) {
        snprintf(home, sizeof home, "HOME=%s", pw->pw_dir);
        env[n++] = home;
    }
    for (char **e = environ; *e != NULL && n < 511; e++) {
        if (strncmp(*e, "HOME=", 5) != 0 || n == 0) {
            env[n++] = *e;
        }
    }
    env[n] = NULL;
    return env;
}

int macos_open_url(const char *url) {
    if (url == NULL || !allowed(url)) {
        fprintf(stderr, "open_url: refused\n");
        return -1;
    }
    pid_t pid;
    char *argv[] = {(char *)"xdg-open", (char *)url, NULL};
    if (posix_spawnp(&pid, "xdg-open", NULL, NULL, argv, user_environ()) != 0) {
        return -1;
    }
    pthread_t t;
    if (pthread_create(&t, NULL, reap, (void *)(intptr_t)pid) == 0) {
        pthread_detach(t);
    }
    return 0;
}
