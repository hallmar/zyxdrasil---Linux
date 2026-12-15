// /home/we, the norns' home, on a computer.
//
// Zyxdrasil was written for a norns, whose home is /home/we, and names that folder in a
// few places: Lua (io.open, package.cpath), shell commands (cp, its helper programs) and
// SuperCollider. norns itself uses $HOME. On a computer Zyxdrasil's home is ~/zyxdrasil,
// and there is no /home/we (making one needs root, and is one folder for every user).
//
// This library is loaded into every program the launcher starts (LD_PRELOAD: matron,
// sclang, scsynth, and through them the shell and every command it runs). It sits in front
// of the C library's file functions, and a path that is /home/we or starts with /home/we/
// is replaced with the home in ZYXDRASIL_HOME_WE before the call goes on:
//     /home/we/dust/data/x  ->  /home/<you>/zyxdrasil/dust/data/x
// Nothing else is changed: other paths, the data, results coming back (getcwd and
// realpath give the real path, which works everywhere too). Without ZYXDRASIL_HOME_WE it
// changes nothing. Programs that don't use the C library (Zyxdrasil's Go helpers) don't
// see it: linux/build-zyxdrasil.sh gives oscnotify, the one that is passed such a path, a
// wrapper.
//
// Not mapped: dlopen (a library finds its neighbours by who called dlopen, and that would
// be this one; Zyxdrasil's Lua needs no library from /home/we), and the stat names of C
// libraries older than Ubuntu 24.04's.
//
// It is the computer's own setting for one folder name, not a sandbox: it adds no access
// and takes none away. A user named "we" on this computer keeps their files: for these
// programs /home/we is Zyxdrasil's home.

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <limits.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <unistd.h>
#include <utime.h>

#define WE "/home/we"
#define WE_LEN (sizeof WE - 1)

static char home[PATH_MAX];
static size_t home_len = 0;

__attribute__((constructor)) static void home_we_init(void) {
    const char *h = getenv("ZYXDRASIL_HOME_WE");
    if (h == NULL || h[0] != '/') {
        return;
    }
    size_t n = strlen(h);
    while (n > 1 && h[n - 1] == '/') {
        n--; // no trailing slash: "/home/we/x" becomes "<home>/x"
    }
    if (n >= sizeof home) {
        return;
    }
    memcpy(home, h, n);
    home[n] = '\0';
    home_len = n;
}

// the path to use: `path` itself, or the mapped one in `buf` (PATH_MAX bytes)
static const char *map(const char *path, char *buf) {
    if (home_len == 0 || path == NULL || strncmp(path, WE, WE_LEN) != 0) {
        return path;
    }
    if (path[WE_LEN] != '\0' && path[WE_LEN] != '/') {
        return path; // /home/wendy, /home/we2: not ours
    }
    size_t rest = strlen(path + WE_LEN);
    if (home_len + rest >= PATH_MAX) {
        return path;
    }
    memcpy(buf, home, home_len);
    memcpy(buf + home_len, path + WE_LEN, rest + 1);
    return buf;
}

// the next definition of `name` (the C library's), looked up once
#define REAL(ret, name, ...)                                                                       \
    static ret (*real_##name)(__VA_ARGS__) = NULL;                                                 \
    if (real_##name == NULL) {                                                                     \
        real_##name = (ret(*)(__VA_ARGS__))dlsym(RTLD_NEXT, #name);                                \
    }

// a function with one path, the argument named `path`
#define ONE_PATH(ret, name, params, args, ...)                                                     \
    ret name params {                                                                              \
        REAL(ret, name, __VA_ARGS__)                                                               \
        char buf[PATH_MAX];                                                                        \
        path = map(path, buf);                                                                     \
        return real_##name args;                                                                   \
    }

// one with two paths (rename, link, ...)
#define TWO_PATHS(ret, name, params, args, ...)                                                    \
    ret name params {                                                                              \
        REAL(ret, name, __VA_ARGS__)                                                               \
        char buf1[PATH_MAX], buf2[PATH_MAX];                                                       \
        from = map(from, buf1);                                                                    \
        to = map(to, buf2);                                                                        \
        return real_##name args;                                                                   \
    }

// open's mode is there only when a file can be made
static mode_t open_mode(int flags, va_list ap) {
    return (flags & O_CREAT) || (flags & O_TMPFILE) == O_TMPFILE ? (mode_t)va_arg(ap, int) : 0;
}

#define OPEN(name)                                                                                 \
    int name(const char *path, int flags, ...) {                                                   \
        REAL(int, name, const char *, int, ...)                                                    \
        va_list ap;                                                                                \
        va_start(ap, flags);                                                                       \
        mode_t mode = open_mode(flags, ap);                                                        \
        va_end(ap);                                                                                \
        char buf[PATH_MAX];                                                                        \
        return real_##name(map(path, buf), flags, mode);                                           \
    }

#define OPENAT(name)                                                                               \
    int name(int dir, const char *path, int flags, ...) {                                          \
        REAL(int, name, int, const char *, int, ...)                                               \
        va_list ap;                                                                                \
        va_start(ap, flags);                                                                       \
        mode_t mode = open_mode(flags, ap);                                                        \
        va_end(ap);                                                                                \
        char buf[PATH_MAX];                                                                        \
        return real_##name(dir, map(path, buf), flags, mode);                                      \
    }

//// opening files and folders

OPEN(open)
OPEN(open64)
OPENAT(openat)
OPENAT(openat64)
// what _FORTIFY_SOURCE builds call for open / openat
ONE_PATH(int, __open_2, (const char *path, int flags), (path, flags), const char *, int)
ONE_PATH(int, __open64_2, (const char *path, int flags), (path, flags), const char *, int)
ONE_PATH(int, __openat_2, (int dir, const char *path, int flags), (dir, path, flags), int, const char *, int)
ONE_PATH(int, __openat64_2, (int dir, const char *path, int flags), (dir, path, flags), int, const char *, int)
ONE_PATH(int, creat, (const char *path, mode_t mode), (path, mode), const char *, mode_t)
ONE_PATH(int, creat64, (const char *path, mode_t mode), (path, mode), const char *, mode_t)

ONE_PATH(FILE *, fopen, (const char *path, const char *mode), (path, mode), const char *, const char *)
ONE_PATH(FILE *, fopen64, (const char *path, const char *mode), (path, mode), const char *, const char *)
ONE_PATH(FILE *, freopen, (const char *path, const char *mode, FILE *f), (path, mode, f), const char *,
         const char *, FILE *)
ONE_PATH(FILE *, freopen64, (const char *path, const char *mode, FILE *f), (path, mode, f), const char *,
         const char *, FILE *)

ONE_PATH(DIR *, opendir, (const char *path), (path), const char *)
ONE_PATH(int, scandir,
         (const char *path, struct dirent ***list, int (*filter)(const struct dirent *),
          int (*compare)(const struct dirent **, const struct dirent **)),
         (path, list, filter, compare), const char *, struct dirent ***, int (*)(const struct dirent *),
         int (*)(const struct dirent **, const struct dirent **))
ONE_PATH(int, scandir64,
         (const char *path, struct dirent64 ***list, int (*filter)(const struct dirent64 *),
          int (*compare)(const struct dirent64 **, const struct dirent64 **)),
         (path, list, filter, compare), const char *, struct dirent64 ***, int (*)(const struct dirent64 *),
         int (*)(const struct dirent64 **, const struct dirent64 **))

//// looking at files

ONE_PATH(int, stat, (const char *path, struct stat *st), (path, st), const char *, struct stat *)
ONE_PATH(int, stat64, (const char *path, struct stat64 *st), (path, st), const char *, struct stat64 *)
ONE_PATH(int, lstat, (const char *path, struct stat *st), (path, st), const char *, struct stat *)
ONE_PATH(int, lstat64, (const char *path, struct stat64 *st), (path, st), const char *, struct stat64 *)
ONE_PATH(int, fstatat, (int dir, const char *path, struct stat *st, int flags), (dir, path, st, flags), int,
        const char *, struct stat *, int)
ONE_PATH(int, fstatat64, (int dir, const char *path, struct stat64 *st, int flags), (dir, path, st, flags),
        int, const char *, struct stat64 *, int)
ONE_PATH(int, statx, (int dir, const char *path, int flags, unsigned int mask, struct statx *st),
        (dir, path, flags, mask, st), int, const char *, int, unsigned int, struct statx *)
ONE_PATH(int, access, (const char *path, int how), (path, how), const char *, int)
ONE_PATH(int, euidaccess, (const char *path, int how), (path, how), const char *, int)
ONE_PATH(int, eaccess, (const char *path, int how), (path, how), const char *, int)
ONE_PATH(int, faccessat, (int dir, const char *path, int how, int flags), (dir, path, how, flags), int,
        const char *, int, int)
ONE_PATH(ssize_t, readlink, (const char *path, char *out, size_t size), (path, out, size), const char *,
         char *, size_t)
ONE_PATH(ssize_t, readlinkat, (int dir, const char *path, char *out, size_t size), (dir, path, out, size),
        int, const char *, char *, size_t)
ONE_PATH(char *, realpath, (const char *path, char *out), (path, out), const char *, char *)
ONE_PATH(char *, canonicalize_file_name, (const char *path), (path), const char *)

//// changing files

ONE_PATH(int, mkdir, (const char *path, mode_t mode), (path, mode), const char *, mode_t)
ONE_PATH(int, mkdirat, (int dir, const char *path, mode_t mode), (dir, path, mode), int, const char *, mode_t)
ONE_PATH(int, rmdir, (const char *path), (path), const char *)
ONE_PATH(int, unlink, (const char *path), (path), const char *)
ONE_PATH(int, unlinkat, (int dir, const char *path, int flags), (dir, path, flags), int, const char *, int)
ONE_PATH(int, remove, (const char *path), (path), const char *)
TWO_PATHS(int, rename, (const char *from, const char *to), (from, to), const char *, const char *)
TWO_PATHS(int, renameat, (int fd1, const char *from, int fd2, const char *to), (fd1, from, fd2, to), int,
          const char *, int, const char *)
TWO_PATHS(int, renameat2, (int fd1, const char *from, int fd2, const char *to, unsigned int flags),
          (fd1, from, fd2, to, flags), int, const char *, int, const char *, unsigned int)
TWO_PATHS(int, link, (const char *from, const char *to), (from, to), const char *, const char *)
TWO_PATHS(int, linkat, (int fd1, const char *from, int fd2, const char *to, int flags),
          (fd1, from, fd2, to, flags), int, const char *, int, const char *, int)
// a link's own name is mapped, and what it points to too, so that it works for every program
TWO_PATHS(int, symlink, (const char *from, const char *to), (from, to), const char *, const char *)
TWO_PATHS(int, symlinkat, (const char *from, int dir, const char *to), (from, dir, to), const char *, int,
          const char *)
ONE_PATH(int, chmod, (const char *path, mode_t mode), (path, mode), const char *, mode_t)
ONE_PATH(int, fchmodat, (int dir, const char *path, mode_t mode, int flags), (dir, path, mode, flags), int,
        const char *, mode_t, int)
ONE_PATH(int, chown, (const char *path, uid_t u, gid_t g), (path, u, g), const char *, uid_t, gid_t)
ONE_PATH(int, lchown, (const char *path, uid_t u, gid_t g), (path, u, g), const char *, uid_t, gid_t)
ONE_PATH(int, fchownat, (int dir, const char *path, uid_t u, gid_t g, int flags), (dir, path, u, g, flags),
        int, const char *, uid_t, gid_t, int)
ONE_PATH(int, truncate, (const char *path, off_t len), (path, len), const char *, off_t)
ONE_PATH(int, truncate64, (const char *path, off64_t len), (path, len), const char *, off64_t)
ONE_PATH(int, utime, (const char *path, const struct utimbuf *t), (path, t), const char *,
         const struct utimbuf *)
ONE_PATH(int, utimes, (const char *path, const struct timeval t[2]), (path, t), const char *,
         const struct timeval *)
ONE_PATH(int, utimensat, (int dir, const char *path, const struct timespec t[2], int flags),
        (dir, path, t, flags), int, const char *, const struct timespec *, int)
ONE_PATH(int, mkfifo, (const char *path, mode_t mode), (path, mode), const char *, mode_t)
ONE_PATH(int, chdir, (const char *path), (path), const char *)

//// running programs (the shell finds a command at /home/we/...)

ONE_PATH(int, execve, (const char *path, char *const argv[], char *const envp[]), (path, argv, envp),
         const char *, char *const *, char *const *)
ONE_PATH(int, execv, (const char *path, char *const argv[]), (path, argv), const char *, char *const *)
ONE_PATH(int, execvp, (const char *path, char *const argv[]), (path, argv), const char *, char *const *)
ONE_PATH(int, execvpe, (const char *path, char *const argv[], char *const envp[]), (path, argv, envp),
         const char *, char *const *, char *const *)

int posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *fa,
                const posix_spawnattr_t *attr, char *const argv[], char *const envp[]) {
    REAL(int, posix_spawn, pid_t *, const char *, const posix_spawn_file_actions_t *,
         const posix_spawnattr_t *, char *const *, char *const *)
    char buf[PATH_MAX];
    return real_posix_spawn(pid, map(path, buf), fa, attr, argv, envp);
}

int posix_spawnp(pid_t *pid, const char *path, const posix_spawn_file_actions_t *fa,
                 const posix_spawnattr_t *attr, char *const argv[], char *const envp[]) {
    REAL(int, posix_spawnp, pid_t *, const char *, const posix_spawn_file_actions_t *,
         const posix_spawnattr_t *, char *const *, char *const *)
    char buf[PATH_MAX];
    return real_posix_spawnp(pid, map(path, buf), fa, attr, argv, envp);
}
