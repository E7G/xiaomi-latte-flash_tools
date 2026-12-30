# 小米平板 2：先用现有内核，按需补功能

这是给**已能开机**的 Linux 平板用的源码工具包，不是安装镜像。解压后进入 `mipad2-mainline-kit` 目录。
使用普通用户，不安装、不改引导。只有显式指定 `radio --download` 才会联网。不要删除原来的可启动内核。

### 1. 先检查

```bash
./mipad2
```

需要 Python 3.11+、Bash、GNU coreutils 和系统的 udev 工具；压缩固件检查还需要 zstd 或 xz。
检查覆盖 7.4 系列、Arch 7.3.11-arch1-2 和 LPAT31，各功能对版本的要求不同。
`PRESENT` / `BOUND` 表示已发现设备或绑定驱动；`SKIP` 表示不适用或信息不足；
`CANDIDATE` 仅表示值得尝试，**不是自动安装建议**。检查报告中的路径相对于 `kernel/mainline/`。

### 换内核前：检查 eMMC 启动路径

可在构建机离线运行。使用**目标内核完整的 .config**（不是 defconfig）。若只是检查当前系统，可用
`./mipad2 config /proc/config.gz`。以下针对平板使用 UEFI、initramfs、内置 eMMC 和 Btrfs 根分区的情况：

```bash
./mipad2 config /path/to/build/.config
# 若提示需要模块，继续检查目标 initramfs。示例版本要换成实际 kernelrelease：
./mipad2 config /path/to/build/.config 7.3.11-arch1-2 /path/to/initramfs-linux.img
```

第二条需 Arch 的 `lsinitcpio`（验证版本 42.2）。不要用正在运行的 `uname -r` 代替新内核版本。
`CONFIG_MMC_SDHCI_ACPI` 对应本机 80860F14 控制器。Arch 7.3.11-arch1-2 的 `mmc_block`
还依赖 `rpmb-core`，只检查 `sdhci` 不够。若漏项，先在构建环境用目标发行版工具补齐模块及依赖后重查，
保留现有可启动项。不要把虚拟机使用的精简镜像安装到平板上。

退出码 1 表示启动配置缺项、还需核对镜像或必需模块路径不唯一；2 表示输入或工具错误。
0 仅表示此范围内未发现缺项，**不保证能启动**。只列主归档路径，不查模块内容、依赖闭包、签名、
固件、根分区参数或用户空间。驱动功能提示不影响退出码，有些功能需要额外板级支持而非仅改配置。
例如原版 7.4 没有项目的 RT5659 机器驱动，仅开启编解码器无法补齐。

### 2. 缺触屏或屏幕背光？通常不用重编整颗内核

在原版 7.4.0 或 Arch 7.3.11-arch1-2 上，先准备与正在运行的内核完全匹配的 headers、编译工具和 kmod。
选一个不存在、路径不含空格或冒号的目录：

```bash
./mipad2 build "$HOME/mipad2-modules"
```

只构建适用的模块，没有候选时不建目录。只在读完[触屏](../touch/README.md)、
[背光](../backlight/README.md)的试用与撤销说明后，再决定是否单独加载。
已有 FTSC1000 却卡在等待依赖时，先看[绑定排查](../touchguard/README.md)，不要重复创建设备。
下边框按键和屏幕方向另见[三键](../navkeys/README.md)、[旋转](../sensors/README.md)。
[音频](../audio/README.md)只做诊断。包内不含固件、密钥或预编译内核。

### 3. Wi-Fi 或蓝牙缺文件？可以在另一台电脑准备

先用 `./mipad2` 确认缺的是哪一项。已有匹配文件时不用再复制。
Wi-Fi 主固件和 CLM 文件请使用发行版的 Broadcom 固件包，保留 `cypress` 目录和符号链接。
要单独核验板级 NVRAM 和蓝牙 0268，以下两条**任选其一**，输出目录必须不存在：

```bash
./mipad2 radio "$HOME/latte-radio" --download
./mipad2 radio "$HOME/latte-radio" --local /path/to/linux_latte/fix_file
```

下载版只取固定提交的两个文件。离线版只从指定目录读取。均核对大小与 SHA-256，
不覆盖系统目录。参见[固件选择和核验](../bluetooth/README.md)。

### 4. 确认必须改源码时，再选补丁

仅面向干净的 [linux-7.4.tar.xz](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz)，
SHA-256 `59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`。
解压后可在另一台 Linux 构建机操作。先看[选项、应用和撤销](../quick/README.md)。
例如，仅在确认固件隐藏板载蓝牙且资源匹配时：

```bash
./mipad2 patch /path/to/linux-7.4 "$HOME/latte-review" bluetooth
```

只输出可审阅的补丁及校验清单。`anf1` 处理特定电量计地址冲突，`discharge` 处理满电同时放电的显示，
`exact` 收紧多机共用内核时的板型匹配。`frames` 只适用于已注册的 FTSC1000 明确报告长度错误时；
没有这类日志就不要选，此选项本身不能创建设备。不要把这些补丁直接套在下游或已适配的源码上。

附带说明以解压目录为仓库根目录。虚拟机复现脚本、完整内核配方见
[项目 PR #62](https://github.com/E7G/xiaomi-latte-flash_tools/pull/62)。这是实验工具；模拟测试不代表实机已验证。
