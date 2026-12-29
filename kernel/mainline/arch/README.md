# ML1：为同一批内核和模块生成串口启动镜像

**仅准备和虚拟机验证，不是安装器。** 从可信的完整构建产物开始，无需已安装该内核，也不需要平板在线。
在 x86_64 Linux 的仓库根目录执行。输出必须是新目录，不要在系统启动目录内操作。

## 一条命令（推荐）

```bash
# art 指向 build.sh 最后一行给出的目录，或下载并解压的包内 package.*/artifacts
bash kernel/mainline/arch/container.sh "$art" "$PWD/ml1-verified"
```

需要 Docker、curl、SHA-256 工具和网络。只读挂载输入，使用仓库已有的 Arch base-devel 镜像摘要与 2026/12/02 软件源快照。
默认读取[固定 LPAT31 回退包](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)；
已有文件可设 `LPAT31_ARCHIVE=/绝对路径/mipad2-72-lpat31.tar.zst`。两种方式都验证归档散列。
不会连接硬件、写宿主机 GRUB、安装模块或选择启动项。

成功后看 `ml1-verified/slot/`：vmlinuz、initramfs-serial.img、镜像清单、构建日志和输入/输出散列。
**完整模块包仍在原 artifacts 目录**，不能仅复制两个启动文件。两批产物可能版本名相同但签名密钥不同。
容器还记录包版本及测试日志。只复核已有结果，不重新启动：

```bash
out=$PWD/ml1-verified
(cd "$art" && sha256sum -c "$out/slot/inputs.sha256")
(cd "$out/slot" && sha256sum -c SHA256SUMS && sha256sum -c ../no-udc/tested.sha256 && sha256sum -c ../rollback/tested.sha256)
cat "$out/no-udc/result" "$out/rollback/result.txt"
```

## 已有干净的 Arch 构建环境

只需生成镜像时，可在隔离的 Arch 环境内用 `bash kernel/mainline/arch/prepare.sh "$art" "$PWD/ml1-slot"`。
使用 mkinitcpio 42.2、systemd、mkinitcpio-busybox、kmod、openssl、zstd、tar、Python 3；
使用 `-r` 指向临时模块树，`-k` 指向实际 bzImage，关闭 post hooks 和硬件自动探测。请勿在含私有 hook、密钥或定制 /etc 配置的主机上生成要分享的镜像。
只接受本配方的 zstd 内核、内嵌 IKCONFIG 和签名证书；复验 37 个模块及其签名反例，再解包核对 systemd、串口服务、链接和实际嵌入的模块字节。这是配对检查，不替代下载来源验证。

- `test-boot.sh SLOT 新目录 no-udc`：QEMU/OVMF 模拟相同 DMI 但没有 UDC。串口等待有上限，不能卡住启动。
- `test-rollback.sh SLOT LPAT31归档 新目录`：GRUB 从同一张临时 GPT 磁盘的 Btrfs @ 读取真实 ML1 镜像和生成的 initramfs；
  通过 menu.py 生成候选项，把实体机控制台改成 VM 串口。检查 systemd 切换到 Btrfs 根、PID 1、强制签名状态，再次启动原 LPAT31 内核并验证 grubenv。
  LPAT31 使用测试 PID 1 和临时 initramfs，并非完整平板用户空间。两项 VM 都只用模拟 USB 磁盘，不覆盖真实 eMMC、GPIO 或 USB 连接。
- `test-handoff.sh /path/to/linux_latte/fix_file/packages/mipad2-usb-serial/mipad2-usb-serial`：
  需要 bubblewrap 和非特权用户命名空间。对照固定的 [785e54a 服务](https://github.com/E7G/linux_latte/tree/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/packages/mipad2-usb-serial)，在假 sysfs 验证 DMI、UDC 占用及接管不重绑，不访问宿主 USB。

## GitHub 构建

为避免只改验收工具时重复编译，PR 可以复用[已通过的完整构建](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52635459178)：
锁定仓库、工作流、提交、运行、产物摘要、build.sh 和完整内核输入清单。配方变化、产物过期或手动调度时从 kernel.org 重建。
不复用旧启动结论。下载本次检查通过的 `mipad2-7.4-ml1-lab`，解压后 `arch/slot` 与 `package.*/artifacts` 配套。
不要将本实验候选设为默认；平板上需另行完成 LPAT31 只读预检、独立槽读回、单次启动、实机驱动和回退验收。
