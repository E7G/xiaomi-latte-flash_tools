# 7.4 整机版：有 FTSC1000，却没有触摸输入

先在平板上运行 `python3 -IB kernel/mainline/quick/check.py`，无需 root。
**触屏已经正常时不要改。** 标准内核缺少设备时优先看[外置模块](../touch/README.md)。
这里仅针对已集成 Mi Pad 2 板级补丁的 7.4。TG2 是实验内核，不是安装包，未在平板启动。

## 区分「没设备」和「有设备但没绑定」

如果多次检查都在等依赖，查看：

```sh
p=/sys/bus/i2c/devices/i2c-FTSC1000
ls -ld "$p" "$p/driver"
cat "$p/waiting_for_supplier"
cat /sys/bus/acpi/devices/INT33FF:*/path /sys/bus/acpi/devices/INT33FF:*/uid
```

在虚拟机复现的是 `waiting_for_supplier=1` 且没有 driver 链接，不是实机诊断结论。
7.4 的软件节点会为引用创建依赖。旧版复位属性指向没有独立设备的 Cherryview 辅助节点，
可能导致客户端一直等待。原厂及历史实机 DSDT 中 GPO1 为 INT33FF、UID 2。
TG2 直接引用这个 ACPI 控制器，仍用 pin 20、低有效；不关闭 fw_devlink、不强制绑定。
旧配方和 7.2 不改。共享 GPO3:77 中断和 GPO1:20 复位的其他面板如果可见、
状态读取失败、0x4a/0x4b 有客户端或缺少复位控制器，就跳过触屏补建，不影响其他子设备。

## 从仓库根目录复现

x86_64 Linux，普通用户。只核验配方用第一条；构建并测试用第二条，需要 Docker、静态
BusyBox、binutils、网络和独立输出目录。保留 LPAT31 和已有回退，不自动安装或重启。

```bash
bash kernel/mainline/touchguard/build.sh check "$HOME/tg2-recipe"
JOBS=4 bash kernel/mainline/touchguard/build.sh container "$HOME/tg2-results"
```

- 基于原版 linux-7.4.tar.xz，从 [AUD1](../audio/README.md) 派生，先应用原七组补丁，
  再应用 08-shared-touch.patch。输出版本 `7.4.0-mipad2-tg2`。
  在已配齐相同工具链的本地也可用 `local` 代替 `container`，本地会保留工作目录和私钥，
  不要上传该目录。仅容器入口额外跑 UCM 回归并导出筛选后的产物。
- 完整包测试检查模块签名、篡改反例、ABI、Btrfs、Binder 和声卡选择；不模拟屏幕或音频输出。
- 独立的触屏测试使用原版精简 7.4 VM 和从补丁编译的板级模块，便于反复卸载；
  完整包中该驱动为内建。模拟控制器仅在隔离的 QEMU 中加载。两轮加载应均能读取
  HID 触摸按下、抬起和三个原始按键序列，释放设备后再试。另测旧版等待、可见
  ATML1000/FTSC0001、地址占用和无 UID 2。不是实机触摸、三键映射或音频验收。

```bash
# 在有静态 busybox、iasl、cpio、QEMU、OVMF 和内核构建工具的 Linux 上运行
bash kernel/mainline/gauge/enum/build.sh /path/to/linux-7.4.tar.xz "$HOME/tg2-pair"
bash kernel/mainline/touchguard/vm/test.sh "$HOME/tg2-pair" "$HOME/tg2-vm"
```

对照和修复共 8 次启动，归一化事件 `result.txt` 的 SHA-256 应为
`c07acabc2a7e2ce03ea1524d564b0b92841ef3d53e27b51288bcb0cb92bed37e`。

## 复用已验证的签名包

[原始 TG2 构建](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52737120210)
与本地构建使用相同的配方、补丁摘要；独立签名密钥及 pahole 环境不同，镜像不作逐字节相同的承诺。
仅 PR 且构建输入未变时，CI 校验原工作流、提交、运行次数和包摘要后才使用原包，
重新运行签名启动与[三键测试](../navkeys/README.md)，不复用日志。原包过期或手动触发时重新编译。
三键只验证 udev 映射，本配方不包含后续针对上游源码的 [exact](../quick/README.md) 可选补丁。

## TG2 的 Arch 串口镜像与回退试验

只在清洁的 x86_64 构建环境中运行，不在平板上生成镜像。完整试验只使用临时文件和
QEMU，无磁盘直通，不安装，不改主机 GRUB。输入应为上面的 TG2 完整构建，或按
`replay.sh` 的运行编号、原始 ZIP 摘要和包清单核实过的同一份构建。
在仓库根目录，使用普通用户、Docker、静态 BusyBox、curl：

```bash
bash kernel/mainline/touchguard/replay-vm.sh reused /path/to/verified-tg2 "$HOME/tg2-retest"
```

若已保存[原始 LPAT31 归档](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)，
可将 `LPAT31_ARCHIVE` 指向该 `mipad2-72-lpat31.tar.zst`；否则下载固定版本。两条路径均校验 SHA-256。
`arch-lab.py` 对照固定清单独立生成 TG2 脚本，不修改 ML1、ML2、MAP1 或原 TG2 配方。
CI 成功后，`mipad2-7.4-tg2-retest` 包含：

- `artifacts/` 和 `Module.symvers`：本次匹配的内核、配置、模块、证书与符号版本。
- `arch/slot/`：从该内核生成的 Arch 串口 initramfs 和输入输出摘要。校验内嵌配置与证书，
  检查签名与篡改反例、PCI 别名、串口服务和实际嵌入的两个模块。不要混用其他运行的镜像。
- `arch/no-udc/`：模拟相同 DMI 但没有 UDC，验证串口等待超时后仍能切换到 Btrfs 根。
- `arch/rollback/`：UEFI/GRUB 从临时 GPT 上的 Btrfs 子卷单次启动 TG2，随后从同一磁盘
  启动 LPAT31。对照实际读回的 `first.grubenv` 与 `second.grubenv`，要求默认项仍为 LPAT31、
  `next_entry` 为空。成功标记是 `arch/result.txt` 中的 `TG2_ARCH_VM_QUALIFIED=1`。

两次启动使用测试 PID 1；虚拟磁盘是 USB 存储，不是 eMMC。尚未验证完整 Arch 桌面、
实机 USB 串口、触摸或音频，**不得用其他版本的实机暂存或启动脚本加载此包**。
