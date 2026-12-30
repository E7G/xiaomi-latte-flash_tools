#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Build temporary guest-only variants of the existing emulated panel and reader."""
from pathlib import Path
import sys

vm = Path(sys.argv[1])


def substitute(src, old, new):
    if src.count(old) != 1:
        raise ValueError(f"expected one match for {old}")
    return src.replace(old, new)


s = (vm / "latte-mock.c").read_text()
s = substitute(s, "static int packet;", """static int packet;
static ushort frame_bytes = 10;
module_param(frame_bytes, ushort, 0600);""")
s = substitute(s, "put_unaligned_le16(10, buf);",
               "put_unaligned_le16(READ_ONCE(frame_bytes), buf);")
Path("fixture/latte-mock.c").write_text(s)

s = (vm / "reader.c").read_text()
s = substitute(s, "int fd, delta = 0;", "int fd, delta = 0, filtered = 0;")
s = substitute(s, "else if (argc != 2)", """else if (argc == 3 && !strcmp(argv[2], "filtered"))
		filtered = 1;
	else if (argc != 2)""")
s = substitute(s, "return frame(fd, 1, delta)", """if (filtered) {
		struct pollfd p = { .fd = fd, .events = POLLIN };
		int trigger = open("/sys/module/latte_mock/parameters/inject", O_WRONLY);
		if (trigger < 0 || write(trigger, "1", 1) != 1)
			return 5;
		close(trigger);
		if (poll(&p, 1, 350) != 0)
			return 6;
		puts("FTSC_FRAME=filtered");
		return 0;
	}
	return frame(fd, 1, delta)""")
Path("reader.c").write_text(s)

# Exercise the actual core's DMI guard, independently from the external
# driver's earlier refusal on near-match machines. Never ship this module.
s = (vm.parent / "module/latte-touch.c").read_text()
s = substitute(s, '''if (!dmi_match(DMI_SYS_VENDOR, "Xiaomi Inc") ||
	    !dmi_match(DMI_PRODUCT_NAME, "Mipad2") ||''',
               '''if (!dmi_match(DMI_BOARD_NAME, "LATTE-I2C-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-I2C-TEST") ||''')
Path("control/latte-touch.c").write_text(s)
