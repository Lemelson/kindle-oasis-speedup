/* test only: LD_PRELOAD before libkppcc.so. KPPFAULT=write|close|rename|open|fsync makes that call (or its *at form) fail for paths
 * ending in ".tmp" (the copies' temporary files); KPPFAULT_ERRNO (default 28 ENOSPC). KPPFAULT=read: reading a regular file fails.
 * KPPFAULT=nofile: no more than KPPFAULT_N (default 1) files open at the same time, directories not counted (KPPFAULT_ERRNO 23, 24).
 * KPPFAULT=kill: SIGKILL instead of the rename number KPPFAULT_N (default 1), so a temporary file is left behind. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
static int is(const char *w) { const char *e = getenv("KPPFAULT"); return e && !strcmp(e, w); }
static int err(void) { const char *e = getenv("KPPFAULT_ERRNO"); errno = e ? atoi(e) : ENOSPC; return -1; }
static int tmpfd(int fd) { char l[64], p[400]; snprintf(l, sizeof l, "/proc/self/fd/%d", fd); ssize_t n = readlink(l, p, sizeof p - 1); if (n < 4) return 0; p[n] = 0; return !strcmp(p + n - 4, ".tmp"); }
static int tmpp(const char *p) { size_t n = strlen(p); return n > 4 && !strcmp(p + n - 4, ".tmp"); }
static char held[1024]; static int nheld; /* for nofile: descriptors of files given out and not closed yet */
static int full(int fl) { const char *e = getenv("KPPFAULT_N"); return is("nofile") && !(fl & O_DIRECTORY) && nheld >= (e ? atoi(e) : 1); }
static int hold(int fd, int fl) { if (fd >= 0 && fd < 1024 && !(fl & O_DIRECTORY)) { held[fd] = 1; nheld++; } return fd; }
ssize_t write(int fd, const void *b, size_t n) {
    static ssize_t (*r)(int, const void *, size_t); if (!r) r = dlsym(RTLD_NEXT, "write");
    if (is("write") && tmpfd(fd)) { if (n > 1000) r(fd, b, 1000); return err(); }   /* partial file, then the error */
    return r(fd, b, n);
}
int close(int fd) {
    static int (*r)(int); if (!r) r = dlsym(RTLD_NEXT, "close");
    if (fd >= 0 && fd < 1024 && held[fd]) { held[fd] = 0; nheld--; }
    if (is("close") && tmpfd(fd)) { r(fd); return err(); }
    return r(fd);
}
ssize_t read(int fd, void *b, size_t n) {
    static ssize_t (*r)(int, void *, size_t); struct stat st; if (!r) r = dlsym(RTLD_NEXT, "read");
    if (is("read") && fstat(fd, &st) == 0 && S_ISREG(st.st_mode)) return err();
    return r(fd, b, n);
}
int fsync(int fd) {
    static int (*r)(int); if (!r) r = dlsym(RTLD_NEXT, "fsync");
    if (is("fsync") && tmpfd(fd)) return err();
    return r(fd);
}
static void kill_at(const char *tmp) {
    static int k; const char *e = getenv("KPPFAULT_N");
    if (is("kill") && tmpp(tmp) && ++k == (e ? atoi(e) : 1)) raise(SIGKILL);
}
int rename(const char *a, const char *b) {
    static int (*r)(const char *, const char *); if (!r) r = dlsym(RTLD_NEXT, "rename");
    kill_at(a);
    if (is("rename") && tmpp(a)) return err();
    return r(a, b);
}
int renameat(int da, const char *a, int db, const char *b) {
    static int (*r)(int, const char *, int, const char *); if (!r) r = dlsym(RTLD_NEXT, "renameat");
    kill_at(a);
    if (is("rename") && tmpp(a)) return err();
    return r(da, a, db, b);
}
int open(const char *p, int fl, ...) {
    static int (*r)(const char *, int, ...); if (!r) r = dlsym(RTLD_NEXT, "open");
    va_list ap; va_start(ap, fl); int m = va_arg(ap, int); va_end(ap);
    if ((is("open") && tmpp(p)) || full(fl)) return err();
    return hold(r(p, fl, m), fl);
}
int openat(int d, const char *p, int fl, ...) {
    static int (*r)(int, const char *, int, ...); if (!r) r = dlsym(RTLD_NEXT, "openat");
    va_list ap; va_start(ap, fl); int m = va_arg(ap, int); va_end(ap);
    if ((is("open") && tmpp(p)) || full(fl)) return err();
    return hold(r(d, p, fl, m), fl);
}
