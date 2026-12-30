# Mi Pad 2：在 LPAT31 旁准备 ML1（实验）

这里的命令只适用于已经有 LPAT31、Btrfs @ 和独立 ESP 的本项目实机布局。**不是刷机包，不会替换当前内核，不会向 ESP 写入菜单或选择下次启动，也不会重启。** 目前通过的是隔离测试，不是平板启动验收。

### 使用哪个包

只接受以下 GitHub Actions **原始 ZIP**。二者内核与模块相同，串口镜像压缩字节不同。每次只选一行，不能交换文件。重新编译或重新压缩后的文件不在此清单内。

| 运行 | 完整包 SHA-256 |
| --- | --- |
| [52643884653](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52643884653/artifacts/18197380081) | `9882e9a15bd2baa9526e7dac0d7ae2fb19b30c556c49bfe1fed3079296e19069` |
| [52641390153](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52641390153/artifacts/18195223705) | `6439dbaae1dbb45adafbd12a2da49e97fe01ccdcf4d13d9abdeb8524c297a64c` |

可先在电脑上做[离线验收](../arch/README.md)。新构建须重新完成来源、内核/模块配对、串口镜像内容、完整启动与回退验证，再更新该清单；不要用本地自报的摘要放行。

### 实机准备

使用经过核实、root 拥有、其余用户不可写的本仓库副本（例如 `/root/latte`）。以下相对路径从仓库根目录起算；脚本不从产物 ZIP 执行代码。需要 Arch x86_64、Python 3.11+、OpenSSL、kmod、zstd、util-linux、GRUB、btrfs-progs、systemd。保留原厂设备固件和现有恢复服务。要求外接供电、USB configured、电量至少 50%、无 RTC 定时或软件包事务、Secure Boot 已关闭、LPAT31 运行且是默认项、没有待启动项。根分区需在写入后仍有 512 MiB 以上可用空间，/run 和 /dev/shm 各需 192 MiB 以上可用。不要为测试降低现有保护。

1. **只读**：先执行 `sudo bash kernel/mainline/tools/preflight.sh`。只在返回成功且末行是 `ML1_READ_ONLY_PREFLIGHT=pass` 时，保存完整输出及本次 `ML1_PREFLIGHT_BOOT_ID`。先确认电脑端能访问平板恢复串口。
2. **写独立目录**：在同一次 LPAT31 启动内，使用上一步记录的 ID 和 ZIP 绝对路径。示例对应表中第一行。

```bash
boot=替换为刚才预检输出的启动ID
zip=/绝对路径/mipad2-7.4-ml1-lab.zip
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

可用 ARCH_USR 指定独立 Arch SDK 的 usr 目录。测试使用真实内核、模块、压缩 Btrfs 镜像、GRUB 工具和临时文件系统；DMI、服务、USB、挂载信息、loop 操作及原有 initramfs 是模拟数据。GRUB 2.16 可能报告无法探测 tmpfs 的文件系统，此处仍要求环境块读写与比较成功。覆盖错误机型、低电量、符号链接、软件包事务、RTC、Secure Boot、冲突菜单、过期 boot ID、错误 ZIP、读回损坏、USB 中断、重复写入、缺模块及内核与本地收据同时变更。此测试不使用宿主块设备或真实平板。
