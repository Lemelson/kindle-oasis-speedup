/* xrotfix [status|on|off]: keeps the X server of the Kindle Oasis 3 (FW 5.18.2) alive when the Kindle is turned over during a touch.
 *
 * On every orientation change the "multitouch" driver (property handler at 0x7268) calls InitPointerDeviceStruct() again for the touch device that
 * is already running: Xorg gets a second valuator, acceleration scheme, property handlers ... while the input thread may be delivering a touch, and
 * dies. The driver only needs the new axis ranges, which the xf86InitValuatorAxisStruct() calls next to it set in place. This tool skips the
 * re-creation: the call at 0x74b8 becomes "mov r0, #1" (success), the four xf86InitValuatorDefaults() calls become "nop".
 * It edits the running process only (private copy of the code page); files stay as they are, an Xorg restart or a reboot brings the stock code back.
 * Before that the whole handler is checked: the driver file by its hash, the running code word by word against the file.
 * Exit: 0 done / already so, 1 usage, 2 refused, Xorg as before, 3 a write failed half way (reboot). */
#define _GNU_SOURCE
#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define FROM 0x7268u                        /* the handler: file offset = address in the module */
#define TO 0x7700u
#define HASH 0x211379b724cc53ffULL          /* FNV-1a-64 of these bytes in the driver file of FW 5.18.2 */
#define WORDS ((TO - FROM) / 4)
static const struct { uint32_t at, fixed; } C[] = {
    {0x74b8, 0xe3a00001}, {0x74fc, 0xe1a00000}, {0x7534, 0xe1a00000}, {0x75c0, 0xe1a00000}, {0x75f8, 0xe1a00000}};
#define N (int)(sizeof C / sizeof *C)
#define STOCK(i) stock[(C[i].at - FROM) / 4]

static int refuse(const char *why, uint32_t at) { fprintf(stderr, "%s (0x%x), nothing changed\n", why, at); return 2; }

/* writes one instruction unless it is there already; true if it is there afterwards */
static int put(int fd, uint32_t at, uint32_t w) {
    uint32_t v = 0;
    if (pread(fd, &v, 4, at) == 4 && v == w) return 1;
    return pwrite(fd, &w, 4, at) == 4 && pread(fd, &v, 4, at) == 4 && v == w;
}

static int xorg_pid(void) {
    DIR *d = opendir("/proc"); struct dirent *e; int pid = 0; char p[300], c[32];
    while (d && !pid && (e = readdir(d))) {
        if (e->d_name[0] < '0' || e->d_name[0] > '9') continue;
        snprintf(p, sizeof p, "/proc/%s/comm", e->d_name);
        FILE *f = fopen(p, "r"); if (!f) continue;
        if (fgets(c, sizeof c, f) && !strcmp(c, "Xorg\n")) pid = atoi(e->d_name);
        fclose(f);
    }
    if (d) closedir(d);
    return pid;
}

int main(int argc, char **argv) {
    const char *cmd = argc > 1 ? argv[1] : "status"; int on = !strcmp(cmd, "on"), off = !strcmp(cmd, "off");
    if (!on && !off && strcmp(cmd, "status")) { fprintf(stderr, "usage: xrotfix [status|on|off]\n"); return 1; }
    int pid = xorg_pid(); if (!pid) return refuse("no Xorg", 0);
    char p[64], l[512], so[256] = ""; uint32_t base = 0;
    snprintf(p, sizeof p, "/proc/%d/maps", pid); FILE *m = fopen(p, "r");
    while (m && fgets(l, sizeof l, m)) {
        unsigned long a, z, o; char perm[8], path[256] = "";
        if (sscanf(l, "%lx-%lx %7s %lx %*s %*s %255s", &a, &z, perm, &o, path) == 5 && perm[2] == 'x' && o == 0 && z - a >= TO && strstr(path, "/multitouch.so")) { base = a; strcpy(so, path); }
    }
    if (m) fclose(m);
    if (!base) return refuse("touch driver not found in Xorg", 0);

    uint32_t stock[WORDS], live[WORDS]; uint64_t h = 0xcbf29ce484222325ULL;
    int f = open(so, O_RDONLY);
    if (f < 0 || pread(f, stock, sizeof stock, FROM) != sizeof stock) return refuse("cannot read the driver file", 0);
    close(f);
    for (size_t i = 0; i < sizeof stock; i++) h = (h ^ ((unsigned char *)stock)[i]) * 0x100000001b3ULL;
    if (h != HASH) return refuse("another version of the touch driver", 0);

    snprintf(p, sizeof p, "/proc/%d/mem", pid); int fd = open(p, O_RDWR);
    if (fd < 0 || pread(fd, live, sizeof live, base + FROM) != sizeof live) return refuse("cannot read Xorg memory", 0);
    int fixed = 0;
    for (unsigned w = 0; w < WORDS; w++) {
        if (live[w] == stock[w]) continue;
        int i = 0; while (i < N && (C[i].at != FROM + 4 * w || C[i].fixed != live[w])) i++;
        if (i == N) return refuse("unexpected code in Xorg", FROM + 4 * w);
        fixed++;
    }
    /* Any partly written state is safe in this order. If a write fails, what was there before is put back. */
    if (on || off) for (int k = 0; k < N; k++) {
        int i = on ? k : N - 1 - k;
        if (put(fd, base + C[i].at, on ? C[i].fixed : STOCK(i))) continue;
        int bad = 0;
        for (; k >= 0; k--) { i = on ? k : N - 1 - k; bad += !put(fd, base + C[i].at, live[(C[i].at - FROM) / 4]); }
        fprintf(stderr, "write failed, %s\n", bad ? "Xorg is left MIXED: reboot" : "the previous code is back");
        return bad ? 3 : 2;
    }
    printf("Xorg %d: was %s%s\n", pid, fixed == N ? "fixed" : fixed ? "mixed" : "stock", on ? ", now fixed" : off ? ", now stock" : "");
    return 0;
}
