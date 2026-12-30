# ML1：为同一批内核和模块生成串口启动镜像

**仅准备和虚拟机验证，不是安装器。** 从可信的完整构建产物开始，无需已安装该内核，也不需要平板在线。
在 x86_64 Linux 的仓库根目录执行。输出必须是新目录，不要在系统启动目录内操作。

## 已有 GitHub 完整包：一条命令离线验收

下载 [已验证的 ML1 ZIP](https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml1-arch-lab-20261230/mipad2-7.4-ml1-lab.zip)，**不要解压重打包**。在本分支仓库根目录执行，使用普通用户、Python 3.11+、OpenSSL、zstd、kmod（测试环境 34.4，含内建模块别名支持）：

```bash
python3 -B kernel/mainline/arch/verify-lab.py mipad2-7.4-ml1-lab.zip
```

默认先核对上述 GitHub 原包的固定 SHA-256，再检查配方、内核、内嵌配置和证书、37 个签名模块、串口镜像与三个虚拟机试验的输入和回退记录。临时目录内运行 depmod 和 modprobe -R，核对 11 个历史 PCI 设备的预期驱动别名。不会加载模块、重新启动 VM、写入系统或访问平板。末行应为 `ML1_OFFLINE_PASS (not installed; no physical boot)`。它复核日志与产物的对应关系，不替代 CI 中实际启动和解包 initramfs 的测试。

Actions 归档有保留期限。使用同配方的新包时，先确认相应的仓库、提交和工作流运行成功，再传入 `--sha256 sha256:...`，值从可信的 GitHub Actions artifact 元数据 `digest` 取得，不能从待验证的文件本身计算并传入。早期不含 arch/ 的压缩包不支持此检查。仅对可信测试包运行 `python3 -B kernel/mainline/arch/test-lab.py 包路径` 可检查 9 个反例；这是开发测试，不验证发布者。

`pci-aliases.txt` 来源为 LPAT31 的设备/子系统 ID 与历史 R90 日志的完整 PCI class（含编程接口）。USB 设备控制器和主机控制器分别应解析为 dwc3_pci 和 xhci_pci。它检查的是驱动候选，不证明驱动绑定、固件加载或实际功能。Arch 镜像生成阶段也做同样检查。

## 从构建目录生成启动镜像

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
- `test-rollback.sh 固定ZIP LPAT31归档 新目录 --systemd`：[完整用户空间回退测试](../tablet/README.md)。
  额外在无网卡、无 USB 设备控制器的 QEMU 中进入 Arch 多用户目标，验证签名模块及定时重启，随后从同一磁盘启动 LPAT31。不是平板启动命令。
- `test-handoff.sh /path/to/linux_latte/fix_file/packages/mipad2-usb-serial/mipad2-usb-serial`：
  需要 bubblewrap 和非特权用户命名空间。对照固定的 [785e54a 服务](https://github.com/E7G/linux_latte/tree/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/packages/mipad2-usb-serial)，在假 sysfs 验证 DMI、UDC 占用及接管不重绑，不访问宿主 USB。

## GitHub 构建

为避免只改验收工具时重复编译，PR 可以复用[已通过的完整构建](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52635459178)：
锁定仓库、工作流、提交、运行、产物摘要、build.sh 和完整内核输入清单。配方变化、产物过期或手动调度时从 kernel.org 重建。
不复用旧启动结论。下载本次检查通过的 `mipad2-7.4-ml1-lab`，解压后 `arch/slot` 与 `package.*/artifacts` 配套。
不要将本实验候选设为默认；平板上需另行完成 LPAT31 只读预检、独立槽读回、单次启动、实机驱动和回退验收。
