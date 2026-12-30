// SPDX-License-Identifier: GPL-2.0-only
/* Guest-only I2C-HID fixture; firmware keyboard chords, not a device dump. */
#include <fcntl.h>
#include <glob.h>
#include <linux/input.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int keyboard(void)
{
	glob_t paths = {0};
	int fd = -1;

	if (glob("/dev/input/event*", 0, NULL, &paths))
		return -1;
	for (size_t i = 0; i < paths.gl_pathc; i++) {
		char name[128], phys[128];

		fd = open(paths.gl_pathv[i], O_RDONLY | O_NONBLOCK);
		if (fd < 0)
			continue;
		if (ioctl(fd, EVIOCGNAME(sizeof(name)), name) > 0 &&
		    strcmp(name, "hid-over-i2c 2808:509C Keyboard") == 0 &&
		    ioctl(fd, EVIOCGPHYS(sizeof(phys)), phys) > 0 &&
		    strcmp(phys, "i2c-FTSC1000") == 0)
			break;
		close(fd);
		fd = -1;
	}
	globfree(&paths);
	return fd;
}

static int send_report(int fd, int code)
{
	char b = '0' + code;

	return lseek(fd, 0, SEEK_SET) != 0 || write(fd, &b, 1) != 1;
}

static int chord(int keys, unsigned int code, int packet)
{
	int observed[12], count = 0;
	struct pollfd p = { .fd = keys, .events = POLLIN };
	int inject = open("/sys/module/latte_mock/parameters/inject", O_WRONLY);
	struct input_event e;

	if (inject < 0)
		return 1;
	for (int phase = 0; phase < 2; phase++) {
		if (send_report(inject, phase ? 6 : packet))
			return 1;
		for (;;) {
			if (poll(&p, 1, 2000) != 1 || read(keys, &e, sizeof(e)) != sizeof(e))
				return 1;
			if (e.type == EV_SYN && e.code == SYN_REPORT)
				break;
			if (e.type == EV_KEY) {
				if (count >= 12 || e.value != 1 - phase)
					return 1;
				observed[count++] = e.value ? e.code : -e.code;
			}
		}
	}
	close(inject);
	printf("BEZEL_%02x=", code);
	for (int i = 0; i < count; i++)
		printf("%s%d", i ? "," : "", observed[i]);
	puts("");
	return 0;
}

int main(void)
{
	int keys;

	if (getppid() != 1 || access("/latte-touch-guest", F_OK))
		return 2;
	keys = keyboard();
	if (keys < 0)
		return 3;
	return chord(keys, 0x16, 3) || chord(keys, 0x29, 4) || chord(keys, 0x2a, 5);
}
