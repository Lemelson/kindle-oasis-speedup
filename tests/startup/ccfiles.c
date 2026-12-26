/* test helper: ccfiles make DIR FIRST COUNT   valid cover-cache files (header + LZ4 block with literals and matches, ~31 KB each)
 *              ccfiles evict DIR              drop DIR's files from the page cache, so that the next read goes to the disk
 *              ccfiles time LIBS PROGRAM ARG  run PROGRAM with LD_PRELOAD=LIBS: prints "wall cpu" in microseconds */
#define _GNU_SOURCE
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
static unsigned rs; static unsigned rnd(void) { rs = rs * 1103515245 + 12345; return rs >> 8; }
static unsigned char *len(unsigned char *q, unsigned n) { while (n >= 255) { *q++ = 255; n -= 255; } *q++ = n; return q; }
static void make(const char *dir, unsigned id) {
    unsigned w = 343, h = 400 + id % 116, raw = (w + 1) / 2 * h, out = 0, csz; static unsigned char b[1 << 20]; unsigned char *q = b + 48;
    char p[400]; rs = id * 2654435761u + 1;
    while (raw - out > 200) {                              /* literals, then a match that reaches back into the output so far */
        unsigned lit = 1 + rnd() % 16, ml = 4 + rnd() % 36, off;
        *q++ = (lit < 15 ? lit : 15) << 4 | (ml - 4 < 15 ? ml - 4 : 15); if (lit >= 15) q = len(q, lit - 15);
        for (unsigned i = 0; i < lit; i++) *q++ = rnd();
        out += lit; off = 1 + rnd() % (out < 65535 ? out : 65535); *q++ = off; *q++ = off >> 8;
        if (ml - 4 >= 15) q = len(q, ml - 4 - 15);
        out += ml;
    }
    unsigned lit = raw - out; *q++ = (lit < 15 ? lit : 15) << 4; if (lit >= 15) q = len(q, lit - 15);
    while (lit--) *q++ = rnd();
    csz = q - b - 48; memset(b, 0, 48);
    b[0] = w; b[1] = w >> 8; b[2] = h; b[3] = h >> 8; b[4] = (w + 1) & 255; b[5] = (w + 1) >> 8; b[8] = csz; b[9] = csz >> 8; b[10] = csz >> 16;
    snprintf(p, sizeof p, "%s/%08x%08x%08x%08x", dir, id * 2654435761u, id * 40503u, id ^ 0xa5a5a5a5u, id);
    int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC, 0644); if (fd < 0 || write(fd, b, csz + 48) != (ssize_t)csz + 48 || close(fd)) { perror(p); exit(1); }
}
int main(int argc, char **argv) {
    if (argc == 5 && !strcmp(argv[1], "make")) { for (int i = 0; i < atoi(argv[4]); i++) make(argv[2], atoi(argv[3]) + i); return 0; }
    if (argc == 3 && !strcmp(argv[1], "evict")) {
        DIR *d = opendir(argv[2]); struct dirent64 *e; char p[600]; if (!d) return 1;
        while ((e = readdir64(d))) { if (e->d_name[0] == '.') continue; snprintf(p, sizeof p, "%s/%s", argv[2], e->d_name);
            int fd = open(p, O_RDONLY); if (fd < 0) continue; fdatasync(fd); posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED); close(fd); }
        return 0;
    }
    if (argc == 5 && !strcmp(argv[1], "time")) {
        struct timespec a, b; struct rusage u; int st; clock_gettime(CLOCK_MONOTONIC, &a);
        pid_t c = fork(); if (!c) { setenv("LD_PRELOAD", argv[2], 1); execl(argv[3], argv[3], argv[4], (char *)0); _exit(127); }
        if (wait4(c, &st, 0, &u) != c || st) return 1;
        clock_gettime(CLOCK_MONOTONIC, &b);
        printf("%ld %ld\n", (long)(b.tv_sec - a.tv_sec) * 1000000 + (b.tv_nsec - a.tv_nsec) / 1000,
               (long)(u.ru_utime.tv_sec + u.ru_stime.tv_sec) * 1000000 + u.ru_utime.tv_usec + u.ru_stime.tv_usec);
        return 0;
    }
    return 2;
}
