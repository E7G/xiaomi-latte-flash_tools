// SPDX-License-Identifier: GPL-2.0-only
/* Guest-only composite UHID fixture; firmware keyboard chords, not a device dump. */
#include <fcntl.h>
#include <glob.h>
#include <linux/input.h>
#include <linux/uhid.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static const unsigned char desc[] = {
	/* Touchscreen application with contact ID and tip switch */
	0x05, 0x0d, 0x09, 4, 0xa1, 1, 0x85, 1, 0x09, 0x22, 0xa1, 2,
	0x15, 0, 0x25, 1, 0x75, 1, 0x95, 1, 0x09, 0x42, 0x81, 2,
	0x75, 7, 0x81, 3, 0x25, 9, 0x75, 8, 0x09, 0x51, 0x81, 2,
	0x05, 1, 0x26, 0xff, 0x0f, 0x75, 16, 0x09, 0x30, 0x81, 2,
	0x09, 0x31, 0x81, 2, 0xc0, 0xc0,
	/* Keyboard application, one modifier byte and one usage */
	0x05, 1, 0x09, 6, 0xa1, 1, 0x85, 2, 0x05, 7,
	0x19, 0xe0, 0x29, 0xe7, 0x15, 0, 0x25, 1, 0x75, 1, 0x95, 8,
	0x81, 2, 0x19, 0, 0x29, 0x65, 0x25, 0x65, 0x75, 8, 0x95, 1,
	0x81, 0, 0xc0,
};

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

static void send_event(int fd, const struct uhid_event *ev)
{
	if (write(fd, ev, sizeof(*ev)) != sizeof(*ev)) {
		perror("UHID");
		exit(1);
	}
}

static int chord(int hid, int keys, int modifier, int code)
{
	struct uhid_event ev = { .type = UHID_INPUT2 };
	struct input_event e;
	struct pollfd p = { .fd = keys, .events = POLLIN };
	int observed[12], count = 0;

	ev.u.input2.size = 3;
	ev.u.input2.data[0] = 2;
	ev.u.input2.data[1] = modifier;
	ev.u.input2.data[2] = code;
	send_event(hid, &ev);
	ev.u.input2.data[1] = 0;
	ev.u.input2.data[2] = 0;
	send_event(hid, &ev);
	for (int sync = 0; sync < 2; ) {
		if (poll(&p, 1, 2000) != 1 || read(keys, &e, sizeof(e)) != sizeof(e))
			return 1;
		if (e.type == EV_SYN && e.code == SYN_REPORT)
			sync++;
		if (e.type == EV_KEY) {
			if (count >= 12 || e.value > 1)
				return 1;
			observed[count++] = e.value ? e.code : -e.code;
		}
	}
	printf("BEZEL_%02x=", code);
	for (int i = 0; i < count; i++)
		printf("%s%d", i ? "," : "", observed[i]);
	puts("");
	return 0;
}

int main(void)
{
	struct uhid_event ev = { .type = UHID_CREATE2 };
	struct uhid_create2_req *r = &ev.u.create2;
	int keys = -1;

	if (getppid() != 1 || access("/latte-nav-guest", F_OK))
		return 2;
	int hid = open("/dev/uhid", O_RDWR);
	if (hid < 0)
		return 1;
	r->bus = BUS_I2C;
	r->vendor = 0x2808;
	r->product = 0x509c;
	r->version = 0x100;
	strcpy((char *)r->name, "hid-over-i2c 2808:509C");
	strcpy((char *)r->phys, "i2c-FTSC1000");
	memcpy(r->rd_data, desc, sizeof(desc));
	r->rd_size = sizeof(desc);
	send_event(hid, &ev);
	for (int i = 0; i < 200 && keys < 0; i++) {
		usleep(50000);
		keys = keyboard();
	}
	if (keys < 0)
		return 3;
	for (int pass = 0; pass < 2; pass++) {
		printf("BEZEL_STAGE=%d\n", pass);
		if (chord(hid, keys, 8, 0x16) || chord(hid, keys, 1, 0x29) ||
		    chord(hid, keys, 0, 0x2a))
			return 4;
		fflush(stdout);
		if (pass == 0) {
			close(open("/ready", O_CREAT | O_WRONLY, 0600));
			while (access("/go", F_OK))
				usleep(50000);
		}
	}
	return 0;
}
