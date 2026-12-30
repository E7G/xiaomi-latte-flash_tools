# 给上游 Linux 7.4 生成一个可撤销的补丁

先在已启动的平板上运行 `python3 -IB kernel/mainline/quick/check.py`。只缺触摸或背光时，
[外置模块](../README.md)不需要重编内核，优先走那条路。这里的工具面向需要重编的功能。

**输入**：一份干净的上游 linux-7.4 源码、一个不在源码树里的新输出目录、一到五个功能名。
需普通用户、Bash、Git、GNU coreutils 和 diffutils；选 discharge 还需要 Python 3、C 编译器和 UBSan。
只核对版本文件、板级驱动和相关源文件，不校验整个源码树。请先核对[原版归档摘要](../README.md)。
不要套在 LPAT31、整机候选、Arch 或 CachyOS 的下游源码上。

| 参数 | 何时选择 | 哪些情况不要选 |
|---|---|---|
| `frames` | [已能枚举但触摸报文长度异常](../touch/README.md)，日志确认 `i2c-FTSC1000` 丢包 | 没有日志证据、设备未绑定或缺 GPIO、IRQ；外置模块本身不含此改动 |
| `exact` | 多台设备共用内核时，仅让 `Xiaomi Inc`、`Mipad2` 精确匹配板级、PWM、背光、PMIC 和相机配置 | 固件 DMI 不同，或只想添加缺失的功能 |
| `bluetooth` | [检查](../bluetooth/README.md)提示固件隐藏 BCM2E9C，已核对 UART 和内核配置 | 已有板载 HCI，或只是缺少固件 |
| `anf1` | [确认](../gauge/enum/README.md)原版板级驱动注册电量计报 0x55 (-16) | 已有电池、固件隐藏 ANF1、缺少板级或 PWM 驱动 |
| `discharge` | [排查](../gauge/README.md)满电标志与实际放电重叠 | 仅想提高充电速度或补设备枚举 |

**例：同时缺蓝牙和电池，且证实上述地址冲突**。在本项目根目录运行。只缺其中一项就删掉另一项参数。

```bash
src=/path/to/linux-7.4
review="$PWD/latte-review"
bash kernel/mainline/quick/compose.sh "$src" "$review" bluetooth anf1
```

输出里只有一份补丁和三份校验清单。脚本会在临时副本验证应用、撤销和逐文件还原。
选项顺序无关，最多修改七个文件。没有 root 操作、内核安装或 GRUB 改动。
先查看 `latte-review/mipad2.patch`；要用于自己的构建，以下命令**会修改指定源码**。
须从目标内核树根目录应用，避免 git apply 在父仓库子目录中跳过路径。

```bash
(cd "$review" && sha256sum -c SHA256SUMS) &&
(cd "$src" && sha256sum -c "$review/before.sha256" &&
 git apply --check "$review/mipad2.patch" && git apply "$review/mipad2.patch" &&
 sha256sum -c "$review/after.sha256")
```

按自己的 Linux 发行版构建流程编译。**撤销源码改动**（不回退已经安装的内核）：

```bash
(cd "$review" && sha256sum -c SHA256SUMS) &&
(cd "$src" && sha256sum -c "$review/after.sha256" &&
 git apply -R --check "$review/mipad2.patch" && git apply -R "$review/mipad2.patch" &&
 sha256sum -c "$review/before.sha256")
```

## 验证范围

- [工具包说明](KIT.md)中的 `config` 只做离线检查。`bash kernel/mainline/quick/vm/test-arch.sh PKG_DIR NEW_DIR`
  使用和触屏试验相同的 Arch 内核及 headers 包、静态 BusyBox、kmod、mkinitcpio、OVMF 与 QEMU；
  可在固定容器中随 `bash kernel/mainline/touch/vm/arch-container.sh NEW_DIR --panel-gauge` 一起复现。
  两次无盘 UEFI 启动：由 80860F14 别名加载 sdhci-acpi，再由 mmc:block 加载 mmc_block。
  只移除 rpmb-core 的对照由检查器提前拒绝，来宾亦因缺 rpmb_dev_register 而失败。
  未连接 eMMC 硬件，不代表已读写真实介质。

- `bash kernel/mainline/quick/test-compose.sh "$src"`：31 种非空组合、参数反序、重复参数、未知参数、
  异常输出目录和更改过的源码。全选补丁 SHA-256：
  `623b3ada2ff9805a7e387b25c2fa07996d45ea19eb451b6419f2515fc4531ff6`。
- 本机测试把蓝牙和 ANF1 同时编入同一份 7.4 测试内核，ACPI 文件摘要为
  `7eb7bef0f8ec1125c21a73b9b26749da36521b941c5ab015de1779b93072c84e`。
  同一对原版/适配内核分别运行 10 组 UART 和 15 组电量计 UEFI 用例，后者包含加载单文件放电修复模块。
  两份报告均与单独测试一致。两类模拟设备分别启动，未测试并发使用、真实无线电或物理充电。
- 选用除 `frames` 外的四项时，另外用精简 UEFI 内核验证原版在近似厂商或型号上也会误建电池和按键灯；
  修改后，PWM2 即使可用也不再误建；固件隐藏 PWM2 时不会在近似机型上强行启用。
  真正匹配的模拟机型在电量计可见和隐藏两种情况下均能重复加载、卸载。
  不代表已验证 PMIC、相机或背光硬件。复现需先用 [ANF1](../gauge/enum/README.md)
  的 build.sh 生成内核对，再运行 `bash kernel/mainline/quick/test-exact.sh /path/to/linux-7.4.tar.xz "$PWD/anf1-kernels" "$PWD/exact-results"`。
