/* stand-in for /app/bin/KPPMainApp: writes when it was reached and what launch.sh gave it to /tmp/app.out, then exits.
 * Built static for the launch.sh tests (LD_PRELOAD has no effect on it) and against the Kindle's own glibc for the whole chain.
 * "app now": only prints the clock. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
extern char **environ;
int main(int argc, char **argv) {
    struct timespec t; clock_gettime(CLOCK_BOOTTIME, &t);
    if (argc > 1 && !strcmp(argv[1], "now")) { printf("%ld%03ld\n", (long)t.tv_sec, t.tv_nsec / 1000000); return 0; }
    FILE *f = fopen("/tmp/app.tmp", "w"); if (!f) return 1;
    fprintf(f, "ms %ld%03ld\npid %d\n", (long)t.tv_sec, t.tv_nsec / 1000000, (int)getpid());
    pid_t c = fork(); if (!c) _exit(0);          /* pid numbers of the container: how many processes the launch started */
    fprintf(f, "next %d\nLD_PRELOAD %s\n", (int)c, getenv("LD_PRELOAD") ? getenv("LD_PRELOAD") : "-");
    for (char **e = environ; *e; e++) if (!strncmp(*e, "KPP", 3)) fprintf(f, "env %s\n", *e);
    fclose(f); rename("/tmp/app.tmp", "/tmp/app.out");
    if (access("/tmp/app.stay", F_OK) == 0) { sleep(3); f = fopen("/tmp/app.stayed", "w"); if (f) fclose(f); }   /* was it left alone? */
    return 0;
}
