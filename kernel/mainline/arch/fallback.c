// SPDX-License-Identifier: GPL-2.0-only
// Static fallback PID 1 for a disposable QEMU boot test only.
#include <stdio.h>
#include <string.h>
#include <sys/reboot.h>
#include <sys/utsname.h>
#include <unistd.h>

int main(void)
{
    struct utsname u;
    int ok = getpid() == 1 && !uname(&u) &&
        !strcmp(u.release, "7.2.15-mipad2-integrated-lpat31");

    dprintf(1, "\n%s\n", ok ? "QUAL_LPAT31_PASS=1" : "QUAL_FAILURE=1");
    reboot(RB_POWER_OFF);
    return 1;
}
