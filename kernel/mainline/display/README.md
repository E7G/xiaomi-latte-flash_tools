# Cherryview 显示初始化：一个文件的候选补丁

这是 **Linux 7.4 源码补丁**，不是外置驱动。只针对 Mi Pad 2 的 DPIO B/C 供电域，
不包含 LP8556 背光、热限亮、DSI 恢复或其他整机适配。尚未验证实机亮屏、恢复或待机功耗。
不要覆盖 LPAT31，也不要把此补丁直接叠到 ML1/ML2 上。

## 免编译准备完整候选包

需要整机配置时，在 Linux 电脑的仓库根目录运行以下命令。它下载并校验
[MAP1 预览包](https://github.com/E7G/xiaomi-latte-flash_tools/releases/tag/mipad2-74-map1-display-lab-20261230)，
生成独立目录，不安装、不选择任何启动项。依赖、离线导入和原机限定条件见[控制台试验说明](TABLET.md)。

```bash
bash kernel/mainline/display/prepare.sh "$PWD/map1-review"
```

唯一接受的包来自 [Actions 52688720569](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52688720569)
（源码 835111a，artifact 18216114638），SHA-256
`910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9`。
它包括完整板级适配，不是上面那一个文件的补丁。不会与 ML1、ML2 混用模块、证书或启动槽。

## 为什么改映射

[原集成配方](../patches/02-display.patch)把所有 i915 特例的初始化提前，
再分别在获取和释放供电域时跳过 B/C 公共 PHY。这样域映射仍包含 INIT，
但实际引用操作不包含它，按映射累加的调试检查可能与实际引用数不一致。

[候选补丁](chv-init.patch)只改 intel_display_power_map.c：在构建每个设备自己的位图时，
对 Cherryview、PCI 8086:22b0 / 子系统 1d72:1502 且 DMI 精确等于 Xiaomi Inc / Mipad2
的设备，删去 dpio-common-bc 的 POWER_DOMAIN_INIT 位。没有改共享的静态表、普通
B/C 通道和 AUX 请求，也没有改其他机型的特例执行顺序、PUNIT 寄存器操作或引用函数。
此设计让正序获取、逆序释放、调试统计都使用同一张表。

仅在**全新**上游 7.4 源码树检查或使用此单项改动（不是完整内核安装步骤）：

```sh
p="$PWD/kernel/mainline/display/chv-init.patch"
cd /path/to/clean/linux-7.4
git apply --check "$p" && git apply "$p"
# 撤销时在同一源码树执行 git apply -R "$p"
```

## 可复现验证

在仓库根目录、非 root 的 Linux x86-64 下运行。工具和上游 tar 包哈希参见
[CI](../../../.github/workflows/mipad2-touch.yml)。传入新输出目录：

```sh
tarball="$PWD/linux-7.4.tar.xz"
d=kernel/mainline/display/vm
bash "$d/build-objects.sh" "$tarball" "$PWD/map-objects"
bash "$d/integrated.sh" "$tarball" "$PWD/map-integrated"
# 下面的源目录必须是未经补丁的另一份 7.4；已有同一份 VM 内核可复用。
bash kernel/mainline/touch/vm/test-kernel.sh "$PWD/linux-7.4" "$PWD/vm-kbuild"
bash "$d/test-vm.sh" "$PWD/linux-7.4" "$PWD/vm-kbuild" "$PWD/map-vm"
```

- 第一项编译 i915 和 Xe 两个使用同一文件的目标，检查入口符号；不表示 Xe 能驱动此平板。
- 第二项在隔离目录组合现有七组板级补丁，但保留六份原版 i915 文件。
  除新映射外，验证 71 份已锁定适配文件和六份上游文件的内容。编译九个相关目标，
  包括 DSI、背光与热限亮路径。只产生测试记录，不生成安装包。
- 第三项在隔离的 QEMU 中分别运行原版和修改后的**实际映射初始化代码**。
  三种 DMI 各检查九组模拟 PCI/平台对象，包括错误 PCI 字段、相近机型、Valleyview、
  Broxton、无显示和重复建表。逐位比较每个映射与声明的域列表，只有修正版在正确机型
  的两次建表可跳过 INIT。测试不读写真实 PCI、显示寄存器或电源硬件，不模拟显示输出。

## 完整实验内核 MAP1（独立于 ML1、ML2）

从仓库根目录使用普通用户、Docker、静态 BusyBox、Python 3、binutils、curl 及 GNU 工具：

```sh
JOBS=4 bash kernel/mainline/display/build.sh "$PWD/map1-result"
```

此命令从固定摘要的 Arch SDK 构建 `7.4.0-mipad2-map1`，保留 ML2 的 Rust Binder、
模块签名与版本校验。先验证 ML1/ML2 模板和映射补丁摘要，生成单独的 MAP1 配方；
修改版显示补丁仅替换原来处理 INIT 的六个文件，保留四个 DSI、背光及接口文件。
使用隔离的 QEMU 测试 Binder 收发、无 UDC 的切根，以及 Btrfs 上一次 MAP1 后返回 LPAT31。
[完整构建工作流](../../../.github/workflows/mipad2-display-map.yml)另外核对配方和板级源码清单摘要。
不同构建会生成各自的签名密钥，不混用内核、模块和证书。

产物目录中 `artifacts/` 是内核与模块，`vm/` 是虚拟机槽和日志，`Module.symvers`
记录本次符号版本。它们不是平板安装包。**不要用 ML1、ML2 的安装或启动脚本加载 MAP1**。
即使全套虚拟机测试通过，仍需在具备 USB 恢复通道的实机上单独验证。

### 离线核对 MAP1 归档

只认有独立可信 SHA-256 的 **MAP1** ZIP（例如对应 Actions 的 `mipad2-7.4-map1-display-lab`
artifact digest，不用下载后现算的散列作为来源证明）。需要 Python 3.11+、GNU 工具、
带 zstd 支持的 kmod、zstd 和 OpenSSL。不会加载包内模块或运行包内程序。

```sh
python3 -IB kernel/mainline/display/verify.py "$zip" --sha256 "$digest"
# 同样验证内容，另在临时目录中做 19 项错误输入测试
python3 -IB kernel/mainline/display/verify.py "$zip" --sha256 "$digest" --negative
```

主要检查：本次构建配方、内核内嵌配置与证书、模块签名及符号表、initramfs 串口服务和
内嵌模块、Binder 与切根日志、单次启动项消费和 LPAT31 回退记录。它检查归档中的既有证据，
不是重跑硬件测试。反例中的 zstd 提前结束报错是有意截断数据所致，以最终退出码和
`MAP1_NEGATIVE_PASS` 判断。

## 在 QEMU 里实际启动原包

在普通用户的 Arch x86-64 环境中准备 [VM 工具](../tablet/README.md)、GCC、静态 libc、
sfdisk、sgdisk 和约 3 GiB 空间。使用上面的准备目录和
[固定 LPAT31 归档](https://github.com/E7G/linux_latte/releases/download/mipad2-7.2.15-lpat31-cloud-fallback-20261209/mipad2-72-lpat31.tar.zst)：

```bash
python3 -IB kernel/mainline/display/test-systemd.py \
  map1-review/mipad2-7.4-map1-display-lab.zip mipad2-72-lpat31.tar.zst "$PWD/map1-systemd"
```

实测记录：通过 Btrfs、GRUB 和原始 initramfs 进入临时 Arch 多用户系统，检查 26 个驱动注册、
37 个签名模块加载、Binder 消息往返、错误参数和锁拒绝。虚拟机专用的 125 秒定时器触发正常
重启后，LPAT31 到达测试 PID 1，默认项和空 next_entry 与原始 GRUB 环境块逐字节一致。
这不验证真实外设绑定、亮屏、USB 恢复或平板上的 LPAT31 用户空间。

PR 的构建输入未变时，[工作流](../../../.github/workflows/mipad2-display-map.yml)
复核发布包、19 项反例和工具生成，不声称重新启动过虚拟机。手动派发仍完整构建。
