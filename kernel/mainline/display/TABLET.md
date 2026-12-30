# Mi Pad 2：在 LPAT31 旁试用 MAP1（控制台实验）

**仅适用于项目原机，尚未实机验收。** 不支持普通发行版分区、其他平板或其他 LPAT31 构建。
电脑上的准备命令不写平板。实机步骤只认运行 52688720569 的[原始 ZIP](https://github.com/E7G/xiaomi-latte-flash_tools/releases/tag/mipad2-74-map1-display-lab-20261230)，
不接受重新编译、重新压缩、ML1、ML2、旧串口镜像或自报摘要。不要用 ML1 或 ML2 的实机脚本。

## 电脑上：一条命令准备

在本分支仓库根目录使用普通用户和 Linux 原生文件系统。需 Python 3.11+、curl、GNU coreutils、
Bash、grep、zstd、OpenSSL 和能读取扩展模块版本的 kmod（测试为 Arch 34.4）。
预留 512 MiB 临时空间，结果目录必须不存在。

```bash
bash kernel/mainline/display/prepare.sh "$PWD/map1-review"
```

已下载时可追加原始 ZIP 的路径，全程离线。仅在验证成功后发布目录，应看到
`MAP1_READY_FOR_REVIEW`。目录含原始 ZIP、校验结果和 **kit/**；不含测试用的模拟设备和基线替换。
内核与模块不需要重新编译。不在 Windows 文件系统中直接执行实机步骤。

## 实机上：逐步验证，发现不一致即停止

先保存工作，关闭浏览器、Waydroid、相机等程序，确认电脑能监控恢复串口，现场可恢复且持续外接供电。
要求当前为 LPAT31、USB configured、电量 50–100%、无 RTC 唤醒或软件包事务、原有 Secure Boot
关闭、Btrfs @ 和独立 ESP 未变，启动项为空闲。原分区和启动文件不符时不要改摘要或清掉回退项。
还需 GRUB、btrfs-progs、util-linux、systemd、psmisc、procps-ng、原串口和防空闲服务。
根分区写入前需超过 576 MiB 可用，写入后仍须超过 512 MiB；/run 和 /dev/shm
分别需超过 192 和 256 MiB，/boot 至少有 4 MiB。不要使用自动重启脚本。

**1. 只读检查。** 通过可信渠道将准备目录放到平板新建的 /root/map1-review，确保全部文件及父目录
由 root 持有且其他用户不可写，不混入已有文件。在平板 root Bash 中逐行检查，每一步必须成功后再继续：

```bash
cd /root/map1-review
echo '641030d2a6d5c77fc39366b92204712d5e0058cd1af35d5eda1c8df8783d9431  kit/KIT.sha256' | sha256sum -c -
(cd kit && sha256sum --strict -c KIT.sha256)
zip="$PWD/mipad2-7.4-map1-display-lab.zip"
echo "910f8019ad499c1ae246bb2abcfff84d622d75388b6c14713da1d7865b94f1a9  $zip" | sha256sum -c -
bash kit/tools/preflight.sh
```

保存电脑端完整日志。末行须为 `MAP1_READ_ONLY_PREFLIGHT=pass`。此步骤不代表已核对所有写入条件。

**2. 只写新槽，不动 ESP。** 使用上一步记录的 boot ID，不能跨启动复用。

```bash
boot=替换为MAP1_PREFLIGHT_BOOT_ID
python3 -I -B kit/tablet/stage.py --boot "$boot" --run 52688720569 --stage-only "$zip"
```

要求四条 GRUB_DIRECT_READBACK、MAP1_STAGE_RECEIPT_SHA256 和 MAP1_STAGED_WITHOUT_ARMING。
**把收据摘要和日志保存在电脑上**。不要从平板现存文件重新计算摘要来放行。
若中断，不覆盖或重跑。仍在本次启动且两个新目录完整时，可将上行的 --stage-only 换为 --inspect
核对文件；它不证明直接读回、完整写入或启动成功。没有完整证据时不要继续。

**3. 单次项预演，不选择。** 仍在同一次 LPAT31 启动中：

```bash
receipt=替换为电脑端保存的MAP1_STAGE_RECEIPT_SHA256
trial=(python3 -I -B kit/tablet/trial.py --boot "$boot" --receipt "$receipt")
payload=(--archive "$zip" --run 52688720569)
"${trial[@]}" --status
"${trial[@]}" --verify "${payload[@]}"
```

状态须为 clean，预演须有四条 MAP1_TRIAL_DIRECT_READBACK 和 MAP1_CONSOLE_PREPARED_NOT_ARMED。

**4. 单独选择下一次启动。** 只在已准备好恢复时执行。写入独立返回服务、菜单和一次性 next_entry；
不改 saved_entry，不触发重启。

```bash
"${trial[@]}" --arm-once "${payload[@]}"
"${trial[@]}" --status
```

只有同时确认 MAP1_CONSOLE_ARMED_NO_REBOOT、armed 和恢复连接正常后，才单独执行一次正常重启。
MAP1 进入 multi-user.target，返回定时器自激活起 240 秒后复核机器、命令行、分区、收据、已消费的
环境块和 LPAT31 文件，全部匹配才请求普通重启。**它不是硬件看门狗**，内核挂死、切根失败或检查
失败时可能需要现场处理。若选择刚写完就发现断连且状态仍完整，工具会尝试撤销并输出
MAP1_ARM_FAILED_WITHDRAWN。断电、被强制停止或结果不明时先查状态，不重复选择或重启。

**5. 仅在 LPAT31 检查与撤销。** 保留同一工具包和原电脑端收据，回到 LPAT31 后要使用当前 boot ID。
状态查询可能在 /run/lock 新建锁。先确认内核和默认项，再查：

```bash
uname -r
grub-editenv /boot/grub/grubenv list
boot=$(cat /proc/sys/kernel/random/boot_id)
trial=(python3 -I -B kit/tablet/trial.py --boot "$boot" --receipt "$receipt")
"${trial[@]}" --status
```

clean 无需操作。partial 或 menu-only 可能是中断或已消费；先核对串口和 journalctl --list-boots。
armed 仅允许在原启动中取消。确认属于本次试验时执行 `"${trial[@]}" --withdraw`，再查 --status，
应为 clean。撤销不删除新槽。未知状态、外来文件或哈希不符时保留现场，不强行覆盖。
需要 MAP1 实际启动 ID、串口、该次日志中的 MAP1_CONSOLE_RETURN_VERIFIED、正常关机，以及 LPAT31
回归后的启动文件、USB 和电源检查才能判定实机试验结果。仅看到 LPAT31 不算成功。

## 维护者：隔离回归

普通用户执行。只传第一个参数时重建并核对两套工具和原包；传齐三个时还需要
[Arch 隔离回归依赖](../tablet/README.md)、[云端 LPAT31 原包](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)
和[固定 USB 服务脚本](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/packages/mipad2-usb-serial/mipad2-usb-serial)。

```bash
bash kernel/mainline/display/test-tablet-kit.sh "$MAP1_ZIP" "$LPAT31_ARCHIVE" "$SERIAL_HELPER"
```

bubblewrap 隔离的设备、服务和磁盘边界为模拟环境；使用真实 GRUB 工具、Btrfs 临时镜像及原包。
测试检查选择前后断线、读回错误、外来内容、错误板型、错误包、低电量、锁、撤销和恢复。
带 --with-tests 的目录只供隔离测试，绝不能传到平板。实际启动回放见 [Arch systemd VM](README.md)。
