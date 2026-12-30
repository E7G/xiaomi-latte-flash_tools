// SPDX-License-Identifier: GPL-2.0-only
/* Read real evdev events from the guest's emulated I2C-HID touchscreen. */
#include <errno.h>
#include <fcntl.h>
#include <sys/syscall.h>
#include <linux/input.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int frame(int fd, int down, int delta)
{
	struct pollfd p = { .fd = fd, .events = POLLIN };
	struct input_event ev;
	int x = -1, y = -1, tip = -1, tracking = -2;
	int trigger = open("/sys/module/latte_mock/parameters/inject", O_WRONLY);

	if (trigger < 0 || write(trigger, down ? "1" : "2", 1) != 1)
		return 1;
	close(trigger);
	for (int i = 0; i < 32; i++) {
		if (poll(&p, 1, 2500) != 1 || read(fd, &ev, sizeof(ev)) != sizeof(ev))
			return 1;
		if (ev.type == EV_ABS && ev.code == ABS_MT_POSITION_X)
			x = ev.value;
		if (ev.type == EV_ABS && ev.code == ABS_MT_POSITION_Y)
			y = ev.value;
		if (ev.type == EV_ABS && ev.code == ABS_MT_TRACKING_ID)
			tracking = ev.value;
		if (ev.type == EV_KEY && ev.code == BTN_TOUCH)
			tip = ev.value;
		if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
			printf("FTSC_FRAME=%d,%d,%d,%d\n", tip, x, y, tracking);
			if (tip != down)
				return 1;
			if (down)
				return x != 1234 + delta || y != 2345 + delta || tracking < 0;
			return tracking != -1;
		}
	}
	return 1;
}

int main(int argc, char **argv)
{
	struct input_id id;
	char phys[128];
	unsigned long props = 0;
	int fd, delta = 0;

	if (argc == 3 && !strcmp(argv[2], "alternate"))
		delta = 100;
	else if (argc != 2)
		return 2;
	if (getppid() != 1 || access("/latte-touch-guest", F_OK))
		return 2;
	/* Some insmod implementations retry a failed finit_module via
	 * init_module; test exactly one insertion, including its errno.
	 */
	if (!strcmp(argv[1], "reject")) {
		fd = open("/latte-touch.ko", O_RDONLY);
		if (fd < 0)
			return 4;
		return syscall(SYS_finit_module, fd, "", 0) != -1 || errno != ENODEV;
	}
	fd = open(argv[1], O_RDONLY | O_NONBLOCK);
	if (fd < 0 || ioctl(fd, EVIOCGID, &id) < 0 || id.bustype != BUS_I2C ||
	    id.vendor != 0x2808 || id.product != 0x509c ||
	    ioctl(fd, EVIOCGPHYS(sizeof(phys)), phys) < 0 || strcmp(phys, "i2c-FTSC1000") ||
	    ioctl(fd, EVIOCGPROP(sizeof(props)), &props) < 0 || !(props & (1UL << INPUT_PROP_DIRECT)))
		return 3;
	return frame(fd, 1, delta) || frame(fd, 0, delta);
}
