# Mi Pad 2：在 LPAT31 旁准备 ML1（实验）

这里的 stage.py 只适用于已经有 LPAT31、Btrfs @ 和独立 ESP 的本项目实机布局。**不是刷机包，不会替换当前内核，不会向 ESP 写入菜单或选择下次启动，也不会重启。** 目前通过的是隔离测试，不是平板启动验收。

单次启动由[独立的控制台试验工具](CONSOLE.md)管理。它有写入 ESP 的操作，准备槽不会自动调用它。

### 使用哪个包

只接受以下 GitHub Actions **原始 ZIP**。二者内核与模块相同，串口镜像压缩字节不同。每次只选一行，不能交换文件。运行链接用于追溯；下载链接是同一 ZIP 的长期副本。重新编译或重新压缩后的文件不在此清单内。

| 运行 | 完整包 SHA-256 |
| --- | --- |
| [下载](https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml1-arch-lab-20261230/mipad2-7.4-ml1-lab-52643884653.zip) · [52643884653](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52643884653/artifacts/18197380081) | `9882e9a15bd2baa9526e7dac0d7ae2fb19b30c556c49bfe1fed3079296e19069` |
| [下载](https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml1-arch-lab-20261230/mipad2-7.4-ml1-lab.zip) · [52641390153](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52641390153/artifacts/18195223705) | `6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c` |

可先在电脑上做[离线验收](../arch/README.md)。新构建须重新完成来源、内核/模块配对、串口镜像内容、完整启动与回退验证，再更新该清单；不要用本地自报的摘要放行。

### 实机准备

使用经过核实、root 拥有、其余用户不可写的本仓库副本（例如 `/root/latte`）。以下相对路径从仓库根目录起算；脚本不从产物 ZIP 执行代码。需要 Arch x86_64、Python 3.11+、OpenSSL、kmod、zstd、util-linux、GRUB、btrfs-progs、systemd。保留原厂设备固件和现有恢复服务。要求外接供电、USB configured、电量至少 50%、无 RTC 定时或软件包事务、Secure Boot 已关闭、LPAT31 运行且是默认项、没有待启动项。根分区需在写入后仍有 512 MiB 以上可用空间，/run 和 /dev/shm 各需 192 MiB 以上可用。不要为测试降低现有保护。

1. **只读**：先执行 `sudo bash kernel/mainline/tools/preflight.sh`。只在返回成功且末行是 `ML1_READ_ONLY_PREFLIGHT=pass` 时，保存完整输出及本次 `ML1_PREFLIGHT_BOOT_ID`。先确认电脑端能访问平板恢复串口。
2. **写独立目录**：在同一次 LPAT31 启动内，使用上一步记录的 ID 和 ZIP 绝对路径。示例对应表中第一行。

```bash
boot=替换为刚才预检输出的启动ID
zip=/绝对路径/mipad2-7.4-ml1-lab-52643884653.zip
sudo python3 -I -B kernel/mainline/tablet/stage.py --stage-only --boot "$boot" --run 52643884653 "$zip"
```

工具与旧试验共用互斥锁。对私有副本检查 GitHub ZIP 摘要、虚拟机记录、内嵌配置、证书、37 个模块的签名及 11 个 PCI 别名；生成候选菜单并验证与现有 custom.cfg 合并后的语法。仅新建：

- `/var/lib/mipad2-kernel/7.4.0-mipad2-ml1/`：内核、串口 initramfs、配置、验签资料、菜单片段及 receipt.json。
- `/usr/lib/modules/7.4.0-mipad2-ml1/`：配套模块和在本机临时树生成的索引。

写后同步 Btrfs，通过只读 direct I/O loop 和 grub-fstest 对照 LPAT31 与 ML1 的四个启动文件；再逐文件检查权限、内容和 LPAT31 基线。保留输出中的四条 GRUB_DIRECT_READBACK、ML1_STAGE_RECEIPT_SHA256 和 ML1_STAGED_WITHOUT_ARMING。此时重启仍应进入 LPAT31。

3. **结果不明时不要重试写入**。普通错误会尝试仅撤销本次创建且 inode 未替换的条目。断电、强制结束或连接丢失时不能推定成功或撤销。若仍在同一次 LPAT31 启动且两个目录都存在，可执行：

```bash
sudo python3 -I -B kernel/mainline/tablet/stage.py --inspect --boot "$boot" --run 52643884653 "$zip"
```

检查模式只在私有 tmpfs 重建期望文件，读取已有锁并复核两个目录，不修改候选或启动文件。不依赖设备上的 receipt.json 单独判定成功；匹配时输出 ML1_FILES_MATCH。它不重新执行块设备直接读回，不证明写入流程全部完成。缺文件、摘要变化、锁被占用、已经重启或未保留直接读回记录时停止，先调查，不覆盖旧目录。下一步单次启动与实机验收需独立执行。

### 电脑上的隔离回归

使用 Arch 普通用户、bubblewrap、可用的非特权用户命名空间、支持 `--subvol` 的 mkfs.btrfs、GRUB、上述 Python 和验签依赖，以及[固定的 LPAT31 归档](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)：

```bash
bash kernel/mainline/tablet/test-stage.sh /path/to/mipad2-7.4-ml1-lab.zip /path/to/mipad2-72-lpat31.tar.zst
```

可用 ARCH_USR 指定独立 Arch SDK 的 usr 目录。测试使用真实内核、模块、压缩 Btrfs 镜像、GRUB 工具和临时文件系统；DMI、服务、USB、挂载信息、loop 操作及原有 initramfs 是模拟数据。GRUB 2.16 可能报告无法探测 tmpfs 的文件系统，此处仍要求环境块读写与比较成功。覆盖错误机型、低电量、符号链接、软件包事务、RTC、Secure Boot、冲突菜单、过期 boot ID、错误 ZIP、读回损坏、USB 中断、重复写入、缺模块及内核与本地收据同时变更。也检查外部收据、服务覆盖、前台应用、单次选择、重复选择、撤销、部分写入和已消费状态。只在隔离环境的临时副本替换实机基线，经核对原始脚本会拒绝该模拟布局。此测试不使用宿主块设备或真实平板。

### 在电脑上试跑完整的 ML1 → LPAT31 回退

在干净的 Arch x86_64 测试环境以普通用户执行，输出目录必须不存在。除了上节依赖，还需
base-devel、cpio、gzip、mtools、dosfstools、gptfdisk、edk2-ovmf、qemu-system-x86、
qemu-system-x86-firmware、systemd、dbus-broker、dbus 和 kbd。预留 3 GiB 临时空间。可设 ARCH_USR 指向最小 Arch
SDK 的 usr；键盘映射和 D-Bus 默认配置取自测试机的 /usr/share。
会在独立用户命名空间里用镜像自身的动态加载器检查依赖。若报 Incomplete Arch guest dependencies，
请使用版本配套的 SDK，不要靠宿主的 LD_LIBRARY_PATH 或替换库链接绕过。

```bash
bash kernel/mainline/arch/test-rollback.sh \
  /path/to/mipad2-7.4-ml1-lab.zip /path/to/mipad2-72-lpat31.tar.zst \
  "$PWD/ml1-systemd-result" --systemd
```

该模式只认上表两个 ZIP，先验证签名模块和归档内已有记录，再构造临时 UEFI、ESP 和 Btrfs @。
不接入网卡或外部 USB 设备。GRUB 消耗单次项后，原包串口镜像在没有 UDC 的情况下继续进入 Arch。
要求切根后 systemd 到达多用户目标，签名强制检查生效。具体检查：

- 从 /etc/modules-load.d 预载 atomisp_gmin_platform，再用 11 条 ACPI、I²C、PCI 和平台设备标识请求驱动。
  核对两颗相机、DW9761 对焦、RT5659、SST、蓝牙、Wi-Fi、PMIC 及其依赖。BCM4356 的 WCC 扩展由驱动按需请求，VM 单独加载。
- 通过 sysfs 检查 26 项驱动注册（含 15 项内建的触控、背光、eMMC、供电及 USB 等驱动）。
  不把 INT34D3 别名解析成另一个平台的驱动当作 Cherry Trail PMIC 成功。FTSC1000 通过板级代码创建 hid-over-i2c 客户端。
- 补载剩余模块，将 /proc/modules 内状态为 Live 的实际集合与原包签名清单逐一比对，共 37 项。
  日志若缺失、重复或乱序也不会通过。**注册不代表设备已绑定或固件已运行**。

标识参考 [Mi Pad 2 板载蓝牙和相机检查](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/tests/README.md)、
[Windows INF 和 Android 音频驱动](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/tests/mipad2-72-rt5659-links.md)
及 [7.2 实机日志摘要](../arch/pci-aliases.txt)。相机使用实机的 INT33BE、TOSB0001，而非其他兼容 ID。

在虚拟机内额外检查包管理锁、重复或冲突的启动参数及仿冒定时器名字均会被拒绝。
VM 与平板共用 console/ 下的返回检查和菜单生成逻辑。VM 单独替换虚拟化条件、挂载、串口、测试摘要和定时长度，
激活 105 秒后检查 ML1、DMI、启动参数、挂载、包管理锁、已消费的 grubenv、菜单与回退文件；检查成功才请求正常重启。**同一虚拟机**须自动回到 LPAT31 并由测试 PID 1
关机。检查输出目录的 result.txt、first.clean.log 和 first.env；不能只看 ML1 的启动标记。

vm/ 下的测试代码及生成的单元仅供模拟，不能安装到平板。此测试不是实机看门狗，不处理内核硬挂或切根失败；
没有验证真实 eMMC、USB 枚举、无线连接、桌面或 LPAT31 用户空间。普通三参数 CI 测试仍使用精简 PID 1。
