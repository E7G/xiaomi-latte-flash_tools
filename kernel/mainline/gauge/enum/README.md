# 小米平板 2：原版内核没有电池时，先区分两条枚举路径

运行 `python3 -IB kernel/mainline/quick/check.py`，按电池一行判断。**电池已经出现就跳过本补丁**；
有电池但放电时仍显示满电是[另一个问题](../README.md)。

- 已有 `i2c-bq27520`：原版板级驱动已经创建设备。检查 `bq27xxx_battery_i2c` 和探测日志。
- 固件隐藏 ANF1：原版 `x86_android_tablets` 本来就会创建电量计。检查该模块、PWM2 和 I²C1，
  不要强行使 ACPI 节点可见。
- 只有未绑定的 `i2c-TXN27520:*`，位置为 `\_SB_.PCI0.I2C1.ANF1`：用普通用户查看内核日志（若可读）。
  仅有节点不等于发生冲突。若同时看到下面的报错，才考虑本实验。

```text
Failed to register i2c client bq27520 at 0x55 (-16)
```

## 仅适用于原版 Linux 7.4 的板级驱动

在原版 7.4 和 Arch 7.3.11-arch1-2 发行内核上都复现了冲突。**修复仅在 7.4 做过虚拟机验证**。
原版会在 I²C1 创建 0x55 的 bq27520，并设置 charger 关系。固件在 OSID 不为 1 时会先创建
同地址的 TXN27520，原版驱动无法绑定它，灯和电池的板级初始化也随之回退。
本补丁只跳过重复的 I²C 客户端注册，不改固件、GPIO、中断、充电参数或 ACPI 的可见状态。
不向硬件写寄存器来切换模式。

**不要应用到 LPAT31、ML1/ML2、MAP1、AUD1 或已使用 01-tablet.patch 的内核**：
它们依赖现有的 ACPI 客户端。本补丁依赖上游的 `CONFIG_X86_ANDROID_TABLETS`、
`CONFIG_BATTERY_BQ27XXX`、`CONFIG_BATTERY_BQ27XXX_I2C`、LPSS PWM 和 I²C 驱动正常工作。
它不能修复板级驱动未启用或探测顺序问题。

从仓库根目录运行（普通用户、Git、GNU coreutils）：

```sh
bash kernel/mainline/gauge/enum/prepare.sh /path/to/linux-7.4 "$PWD/anf1-review"
```

仅在新目录生成一个源文件，不改输入树。检查 ACPI 和原版板级驱动的四份源码及补丁摘要。
确认适用后，只需将生成的 `drivers/acpi/x86/utils.c` 放到**同一份干净的 7.4 源码副本**对应位置，
按发行版方式重新编译。若还要蓝牙补丁，请用[一键组合](../../quick/README.md)生成一份补丁，不能用新文件覆盖已有改动。

## 重现测试

使用 x86_64 Linux、内核构建工具、Git、Python 3、iasl、QEMU x86、OVMF、静态 BusyBox 和 cpio，
依赖见[工作流](../../../../.github/workflows/mipad2-touch.yml)。虚拟机专用配置、ACPI 表和模块都不能装到平板。

```sh
bash kernel/mainline/gauge/enum/build.sh /path/to/linux-7.4.tar.xz "$PWD/anf1-kernels"
bash kernel/mainline/gauge/enum/test.sh "$PWD/anf1-kernels" "$PWD/anf1-results"
```

- 两份实机固件记录（原厂和 7.2）中 ANF1 的 70 字节 I²C + GPIO 资源与模拟表逐字节一致。
  可用 `python3 -IB kernel/mainline/gauge/enum/resource.py DSDT.aml` 核对。测试没有复制整个 DSDT。
- 15 次 UEFI 启动。原版必须复现冲突；只有枚举补丁时两种模式都注册电池、触控键灯和 KTD2026 客户端，
  但仍报告 Full。再合用单文件放电补丁，100%、−836 mA 改报 Discharging。板级驱动每种成功场景
  都加载、卸载两次并确认清理。近似机型、厂商、路径、CID 冒充、地址、速率、总线、双资源和 CPU
  九组反例必须保留原来的 ACPI 客户端。
- 归一化报告 SHA-256：`ebb4d2a7655e73b579add63a25330a908aa6a73a3efe083cb00d576465a490ec`。
  QEMU 使用模拟 PWM、电量计和 I²C 控制器，不证明物理灯光、充放电、GPIO 中断或休眠效果。
