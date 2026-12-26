/* kppwake: wakes the i.MX7D memory bus at the first touch or key press.
 *
 * Why: with Wi-Fi off the kernel (busfreq-imx.c) drops LPDDR3 from 521 to 24 MHz about 3 s after the last DMA user is gone, and only the
 * e-ink update at the END of a page turn asks for the fast clock again: all the CPU work of the turn runs on 24 MHz memory.
 * What: writing "1" to the driver's own "enable" switch (it is 1 already) sets the fast clock at once and re-arms the kernel's own timer
 * that lowers it again. So the switch never leaves its stock value. A longer job (first opening of a book, a search) would lose the fast
 * clock half way: 2.5 s after a press the CPU load is looked at, and while it stays high the switch is written again, for at most 30 s.
 * Otherwise the process sleeps in poll(). It only reads /dev/input (no grab).
 * kppwake [-v] [PID]: with PID it exits at the first input after that process is gone. */
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#ifndef ENABLE
#define ENABLE "/sys/bus/platform/drivers/imx_busfreq/soc:busfreq/enable"
#define INPUT "/dev/input/event%d"
#endif
#define MAXDEV 8
#define GAP_MS 1000   /* the kernel keeps the fast clock for about 3 s; no need to repeat sooner */
#define CHECK_MS 2500 /* look at the load just before the clock would drop */
#define MAX_MS 30000  /* after the last press */
#define BUSY_PCT 40   /* of both cores together: one core working flat out is 50; the chores after a page turn stay below */
#define has(bits, n) ((bits[(n) / 8] >> ((n) % 8)) & 1)

static struct pollfd p[MAXDEV];
static int n, verbose;

static int64_t now_ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000LL + t.tv_nsec / 1000000; }

static int busy_pct(void) { /* since the previous call */
    static unsigned long long idle0, all0;
    unsigned long long v[8] = {0}, all = 0;
    FILE *f = fopen("/proc/stat", "re");
    if (!f) return 0;
    int got = fscanf(f, "cpu %llu %llu %llu %llu %llu %llu %llu %llu", v, v + 1, v + 2, v + 3, v + 4, v + 5, v + 6, v + 7);
    fclose(f);
    if (got != 8) return 0;
    for (int i = 0; i < 8; i++) all += v[i];
    int pct = all > all0 ? (int)(100 - 100 * (v[3] - idle0) / (all - all0)) : 0;   /* v[3] = idle; waiting for storage counts as work */
    idle0 = v[3]; all0 = all;
    return pct;
}

static void open_devices(void) {
    for (int i = 0; i < 16 && n < MAXDEV; i++) {
        char path[128], name[64] = "?";
        unsigned char keys[KEY_MAX / 8 + 1] = {0}, sw[SW_MAX / 8 + 1] = {0};
        snprintf(path, sizeof path, INPUT, i);
        int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        ioctl(fd, EVIOCGNAME(sizeof name), name);
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys);
        ioctl(fd, EVIOCGBIT(EV_SW, sizeof sw), sw);
        /* touch screen, page buttons, power button, cover sensor; not the light and motion sensors, which report all the time */
        if (!has(keys, BTN_TOUCH) && !has(keys, KEY_PAGEUP) && !has(keys, KEY_PAGEDOWN) && !has(keys, KEY_POWER) && !has(sw, SW_LID)) { close(fd); continue; }
        if (verbose) printf("%s %s\n", path, name);
        p[n].fd = fd; p[n++].events = POLLIN;
    }
}

/* Empties the devices. 1 = a finger, key or cover did something; a device that is gone is dropped (poll skips fd -1), *alive = devices left. */
static int drain(int *alive) {
    int input = 0; *alive = 0;
    for (int i = 0; i < n; i++) {
        struct input_event ev[32]; ssize_t r;
        if (p[i].fd < 0) continue;
        if (p[i].revents & POLLIN) while ((r = read(p[i].fd, ev, sizeof ev)) > 0)
            for (size_t k = 0; k < r / sizeof *ev; k++) input |= ev[k].type == EV_KEY || ev[k].type == EV_ABS || ev[k].type == EV_SW;
        if (p[i].revents & (POLLERR | POLLHUP | POLLNVAL)) { close(p[i].fd); p[i].fd = -1; } else ++*alive;
    }
    return input;
}

int main(int argc, char **argv) {
    verbose = argc > 1 && !strcmp(argv[1], "-v");
    pid_t follow = argc > 1 + verbose ? atoi(argv[1 + verbose]) : 0;
    int sys = open(ENABLE, O_RDWR | O_CLOEXEC);
    char cur = 0;
    if (sys < 0 || read(sys, &cur, 1) < 0) { perror(ENABLE); return 1; }
    for (int i = 0; open_devices(), !n; i++) { if (i == 12) { fprintf(stderr, "no input devices\n"); return 1; } sleep(5); }
    if (verbose) fflush(stdout);
    int64_t last = now_ms() - GAP_MS, press = 0;  /* last write, last press */
    for (int watch = 0;;) {
        int r = poll(p, n, watch ? CHECK_MS : -1), wake, alive = 1;
        if (r < 0 && errno != EINTR) return 1;
        if (follow && kill(follow, 0) < 0 && errno == ESRCH) return 0;
        if (r < 0) continue;
        int64_t t = now_ms();
        if (r > 0) {
            if (!drain(&alive)) { if (!alive) return 1; continue; }
            press = t; wake = t - last >= GAP_MS;
        } else {
            int b = busy_pct();
            wake = watch = b >= BUSY_PCT && t - press < MAX_MS;
            if (verbose) printf("load %d%%\n", b);
        }
        if (wake) {
            ssize_t w = pwrite(sys, "1", 1, 0);
            last = now_ms();
            if (r > 0) busy_pct();                /* the load is counted from the press */
            watch = 1;
            if (verbose) printf("wake %lld ms after the press, write=%zd took %lld ms\n", (long long)(t - press), w, (long long)(last - t));
        }
        if (verbose) fflush(stdout);
    }
}
