# ML1 单次控制台试验（非安装器）

只用于本项目记录的 **Mi Pad 2 原机 LPAT31**。不是通用 Arch/CachyOS 升级命令。
只想检查主线构建或准备独立槽时，在[上一步](README.md)结束即可。
不要在其他机器套用、修改摘要绕过检查或把云端重建的 LPAT31 写回平板。
本工具不修改默认项、内核和模块，不运行重启命令。**选择后下一次开机会进入 ML1；
若成功进入系统且返回检查通过，平板会自动再重启一次。**

## 1. 先验证，不选择

须有电脑端可用的恢复串口、现场恢复手段和持续供电。保存工作，停止相机、浏览器和 Waydroid，
不安排升级或 RTC 唤醒。除准备槽的依赖外需要 psmisc、procps-ng、可用的 systemd-debug-generator、
原有 USB 串口和防空闲服务。保持同一份 root 拥有、普通用户不可写的仓库及模板，直至撤销完成。
在本次 LPAT31 会话内确认独立槽已写完、四项直接读回通过，并在**电脑上**保留收据摘要和日志。
以下接续上一步的 Bash 变量，示例只对应运行 52643884653。不要从平板现有文件重新计算收据值来放行。

```bash
receipt=替换为上一步输出的ML1_STAGE_RECEIPT_SHA256
trial=(sudo python3 -I -B kernel/mainline/tablet/trial.py --boot "$boot" --receipt "$receipt")
payload=(--archive "$zip" --run 52643884653)
"${trial[@]}" --status
"${trial[@]}" --verify "${payload[@]}"
```

要求状态为 clean、四条 ML1_TRIAL_DIRECT_READBACK 和 ML1_CONSOLE_PREPARED_NOT_ARMED。
工具重建收据、比对所有独立槽文件，复核 LPAT31、启动菜单和 GRUB 环境块，检查供电、USB、占用和服务冲突。
状态查询可能在 /run/lock 新建互斥锁，不修改启动项或槽。

## 2. 单独选择一次

仅在准备好监看串口和处理故障时执行。此步**写入 ESP 和系统目录**，不执行重启。

```bash
"${trial[@]}" --arm-once "${payload[@]}"
"${trial[@]}" --status
```

先复核，再写入 /usr/local/libexec 下的检查程序和 /etc/systemd/system 下未启用的同名单元
（mipad2-ml1-console-return）。校验单元后在 custom.cfg 末尾追加实验项，最后写 grubenv 的 next_entry。
saved_entry 仍为 mipad2-7215-lpat31-once。只有明确得到 ML1_CONSOLE_ARMED_NO_REBOOT 和 armed，
再次确认恢复连接与现场条件后，才可单独执行一次正常重启。**断连或结果不明时先查状态，不重复选择或重启。**

ML1 请求 multi-user.target 而不是桌面。定时器自激活起 240 秒后，检查机器、完整命令行、签名强制、
分区挂载、软件包锁、已消费的 grubenv、菜单、收据和回退镜像。通过才由 systemd 请求正常重启。
这是用户空间定时器，不是硬件看门狗；内核硬挂、切根失败、检查失败或定时器未启动均可能需要人工恢复。

## 3. 核实结果与撤销

仅在 LPAT31 执行。想取消本次启动选择时用原来的 boot ID；回到 LPAT31 后用**当前**启动 ID，
保留原来的电脑端收据值和工具版本，重新定义 trial 数组：

```bash
uname -r
boot=$(cat /proc/sys/kernel/random/boot_id)
trial=(sudo python3 -I -B kernel/mainline/tablet/trial.py --boot "$boot" --receipt "$receipt")
"${trial[@]}" --status
```

| 状态 | 处理 |
| --- | --- |
| clean | 未选择且无返回文件。不要重复撤销。 |
| partial | 仅有匹配的返回文件，核实中断记录后撤销。 |
| menu-only | 菜单存在而单次项为空；可能已消费，也可能写入中断。先核对启动日志。 |
| armed | 下次启动仍选 ML1。仅原会话可直接取消；若已重启仍为 armed，停止并检查 GRUB。 |
| 报错或内容不匹配 | 停止，保留现场。不要强制清空环境块、覆盖文件或假定未选择。 |

确认是本次试验留下的可撤销状态后，使用 `"${trial[@]}" --withdraw`，再用 `"${trial[@]}" --status`
确认 clean。撤销顺序是清除尚未消费的单次选择、恢复原菜单、移除内容完全匹配的返回文件。
不删除独立槽。多文件更新不是一个原子事务；断电途中若留下临时文件、多重硬链接或异常内容，需手动核对。

用串口记录和 `journalctl --list-boots` 确认实际的 ML1 启动 ID；按该 ID 查看内核日志、
mipad2-ml1-console-return.service 的 ML1_CONSOLE_RETURN_VERIFIED 和正常关机记录。
再核实当前 LPAT31 的 USB、供电、启动文件与默认项。仅看到 LPAT31 或 menu-only 不算 ML1 成功；
控制台成功也不代表桌面、触摸、无线、电源管理和相机可用。
