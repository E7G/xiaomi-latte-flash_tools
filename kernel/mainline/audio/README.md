# 小米平板 2：主线 7.4 的 RT5659 音频

## 已经能开机，先看哪里没接上

用普通用户在仓库根目录运行：

```sh
python3 -IB kernel/mainline/quick/check.py
```

- **未识别 RTK3 或 I²C 设备**：先确认系统固件模式与枚举，不要按 `:00` 或 `:01` 猜设备。
- **编解码器已绑定，没有声卡平台设备**：原版 7.4 的 Cherry Trail 匹配表没有这块板的 RT5659 项。
  仅装 UCM 不会创建声卡。已打过补丁的内核也可能是 SST 未探测、固件或资源问题。
- **有平台设备但没注册声卡**：检查 `cht-bsw-rt5659` 机器驱动和依赖；其存在本身不表示 ALSA 已注册。
- **已注册声卡**：先看下方 SST 固件及四个项目 UCM 文件的检查，再查会话音频路由。
  [历史双文件版](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/tests/mipad2-ucm-dual-kernel-validation.json)
  的两个摘要完整匹配时，不要求额外的功放配置；新旧文件并存时请先核对归属，不混装。
  不将 HDMI、USB 声卡或卡号当成板载声卡。检查只看 sysfs 和磁盘，不开 PCM、不写混音器，
  不代表当前会话加载了这些文件。其他发行版的 UCM 目录可能不同；[项目参考文件](../README.md)不会自动安装。

## 构建独立候选 AUD1（不是安装程序）

在 x86_64 Linux 构建机上，普通用户需具备 Docker、静态 BusyBox、binutils 和网络访问。
在仓库根目录指定**不存在**的输出目录：

```sh
bash kernel/mainline/audio/container.sh "$PWD/aud1-lab"
```

从固定 Arch 镜像和软件仓库快照编译 Linux 7.4，核验内核、模块和两次无盘 UEFI 启动，
再用固定版本的 linux_latte 做音频回归。仅导出 artifacts、results、Module.symvers 和环境记录。
不替换 LPAT31，不写系统分区，不生成平板试启动菜单。**尚未验证实机播放、录音、耳机、双功放或休眠。**

本机有[匹配的 Rust/LLVM 工具链](../binder/README.md)、iasl、静态 BusyBox、GCC、Btrfs 工具、QEMU 和 OVMF 时，
也可用 `bash kernel/mainline/audio/build.sh "$PWD/aud1-native"`。这一步只做内核和签名 VM；
源归档可用 TARBALL 指向本地 linux-7.4.tar.xz。原生工作目录包含本次模块签名私钥，不能整体分享。
单独做 ALSA 回归（需 libasound 开发包、pkgconf；省略 --local 则下载十个固定哈希文件）：

```sh
python3 -IB kernel/mainline/audio/regress.py "$PWD"/aud1-native/work/src-* "$PWD/aud1-alsa" \
    --local /path/to/linux_latte/fix_file
```

## 为什么保留独立版本

[MAP1](../display/README.md) 已包含单文件显示映射、Rust Binder、机器驱动和两颗 TFA9890 的板级支持。
它的旧表只要发现 10EC5659 就优先选择小米声卡。AUD1 保留这些功能，但以独立发行号
`7.4.0-mipad2-aud1` **只替换那一张匹配表**。不改 ML1/ML2/MAP1 的重建输入。
`scoped.patch` 作用于上游原文件，替代 05-audio.patch 的最后一段；单独应用不会提供机器驱动。
内核配置未启用该驱动时，不插入匹配项。原表其他具体编解码器优先。

Windows INF 与[小米 Android 机器驱动](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/tests/mipad2-72-rt5659-links.md)
用于确认身份，不把实例号当作硬件标识。实机 DSDT 的 RTK3 在 OSID=1 可见，UID=2。
BDID 为 9 或 10 时返回 WBUF，其他板型返回 SBUF。两者分别包含 0x1b 和 0x1b、0x37、0x34，
均在 I2C2，7 位寻址、400 kHz。这是固件资源顺序，不是实际声道测量。
匹配逻辑不改写 ACPI、I²C、GPIO、PLL、增益或功放固件。板级既有的 ACPI 覆盖逻辑与硬件行为不属于本次匹配表测试。

## GitHub 构建与复测

手动运行完整内核工作流总是从源码构建。PR 仅在构建配方、音频回归输入和签名测试均未改变时，
才尝试复用[首次通过的 AUD1 产物](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52716072662)。
先校验工作流、提交、归档摘要、配方及模块清单，再重新启动两台虚拟机。此时只上传
`mipad2-7.4-aud1-retest` 测试记录，不是新编译的内核，也不重新执行原包的 UCM 主机测试。
归档过期或找不到时从源码构建，来源或摘要不符时停止。可用
`bash kernel/mainline/audio/replay.sh --check` 离线检查本地输入是否与基准一致。

## 验证边界与本地记录

- `python3 -IB kernel/mainline/audio/test-recipe.py`：固定 MAP1 输入和 AUD1 输出，拒绝七种修改和覆盖。
- [共享无盘测试](../../../.github/workflows/mipad2-touch.yml) 在未打补丁的测试内核中装入实际选择函数，
  比较原版、旧表、新表禁用和新表启用。21 次启动共 84 次选择。新表仅在两种目标描述上选中 RT5659；
  隐藏、双设备、CID 冒充、错误机型、错误地址、其他编解码器优先级等都有反例。
  归一化报告 SHA-256：`cb45755aa80b61b6ff043d75b9ecb4303b96264d7c4b9f492d62f1acce804182`。
  可用 `python3 -IB kernel/mainline/audio/vm/compare-aml.py VM_RESULTS DSDT.aml`
  仅比对两组 33/99 字节 I²C 资源；不分发整份实机 DSDT。
- 另从上游归档验证原 7 组补丁中 76 个保留文件和新表，编译 8 个音频相关目标。完整 AUD1 基于 MAP1，
  实测 138 项配置、10 组主机测试、37 个签名模块、2551 项导入符号版本通过。
- [完整内核测试](../../../.github/workflows/mipad2-audio.yml) 中，每次加载 16 个真实签名模块，
  其中 12 个音频模块；另检查只读 Btrfs 和 Binder IPC 往返。模拟 LPEA **故意没有 DSP MMIO**。
  Mipad2 必须在申请资源前创建 cht-bsw-rt5659，然后报 Invalid SHIM base 并清理；
  Mipad20 必须在匹配阶段停止。旧 MAP1 在两者上都创建了该设备。此测试不要求也不声称声卡注册成功。
- 另测 128 个 PLL 选择用例、耳机事件/错误路径。真实 ALSA 解析器使用模拟控制：
  4 种完整布局通过，13 种不完整或未知布局在任何写入前拒绝，并检出左右声道和 DSP 配置篡改。
  这不是用耳机或扬声器听过的结论。
