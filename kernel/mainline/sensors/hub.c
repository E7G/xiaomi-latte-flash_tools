// SPDX-License-Identifier: GPL-2.0-only
/* Synthetic reports for a private x86_64 QEMU guest only. Not an ISH dump. */
#include <fcntl.h>
#include <linux/input.h>
#include <linux/uhid.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Sensor usage page, numbered physical collections. Feature reports carry
 * power state, reporting state and sample interval. Input words are signed.
 */
#define SENSOR(usage, id) 0x09, usage, 0xa1, 0, 0x85, id, \
	0x15, 1, 0x25, 6, 0x75, 8, 0x95, 1, 0x65, 0, 0x55, 0, \
	0x0a, 0x19, 3, 0xb1, 2, 0x0a, 0x16, 3, 0xb1, 2, \
	0x15, 0, 0x25, 100, 0x0a, 0x0e, 3, 0xb1, 2, \
	0x16, 0, 0x80, 0x26, 0xff, 0x7f, 0x75, 16
#define AXIS(lo) 0x0a, (lo), 4, 0x81, 2
#define XYZ(lo) AXIS(lo), AXIS(lo + 1), AXIS(lo + 2)

static const unsigned char descriptor[] = {
	0x05, 0x20,
	SENSOR(0x73, 1), 0x65, 0x1a, 0x55, 0x0d, XYZ(0x53), 0xc0,
	SENSOR(0x7b, 2), 0x65, 0x1a, 0x55, 0x0d, XYZ(0x53), 0xc0,
	SENSOR(0x76, 3), 0x65, 0x15, XYZ(0x57), 0xc0,
	SENSOR(0x83, 4), XYZ(0x85), 0x65, 0x14, 0x55, 0x0e, AXIS(0x75), 0xc0,
	SENSOR(0x41, 5), 0x65, 1, AXIS(0xd1), 0xc0,
};

static void send_event(int fd, const struct uhid_event *ev)
{
	if (write(fd, ev, sizeof(*ev)) != sizeof(*ev)) {
		perror("UHID write");
		exit(1);
	}
}

int main(int argc, char **argv)
{
	struct uhid_event ev = { .type = UHID_CREATE2 };
	struct uhid_create2_req *hub = &ev.u.create2;
	int fd;

	if (getppid() != 1 || access("/latte-iio-guest", F_OK) ||
	    argc != 2 || strlen(argv[1]) != 1 || !strchr("123", argv[1][0]))
		return 2;
	fd = open("/dev/uhid", O_RDWR);
	if (fd < 0) {
		perror("UHID open");
		return 1;
	}
	strcpy((char *)hub->name, "latte-iio-fixture");
	hub->bus = BUS_INTEL_ISHTP;
	hub->vendor = 0x8086;
	hub->product = argv[1][0] - '0';
	hub->version = 0x200;
	hub->rd_size = sizeof(descriptor);
	memcpy(hub->rd_data, descriptor, sizeof(descriptor));
	send_event(fd, &ev);

	for (;;) {
		struct uhid_event reply = { 0 };
		struct uhid_get_report_reply_req *r = &reply.u.get_report_reply;
		short xyz[] = { -321, 654, -987, 12345 };
		static const unsigned char size[] = { 0, 7, 7, 7, 9, 3 };

		if (read(fd, &ev, sizeof(ev)) != sizeof(ev)) {
			perror("UHID read");
			return 1;
		}
		switch (ev.type) {
		case UHID_GET_REPORT:
			reply.type = UHID_GET_REPORT_REPLY;
			r->id = ev.u.get_report.id;
			r->data[0] = ev.u.get_report.rnum;
			if (!r->data[0] || r->data[0] >= sizeof(size))
				return 1;
			if (ev.u.get_report.rtype == UHID_FEATURE_REPORT) {
				r->size = 4;
				r->data[1] = 2;
				r->data[2] = 2;
				r->data[3] = 10;
			} else if (ev.u.get_report.rtype == UHID_INPUT_REPORT) {
				r->size = size[r->data[0]];
				if (r->data[0] == 5)
					xyz[0] = 420;
				memcpy(r->data + 1, xyz, r->size - 1);
			} else {
				return 1;
			}
			break;
		case UHID_SET_REPORT:
			reply.type = UHID_SET_REPORT_REPLY;
			reply.u.set_report_reply.id = ev.u.set_report.id;
			break;
		default:
			continue;
		}
		send_event(fd, &reply);
	}
}
