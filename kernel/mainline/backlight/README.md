# 已亮屏但没有亮度控制：Mi Pad 2 BL02 临时模块

仅适用于能正常启动的原版 Linux 7.4.0 或 Arch 7.3.11-arch1-2，尚未验证实机。
不替换内核、改 ACPI、创建 I²C 客户端或安装开机服务。
**LPAT31、ML1、ML2、MAP1 已有相关驱动，不要叠加。**

## 从仓库根目录使用

先运行 `sh kernel/mainline/backlight/check.sh`，只查系统元数据，不读亮度寄存器。

- **BOUND (0)**：已绑定，保持原样。不能据此推断屏幕实际亮度。
- **SKIP (1)**：未识别到匹配的硬件、已有背光设备、固件模式或版本不匹配，不强行加载。
- **CANDIDATE (2)**：存在未绑定的 BL02。仅此时，准备好匹配运行内核的 headers、编译工具和 kmod，用普通用户编译：

```sh
bash kernel/mainline/backlight/build.sh "$PWD/bl-review"
```

在屏幕亮起、有人在场时，确认使用的是自己刚构建的模块，再临时试用：

```sh
sudo sh kernel/mainline/backlight/try.sh "$PWD/bl-review/latte-bl.ko"
```

检查桌面亮度条，小幅调节并观察屏幕。撤销用 `sudo rmmod latte_bl`。
试用不写模块目录、initramfs 或 GRUB，不配置自动加载。若系统要求模块签名，沿用系统签名流程。
试用期间不要休眠或切换显示模式。本模块不实现 i915 亮屏时序、VBT 之后重放、INT3406 热限亮或屏幕开关。
桌面进程可能主动设置新背光设备的亮度。外部写入后模块会拒绝覆盖不同的寄存器值，卸载也不会强制恢复。

## 为什么不直接打开隐藏的背光

两份实机 DSDT 的 SHA-256 均为
`fe557b8b9d4b71a0d9cd443cf8a6d95e42ff6d9fb155bb1c15e9e12a78a70536`。
BL01 和 BL02 的 HID、CID 都是 LP855600，共用 I2C2 上的 7 位地址 0x2c。
OSID=4 时 BL01 可见，OSID=1 时 BL02 可见，DD02._BCM 指向 BL02。
上游 7.4 的 lp855x ACPI 表只匹配 XMCC0001。不能单靠 :00/:01 的序号判断，也不应同时打开两个节点。

本模块要求 Airmont、精确 DMI、BL02 路径和 UID=2、正确适配器与地址、BL02 原始状态 15、BL01 状态 0，
并排除其他背光。历史 LPAT8 的 I²C 记录中 i915 先向 0x01 写 0x82，再写 0x83；
亮度 77 对应 0x00 的 0x4d。只接受已初始化到 0x83 且亮度非零的设备。探测不写寄存器。
亮度请求仅允许 1–255，不写控制、EEPROM 或 GPIO。在同一 I²C 段锁内核对控制和上次亮度再写 0x00；
卸载时仅在状态仍匹配时尝试恢复初值。无法保证外部控制器或固件在锁之外的行为。

## 复现（仅虚拟机）

与[触屏回归](../touch/README.md)共享未打补丁的 7.4 测试内核和固定 Arch SDK。
在 Linux x86_64 用普通用户运行，按触屏说明准备已校验的 linux-7.4 和静态 BusyBox、OVMF、QEMU、iasl 等工具。

```sh
bash kernel/mainline/touch/vm/test-kernel.sh "$PWD/linux-7.4" "$PWD/vm-kbuild"
bash kernel/mainline/backlight/vm/test-vm.sh "$PWD/vm-kbuild" "$PWD/panel-results"
bash kernel/mainline/touch/vm/arch-container.sh "$PWD/arch-results" --backlight
cmp panel-results/result.txt arch-results/panel/result.txt
```

已有固定 Arch 包和工具链可用 `bash kernel/mainline/backlight/vm/test-vm.sh --arch PACKAGES NEW_OUTPUT`。
每个内核 14 次无盘 UEFI 启动，使用合成 ACPI、模拟 I²C 和真实内核背光接口。
包括读写故障、固件变化、控制器解绑、错误机型/CPU/地址/UID/路径、Android 模式、隐藏节点、非目标控制值、
初始灭屏及原生 lp855x 已绑定的对照。再在同一台虚拟机里同时加载触屏和背光模块，在调亮和卸载背光恢复之后各核验一次不同坐标的触摸按下、松开。检查 44 行规范化结果及各自日志；模块哈希只标识本次编译。
测试不证明实机可见亮度、开机、温控或休眠正常。
