// SPDX-License-Identifier: GPL-2.0-only
// Tiny static PID 1 for the throwaway Btrfs root only. Never install it.
#include <fcntl.h>
#include <linux/magic.h>
#include <stdio.h>
#include <string.h>
#include <sys/reboot.h>
#include <sys/utsname.h>
#include <sys/vfs.h>
#include <unistd.h>

int main(void)
{
    struct statfs fs;
    struct utsname u;
    char flag;
    int fd = open("/dev/ttyS0", O_WRONLY);
    int sig = open("/sys/module/module/parameters/sig_enforce", O_RDONLY);
    int ok = getpid() == 1 && !statfs("/", &fs) && fs.f_type == BTRFS_SUPER_MAGIC &&
        !uname(&u) && !strcmp(u.release, "7.4.0-mipad2-ml1") &&
        !access("/ML1-ROOT-AT", F_OK) && access("/etc/initrd-release", F_OK) &&
        sig >= 0 && read(sig, &flag, 1) == 1 && flag == 'Y';

    dprintf(fd < 0 ? 1 : fd, "\nML1_SWITCH_ROOT_%s\n", ok ? "PASS" : "FAIL");
    sync();
    reboot(RB_POWER_OFF);
    return 1;
}
