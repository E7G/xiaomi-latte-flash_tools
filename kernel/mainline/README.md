# 小米平板 2：从标准 Linux 7.4 构建 ML1

**实验版，不是刷机包。** 从 [kernel.org 的 linux-7.4.tar.xz](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz) 开始，
自动套用 7 组设备补丁和一份精简配置，不用克隆定制 Linux 树或安装 CachyOS。
这不是“原版内核零补丁支持”，也不代表补丁已进入上游。仅适用于这里锁定的 7.4，不自动追踪新版。

**整机版触屏排查**：如果 ML1、ML2、MAP1 或 AUD1 上已有 `i2c-FTSC1000`，却一直在等依赖，
先不要加外置模块。见 [TG2 的复现和修复](touchguard/README.md)。这是 7.4 实验分支，不替换 LPAT31。

## 不想克隆仓库？用[主线小工具包](quick/KIT.md)

[v2 固定下载](https://github.com/E7G/xiaomi-latte-flash_tools/releases/tag/mipad2-mainline-kit-v2-20261230)
提供 `mipad2-mainline-kit.tar.gz` 与同名 `.sha256`，支持只读检查、模块编译、无线文件准备及选配补丁。
**本分支新增的 `config` 启动检查和电池净流向提示不在 v2 中**。可从包含这些改动且成功的
[触屏与显示工作流](https://github.com/E7G/xiaomi-latte-flash_tools/actions/workflows/mipad2-touch.yml)
的 `mipad2-mainline-kit` 产物中解出两个文件，或从源码重建。核对来源后，普通用户在 Linux 上运行：

```sh
sha256sum -c mipad2-mainline-kit.tar.gz.sha256 &&
tar -xzf mipad2-mainline-kit.tar.gz &&
cd mipad2-mainline-kit &&
./mipad2
```

默认只读。需要时再运行 `./mipad2 build "$HOME/mipad2-modules"`，或在另一台 Linux 上用
`./mipad2 patch` 生成可撤销的单项或组合补丁。没有安装、刷写或自动重启命令。
从本仓库重建：`python3 -IB kernel/mainline/quick/kit.py "$HOME/new-kit"`，要求新输出目录。
使用固定文件清单，归档不含固件、内核镜像、测试捕获或签名密钥。不同压缩库的输出可能不同；
核对解压后 `SHA256SUMS` 可比较实际内容。

**准备换内核？** 先用 `bash kernel/mainline/quick/mipad2 config /path/to/build/.config`
[检查目标配置及 initramfs](quick/KIT.md)，不需要重启平板。缺 eMMC 驱动时，应先解决存储依赖，
不用急着补触屏或无线功能。

## 平板已能开机？先用一条命令检查

在平板上进入本分支仓库根目录，用普通用户运行（无需 sudo、联网或重启）：

```sh
python3 -IB kernel/mainline/quick/check.py
```

支持 7.4、Arch 7.3.11-arch1-2 和 LPAT31。按当前内核调用相应的触屏、方向、三键、屏幕背光和蓝牙只读检查，
并检查电池、板载 Wi-Fi、音频设备、固件及 ALSA UCM 文件。只打印建议，不加载模块、安装文件或改启动项。需要 Python 3.11+、
系统自带的 udev 工具，以及读取压缩固件时所需的 zstd 或 xz。子检查的退出码见各自说明。
CANDIDATE 仅表示值得进一步检查；固件匹配不证明本次已加载。**这条命令不会替你安装内核**。

**只想补触屏或屏幕背光？** 在已能开机的原版 7.4.0 或 Arch 7.3.11-arch1-2 上，准备匹配当前内核的
headers、编译工具和 kmod 后，可用一条命令自动挑选并编译需要的外置模块：

```sh
bash kernel/mainline/quick/build.sh "$PWD/mipad2-modules"
```

用普通用户运行，输出目录必须是新路径且不含空格或冒号。只有检查为 CANDIDATE 的模块才会构建。
不会自动加载、安装或改引导；完成后按需逐条试用打印出的命令，撤销见[触屏](touch/README.md)和[背光](backlight/README.md)。
不要在已有整机补丁的内核上重复叠加。

**触屏已能用，但下边框三键发出快捷键？** 先运行 `sh kernel/mainline/navkeys/navkeys.sh check`。
若返回 `Eligible`，可按[三键说明](navkeys/README.md)安装一条 udev 规则，无需重新编译内核。

## 在原版 Linux 7.4 上选配蓝牙、电池和机型匹配

只想改少数功能，不用套整套平板内核。先按上面的检查结果选参数，用普通用户在构建机运行：
例如，蓝牙被隐藏、已有电池但拔电仍显示满电，只选这两项。

```bash
bash kernel/mainline/quick/compose.sh /path/to/linux-7.4 "$PWD/latte-review" bluetooth discharge
```

- `bluetooth`：固件隐藏的 [BCM2E9C](bluetooth/README.md)，不是修复蓝牙配对。
- `anf1`：**仅在没有电池且确认 [0x55 地址冲突](gauge/enum/README.md) 时选**。已有电池就跳过。
- `discharge`：[满电状态误报](gauge/README.md)，不改变充电策略。
- `frames`：只在 [FTSC1000 已枚举但出现报文长度错误](touch/README.md)时考虑，不是启用触屏的必选项。
- `exact`：让共享内核只在精确匹配小米平板 2 时套用五处硬件配置，不会添加驱动。

可任选一到五项。生成单份可撤销的 `mipad2.patch` 和前后校验清单，不会改源码、编译内核或安装。
需要干净的上游 7.4 源码；不能用在 LPAT31、整机补丁树或发行版内核上。
[应用、撤销与验证范围](quick/README.md)。

## 按缺少的功能选择

**原版 7.4 或 Arch 7.3.11-arch1-2 已能启动，但没有触屏？** 先运行 `sh kernel/mainline/touch/check.sh` 只读检查。
如果固件隐藏了 FTSC1000，可[只编译一个可卸载的外置模块](touch/README.md)。尚待实机验证。

**已亮屏但没有亮度滑块？** 运行 `sh kernel/mainline/backlight/check.sh`。如果原版内核已枚举 BL02 但没有驱动，
可[只编译一个临时背光模块](backlight/README.md)，不需要改 ACPI 或重编内核。尚待实机验证。

**完全没有电池？** 先看一键检查，再按[枚举冲突指南](gauge/enum/README.md)区分固件隐藏、驱动未绑定和地址冲突。已有电池请跳过。

**拔电后一直显示满电？** 先看一键检查的“电池”一行。已有电量计的原版内核可[只改一处放电判断](gauge/README.md)，不改充电参数。

**只有 HDMI 或找不到板载声卡？** 先看一键检查的“板载音频”一行，再看[RT5659 分步诊断与 AUD1 独立构建](audio/README.md)。只装 UCM 不能补齐内核缺失的声卡驱动。

**Wi-Fi 或蓝牙缺文件？** 先确认发行版的 Broadcom 固件包是否完整，尤其不要漏掉 `cypress` 链接目标。
需要单独准备板级 NVRAM 和蓝牙固件，可在能联网的 Linux 电脑上执行
`bash kernel/mainline/quick/mipad2 radio "$HOME/latte-radio" --download`。
[离线用法及验证边界](bluetooth/README.md)。不自动安装。

**Wi-Fi 正常但没有板载蓝牙？** 运行 `sh kernel/mainline/bluetooth/check.sh`。先分辨固件隐藏和驱动未绑定，再看[单文件 ACPI 补丁](bluetooth/README.md)。

**原版 7.4 已能启动，只缺加速度计方向？** 见[不编内核的方向规则和独立指南针修复](sensors/README.md)。
运行 `sudo sh kernel/mainline/sensors/accel.sh install` 只补缺失的 udev 方向配置，不替代整机适配。

**想试带 Binder 的完整 7.4 显示候选，又不想编译？** 在 Linux 电脑、仓库根目录用普通用户运行：

```bash
bash kernel/mainline/display/prepare.sh "$PWD/map1-review"
```

自动下载并核对 [MAP1 原包](display/README.md)，生成独立的[单次控制台试用工具](display/TABLET.md)。
它不安装、不改 GRUB、不重启；目前只通过虚拟机验证，不能代替实机稳定版 LPAT31。

**只研究 i915 显示初始化？** [单文件候选补丁与映射对照测试](display/README.md)独立于 ML1/ML2，尚未验证实机亮屏。

ML1、ML2、MAP1、AUD1 也可用上述[三键检查](navkeys/README.md)，不要启用旧按键守护进程。

**需要 Waydroid 的 Binder 接口？** 下方 ML1 不含该驱动。另有 [ML2 编译与虚拟机验证](binder/README.md)，
可[直接下载 ML2 实验包](https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml2-binder-lab-20261230/mipad2-7.4-ml2-binder-lab.zip)，用 `python3 -I -B kernel/mainline/binder/verify.py mipad2-7.4-ml2-binder-lab.zip` 核验。ML2 不属于 ML1 实机试验包。
也可用 `bash kernel/mainline/binder/prepare.sh "$PWD/ml2-review"` 自动下载、验证并准备[独立的 ML2 单次试用工具](binder/TABLET.md)，不安装或重启。

## 直接复核已构建的包（无需编译）

下载 [GitHub 实验包](https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml1-arch-lab-20261230/mipad2-7.4-ml1-lab.zip) 后，在本分支仓库根目录执行：

```bash
python3 -B kernel/mainline/arch/verify-lab.py mipad2-7.4-ml1-lab.zip
```

[依赖、新包摘要和验收边界](arch/README.md)。命令只核验产物和已有测试记录，不安装或修改启动项。

## 一条构建命令

在 x86_64 Linux 或 WSL2 的 Linux 文件系统中，以普通用户在本仓库根目录执行：

```bash
bash kernel/mainline/build.sh
```

**首次使用**：若还没有仓库，先取本预览分支；若用下方本地源码归档，解压进入含 `kernel/` 的目录即可。

```bash
git clone --depth=1 --branch feat/mipad2-mainline-7.4 https://github.com/E7G/xiaomi-latte-flash_tools.git
cd xiaomi-latte-flash_tools
```

Ubuntu 24.04 依赖（最后一行仅供启动和菜单测试）：

```bash
sudo apt-get update
sudo apt-get install -y build-essential git curl ca-certificates python3 bc bison flex \
  libssl-dev openssl libelf-dev zstd clang llvm lld libclang-rt-dev xz-utils kmod util-linux \
  qemu-system-x86 ovmf busybox-static btrfs-progs cpio grub-common
```

- 默认并行 4，内存紧张可用 `JOBS=2 bash kernel/mainline/build.sh`。默认缓存为
  `~/.cache/mipad2/7.4.0-mipad2-ml1`。用 `WORK=/绝对路径` 指定独立目录，不要有空格，不要和手工改过的源码树共用。
- 已有官方包可设 `TARBALL=/绝对路径/linux-7.4.tar.xz`，同样校验 SHA-256
  `59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`。
- 只想得到已适配的源码和配置：`bash kernel/mainline/build.sh prepare`。
  快速回归（10 组主机测试和 49 个目标文件，不做链接）：`bash kernel/mainline/build.sh check`。
  两者都不是完整内核。改源码另建工作区；重放时选新 WORK，脚本只核验被补丁修改的文件，不扫描整棵缓存树。
- 完整构建最后打印 `Artifacts (not installed): ...`。这个目录包含 vmlinuz、匹配的模块归档、公钥证书、配置、System.map、测试记录和校验清单。
  **同一版本名的不同构建也不能混用**：构建时自动生成签名密钥。不要发布输出树里的私钥。可复现的是源码、配置、构建步骤和验收流程，非逐字节相同的二进制。
  脚本不写主机 /boot、/usr/lib/modules 或引导配置。基础构建不含 initramfs，不能直接刷入。

## 生成可验证的启动镜像

已有完整构建产物时，使用 Docker 一条命令生成匹配的串口 initramfs 并验收 Btrfs 切根与 GRUB 回退：

```bash
art=/替换为本次输出的/artifacts
bash kernel/mainline/arch/container.sh "$art" "$PWD/ml1-verified"
```

详见 [Arch 启动镜像与回退验证](arch/README.md)。也可直接下载通过新流程的 GitHub 产物，使用同一份压缩包内的 arch/slot 和原始模块包。

## 验收和设备文件

```bash
art=/替换为本次输出的/artifacts
(cd "$art" && sha256sum -c SHA256SUMS)
bash kernel/mainline/tools/test-menu.sh
bash kernel/mainline/tools/boot-vm.sh "$art" "$art/../efi"
```

最后一条需要**尚不存在**的证据目录；Arch 可设 `OVMF_DIR=/usr/share/edk2/x64`。
虚拟机使用 TCG、OVMF、临时 Btrfs 和测试 initramfs，不接主机磁盘。禁用 AVX/AVX2/BMI1/BMI2，
强制模块签名，装入 veth、brcmutil、cfg80211、brcmfmac。成功标记为
`LATTE_EFI_BTRFS_OK 7.4.0-mipad2-ml1`。下次只核对已有证据可执行
`(cd "$art" && sha256sum -c ../efi/tested.sha256)`。同源校验清单用于检测损坏，不能替代可信的下载来源。

已有正常工作的 LPAT31 系统优先保留原有固件和用户空间配置。新系统按需执行：

```bash
python3 kernel/mainline/support.py
# 或离线：python3 kernel/mainline/support.py --local /path/to/linux_latte/fix_file
```

只生成新的 `latte-support-*` 目录，逐个校验 Wi-Fi NVRAM、蓝牙、相机、音频 UCM 共 8 个文件；不覆盖系统文件。
另需发行版对应的固件和无线法规库，包括 `brcm/brcmfmac4356-pcie.bin`、`intel/fw_sst_22a8.bin` 和 `regulatory.db`。
不要把相机模块加载配置或可选功放配置当成硬件验收。内核及 GitHub 构建产物不捆绑这些外部文件。

## 已有 LPAT31 的机器

`sudo bash kernel/mainline/tools/preflight.sh` **只读**，仅适用于项目原有的 Mi Pad 2 实验布局
（Btrfs @、独立 ESP、LPAT31 默认、USB 恢复串口、外接供电、电量至少 50%）。
不满足时停止，不要为通过检查而改动已有回退项。
`tools/menu.py` 只根据校验过的 LPAT31 配置和根 UUID 输出独立菜单文本，不安装、不选择启动项。
已有指定 GitHub 完整包时，可用[独立槽准备与中断复核](tablet/README.md)核对配套串口镜像、模块和 GRUB 读回。该步骤不选择启动项。另有[固定实机布局的单次控制台试验](tablet/CONSOLE.md)，只完成隔离回归与虚拟机回退验收，尚未通过实机验证。
模块 CMS 签名不是 UEFI Secure Boot 签名。**目前不要用 ML1 替换 LPAT31，也不要复用旧试验脚本或旧 initramfs。**

## 移植与实测边界

- 移植依据：[linux_latte 785e54a](https://github.com/E7G/linux_latte/tree/785e54aeaabd9ff33d748ec4307823cddcbe32b4)
  相对于 Linux 7.2.15 的设备改动。按平板枚举、显示、电源、传感器、音频、相机、USB 分组，
  不引入整套下游调度器。含通用驱动改动，不能当作只改变 DMI 匹配的通用发行版内核。
  7.4 端处理了 IIO 符号命名空间等接口差异。更新基线需重新审查每一组、重建散列和验证模块集合。
- 本地 ML1：独立干净回放 77 个文件散列吻合、115 项配置、10 组主机测试、49 个驱动目标通过。
  移植工作树完整构建（Clang/LLD 23.1.7）与回放配置一致，37 个模块通过 ABI、CMS 验证并拒绝篡改；
  UEFI 虚拟机成功启动。ThinLTO 有 4 项栈帧超过 1024 字节的警告：
  sh_css_param_update_isp_params、HUF_readCTable、do_sys_poll、bpf_struct_ops_desc_init。
  最小 VM 没有 regulatory.db，未做无线连接测试。
- 尚无 ML1 实机启动结论。虚拟机不测试真实 eMMC、触摸、背光、Wi-Fi、音频、相机、充放电、待机或串口恢复。
