// SPDX-License-Identifier: GPL-2.0-only
/* Private, disposable VM only. Exercise the public binderfs and Binder APIs. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/android/binderfs.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { \
	fprintf(stderr, "Binder probe line %d: %s (errno=%d)\n", __LINE__, #x, errno); \
	_exit(1); \
} } while (0)

enum { WINDOW = 128 * 1024, CODE = 0x4d4c32 };

static int endpoint(const char *name)
{
	struct binder_version version = {};
	int fd = open(name, O_RDWR | O_CLOEXEC);

	CHECK(fd >= 0);
	CHECK(ioctl(fd, BINDER_VERSION, &version) == 0);
	CHECK(version.protocol_version == 8);
	return fd;
}

static void send_bytes(int fd, const void *data, size_t size)
{
	struct binder_write_read wr = {
		.write_size = size,
		.write_buffer = (uintptr_t)data,
	};

	CHECK(ioctl(fd, BINDER_WRITE_READ, &wr) == 0);
	CHECK(wr.write_consumed == size);
}

static void send_message(int fd, uint32_t command, const char *text)
{
	struct binder_transaction_data tx = {
		.code = CODE,
		.data_size = strlen(text) + 1,
		.data.ptr.buffer = (uintptr_t)text,
	};
	/* The wire format has no padding after the 32-bit command. */
	unsigned char msg[sizeof(command) + sizeof(tx)];

	memcpy(msg, &command, sizeof(command));
	memcpy(msg + sizeof(command), &tx, sizeof(tx));
	send_bytes(fd, msg, sizeof(msg));
}

static void receive(int fd, void *map, uint32_t expected, const char *text, pid_t sender)
{
	for (;;) {
		unsigned char buf[1024];
		struct binder_write_read wr = {
			.read_size = sizeof(buf),
			.read_buffer = (uintptr_t)buf,
		};

		CHECK(ioctl(fd, BINDER_WRITE_READ, &wr) == 0);
		CHECK(wr.read_consumed && wr.read_consumed <= sizeof(buf));
		for (size_t i = 0; i < wr.read_consumed;) {
			struct binder_transaction_data rx;
			uint32_t cmd;

			CHECK(i + sizeof(cmd) <= wr.read_consumed);
			memcpy(&cmd, buf + i, sizeof(cmd));
			i += sizeof(cmd);
			if (cmd == BR_NOOP || cmd == BR_TRANSACTION_COMPLETE || cmd == BR_SPAWN_LOOPER)
				continue;
			CHECK(cmd == expected && i + sizeof(rx) <= wr.read_consumed);
			memcpy(&rx, buf + i, sizeof(rx));
			if (expected == BR_TRANSACTION)
				CHECK(rx.code == CODE && rx.sender_pid == sender);
			CHECK(!rx.offsets_size && rx.data_size == strlen(text) + 1);
			CHECK(rx.data.ptr.buffer - (uintptr_t)map <= WINDOW - rx.data_size);
			CHECK(!memcmp((const void *)(uintptr_t)rx.data.ptr.buffer, text, rx.data_size));
			/* One transaction per process. Closing the endpoint releases the mapping. */
			return;
		}
	}
}

static void round_trip(void)
{
	int ready[2], status, fd, zero = 0;
	uint32_t enter = BC_ENTER_LOOPER;
	pid_t client;
	void *map;
	char token;

	CHECK(pipe(ready) == 0);
	client = fork();
	CHECK(client >= 0);
	alarm(15);
	fd = endpoint("anbox-binder");
	map = mmap(NULL, WINDOW, PROT_READ, MAP_PRIVATE, fd, 0);
	CHECK(map != MAP_FAILED);
	if (!client) {
		close(ready[1]);
		CHECK(read(ready[0], &token, 1) == 1 && token == 'R');
		send_message(fd, BC_TRANSACTION, "latte request");
		receive(fd, map, BR_REPLY, "latte reply", 0);
		_exit(0);
	}
	close(ready[0]);
	CHECK(ioctl(fd, BINDER_SET_CONTEXT_MGR, &zero) == 0);
	send_bytes(fd, &enter, sizeof(enter));
	CHECK(write(ready[1], "R", 1) == 1);
	receive(fd, map, BR_TRANSACTION, "latte request", client);
	send_message(fd, BC_REPLY, "latte reply");
	CHECK(waitpid(client, &status, 0) == client);
	CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0);
	CHECK(munmap(map, WINDOW) == 0);
	close(fd);
	alarm(0);
}

int main(void)
{
	const char *names[] = { "binder", "hwbinder", "vndbinder" };
	int ctl;

	CHECK(getppid() == 1 && access("/ml2-guest", F_OK) == 0);
	CHECK(mkdir("/binder", 0755) == 0);
	CHECK(mount("binder", "/binder", "binder", 0, NULL) == 0);
	CHECK(chdir("/binder") == 0);
	ctl = open("binder-control", O_RDWR | O_CLOEXEC);
	CHECK(ctl >= 0);
	for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i) {
		struct binderfs_device dev = {};
		struct stat st;

		close(endpoint(names[i]));
		snprintf(dev.name, sizeof(dev.name), "anbox-%s", names[i]);
		CHECK(ioctl(ctl, BINDER_CTL_ADD, &dev) == 0);
		CHECK(stat(dev.name, &st) == 0 && S_ISCHR(st.st_mode));
		CHECK(major(st.st_rdev) == dev.major && minor(st.st_rdev) == dev.minor);
		close(endpoint(dev.name));
		printf("ML2_BINDER_V8 %s %s\n", names[i], dev.name);
	}
	close(ctl);
	round_trip();
	CHECK(chdir("/") == 0);
	CHECK(umount("/binder") == 0);
	puts("ML2_BINDER_IPC_ROUNDTRIP_OK");
	return 0;
}
