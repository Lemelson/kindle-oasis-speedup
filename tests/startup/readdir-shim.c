/* test only, for the cold-disk measurement: ext4 seen through 64-bit QEMU hands out directory offsets that the 32-bit readdir refuses
 * (EOVERFLOW). Not needed on the Kindle or on tmpfs. */
#define _GNU_SOURCE
#include <dirent.h>
#include <string.h>
struct dirent *readdir(DIR *d) {
    static struct dirent r; struct dirent64 *e = readdir64(d); if (!e) return 0;
    r.d_ino = (ino_t)e->d_ino; r.d_type = e->d_type; r.d_reclen = sizeof r; strncpy(r.d_name, e->d_name, sizeof r.d_name - 1);
    return &r;
}
