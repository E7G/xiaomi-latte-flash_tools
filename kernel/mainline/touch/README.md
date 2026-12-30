# 已启动原版 Linux 7.4 或 Arch 7.3.11-arch1-2，但没有内置触屏？

这是**可卸载的外置板级模块**，只补充被固件隐藏的 FTSC1000。沿用发行版内核的
I²C-HID、hid-multitouch 和 evdev，不需要重编整套内核。已在未打补丁的 7.4.0 测试内核和 Arch 7.3.11-arch1-2 的虚拟机验证，
尚未在平板的原版 7.4 上确认。它不解决开机、显示、音频或电源管理。
**不要在 LPAT31、ML1、ML2 或已有同类补丁的内核上加载。**

触屏可用后，如果下边框三键发出 Meta+S、Ctrl+Esc 和退格，见[三键映射](../navkeys/README.md)。
它使用 systemd 自带键表，不需要再编译驱动。

## 操作

从仓库根目录运行，先只读检查（不扫描 I²C 地址、不加载模块）：

```sh
sh kernel/mainline/touch/check.sh
```

- `PRESENT`（退出码 0）：已找到唯一的直触多点输入节点，不重复加载。它只验证能力，
  不代表面板实际产生了输入。用 `sudo evtest /dev/input/eventN`（替换为输出节点）
  检查点击、移动、松手和双指，注意不要选择同一控制器的键盘节点。
- `SKIP`（1）：停止，核对硬件、ACPI、现有驱动或资源冲突；不要强制绑定。
  如提示 `shared touchscreen GPIOs`，说明固件还启用了另一种触控描述，不能只凭 0x38 空闲就试用。
- `CANDIDATE`（2）：可尝试下列步骤。只在已有备用输入、能回退的测试环境中操作；
  内核模块还会独立检查设备和 IRQ，不会强制改写冲突的触发方式。

使用与运行内核**完全对应**的头文件、编译工具链和 kmod（Arch 的 linux 对应
linux-headers；使用其他内核包时不要混用头文件）。需要 CONFIG_MODULE_UNLOAD、
ACPI、DMI、GPIOLIB、Cherryview GPIO、DesignWare I²C、I2C_HID_OF、HID_MULTITOUCH
和 INPUT_EVDEV。没有前述支持的内核不能靠该模块单独补齐。模块签名策略仍然有效。

```sh
# 普通用户，输出到新目录；只编译 module/ 下的一个模块
bash kernel/mainline/touch/build.sh "$PWD/latte-touch-build"

# 可选：仅本次启动试用，需信任本地源码和构建结果
sudo sh kernel/mainline/touch/try.sh "$PWD/latte-touch-build/latte-touch.ko"
```

试用脚本复查型号、设备、模块版本，必要时加载内核自带的驱动，再注册 I²C 客户端。
8 次轮询仍未找到直触节点则尝试卸载该外置模块。成功后仍需用 evtest 验证。
撤销：`sudo rmmod latte_touch`，或重启。不修改 GRUB、initramfs、模块目录和开机配置；
不会卸载可能由其他设备共享的内核自带驱动。升级后需用新头文件重新构建到新目录。

## 依据和限制

- Windows INF 中的 [FTSC1000 标识和 7.2 回退条件](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/tests/mipad2-72-i2c-fallback.md)
  对应 [板级资源](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/drivers/platform/x86/x86-android-tablets/other.c#L998-L1015)。
  仅匹配 Xiaomi Inc / Mipad2、I2C6 直属的单个 FTSC1000、_STA=0、地址 0x38。
  使用 INT33FF:03 引脚 77（低电平中断）、INT33FF:01 引脚 20（低有效复位），
  解除复位后延时 120 ms。不改固件变量、不替换 ACPI 表、不硬编码 Linux 总线号。
- 实机 DSDT（SHA-256 `fe557b8b9d4b71a0d9cd443cf8a6d95e42ff6d9fb155bb1c15e9e12a78a70536`）
  在 OSID=1 时按 TPID 区分 TCSD（0，FTSC1000，0x38）和 TCSE（1，ATML1000，0x4b）。
  OSID=4 的 TCS0（ATML1000，0x4a）、TCSC（FTSC0001，0x38）也使用同一对 GPIO。
  因此，只读检查和模块都排除 I²C6 上非零状态的这些备选设备；模块还会在申请 GPIO 前检查三个地址的实际客户端。
  这是防止误接管的保护，不说明实机装有 Atmel 面板。只影响外置模块，未改变任何整机内核。
- 不含 [ML1/ML2 的 BAD_INPUT_SIZE 修正](../patches/01-tablet.patch)。
  若能枚举却无触摸事件，保留 `journalctl -k -b` 中的 I²C-HID 报告长度、复位和 IRQ 信息，
  卸载并回退，不视作适配成功。模拟设备发送的是合法报文，不代表实际面板的时序或固件。

## 已枚举但触摸无事件：先检查日志，再决定是否重编

若普通用户可读内核日志，运行：

```sh
journalctl -k -b --no-pager | grep -F 'i2c-FTSC1000:' | grep -F 'incomplete report ('
```

只有本机的 `i2c-FTSC1000`、HID `0018:2808:509C` 已绑定，触摸时反复出现上述**长度异常**，
才考虑 `frames`。必须已确认是报文内的长度字段异常，不是总线短读、复位、供电或 IRQ 故障。
不匹配时保持原样。日志权限不足、无设备或只有能枚举的证据均不足以建议使用。

```bash
bash kernel/mainline/quick/compose.sh /path/to/linux-7.4 "$HOME/ftsc-review" frames
```

按[补丁说明](../quick/README.md)审核、应用或撤销。它只改上游 7.4 的 I²C-HID 核心，
不替你启用面板或加载驱动。只对 DMI 精确一致、地址 `0x38`、设备名 `i2c-FTSC1000`
和上述 VID/PID 同时匹配的设备启用已有 `BAD_INPUT_SIZE` 行为。该行为仅在总线成功返回预期字节数、
长度字段非零但小于 2 或超过接收长度时，按实际接收长度处理；不会补齐短读或改变零长度复位。
不适用于集成内核或 `i2c-FTSC1000:00`。虚拟机验证的是模拟报文，不是这台平板需要此选项的证据。

## 本地复现

**可选的报文长度回归**：先用下方步骤生成原版测试内核。再运行
`bash kernel/mainline/touch/frames/build-test.sh /path/to/linux-7.4.tar.xz /path/to/stock-build "$PWD/frames-results"`。
同一套模块、UEFI、输入读取器及 10 字节模拟报文，原版对长度字段 11 和 1 均报告错误且没有对应触摸事件；
适配版在目标机型上可读到按下、坐标和抬起，正常报文继续通过。
两个近似机型上，原外置模块先拒绝加载；随后用只允许 QEMU 测试板加载的对照模块验证核心仍拒绝异常报文。
仅在临时目录构建该对照模块，不放进工具包。


使用 Linux x86-64 非 root 用户，工具和 tar 包 SHA-256 见
[工作流](../../../.github/workflows/mipad2-touch.yml)。传入全新解压、未经补丁的 7.4 和两个新目录：

```sh
bash kernel/mainline/touch/vm/test-kernel.sh "$PWD/linux-7.4" "$PWD/touch-vm-kbuild"
bash kernel/mainline/touch/vm/test-vm.sh "$PWD/touch-vm-kbuild" "$PWD/touch-results"
```

仅用于无磁盘 QEMU，**不要安装测试内核或模拟模块**。每个内核 13 个场景涵盖：
隐藏设备上两次按下/松开、重复试用、卸载重载和控制器解绑；地址占用、可见设备、
非零异常状态、缺失节点、错误父节点、错误机型、中断冲突；缺失复位 GPIO 时自动撤销。
另测已枚举的 TCSE、仅有可见 ACPI 节点的 TCSC、0x4a 和 0x4b 已被其他客户端占用。
四个场景都要验证只读检查拒绝、直接加载返回 ENODEV、GPIO 请求和 I²C 传输均为零。
TCSE 和 TCSD 的 I²C、IRQ、复位资源各 103 字节与原厂表一致，可用
`python3 -IB kernel/mainline/touch/vm/resources.py DSDT.aml` 核对。虚拟表不模拟备选面板的 HID 描述符或完整固件。
负例同时检查模拟总线传输为零。核对 result.txt、各场景日志和 test.config；
SHA256SUMS 记录该次测试二进制身份，不要求不同工具链生成相同二进制。

### Arch 发行版对照

另用原版 Arch Linux **7.3.11-arch1-2** 的 vmlinuz 和对应头文件、压缩模块跑同一套测试。
与 7.4 测试内核内置驱动不同，先确认 hid_multitouch、i2c_hid_of 不在内存中，
再由试用脚本通过 kmod 加载 Arch 提供的 .ko.zst，并确认加载后的设备和事件。
这不表示其他 7.3 版本、CachyOS 内核或要求强制签名的环境已通过。

```sh
# Docker + 静态 busybox；自动使用固定 SDK、Arch 归档包和哈希，不安装到主机
bash kernel/mainline/touch/vm/arch-container.sh "$PWD/touch-arch"
cmp touch-results/result.txt touch-arch/result.txt
```

也可以在 Arch 的完整工具链环境下运行
`bash kernel/mainline/touch/vm/test-vm.sh --arch PACKAGES NEW_OUTPUT`，
PACKAGES 目录需含 [内核](https://archive.archlinux.org/packages/l/linux/linux-7.3.11.arch1-2-x86_64.pkg.tar.zst)
及[头文件](https://archive.archlinux.org/packages/l/linux-headers/linux-headers-7.3.11.arch1-2-x86_64.pkg.tar.zst)。
[包哈希](vm/arch.sh)来自经 Arch 密钥验证的包，签名指纹为
`05C7775A9E8B977407FE08E69D4C5AA15426DA0A`。虚拟机内的两个外置测试模块本身没有发行版签名。
