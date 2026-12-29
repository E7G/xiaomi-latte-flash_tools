> **主线适配预览**：[用一条命令构建 Linux 7.4 + 小米平板 2 补丁](kernel/mainline/README.md)。已通过本地虚拟机启动，尚未实机验收，不替换 LPAT31。

> **7.2.15 独立预览**：[GitHub 构建与验收范围](kernel/QUALIFIED_SOURCE_PREVIEW_7_2.md)。以下旧版刷机说明不等同于此预览的实机验收。

# 小米平板 2 CachyOS 一键刷机包

面向 Xiaomi Mi Pad 2（`latte`）的 CachyOS/Arch Linux 镜像。当前默认桌面为针对平板优化的
GNOME Wayland（构建脚本仍保留 Plasma 可选配置），内核来自 [`E7G/linux_latte`](https://github.com/E7G/linux_latte)。


## 7.2 整合部署候选分支

手动 Actions 源码构建只接受已进入内核 7.2 整合分支的完整提交 SHA。
源码版包可识别正式 7.2 稳定补丁版本（例如 7.2.15），与上面的 LPAT 签名包
使用不同的交付格式；提交、校验和和 7.2 系列必须通过核验后才会进入镜像构建。

`codex/mipad2-7.2-integrated` 支持 `7.2.15-mipad2-integrated-lpat9` 的独立 Arch
包。该内核已在平板上通过启动、双摄采集、亮度及 S0i3 唤醒测试，Arch 包保留了原始
内核及 37 个签名模块。源码改动见 [linux_latte #52](https://github.com/E7G/linux_latte/pull/52)。

本地构建 DNX 时，将 Arch 包及 `kernel-artifact.json` 放到 `kernel-output/`，把
`EXPECTED_KERNEL_SOURCE_COMMIT`、`EXPECTED_KERNEL_SHA256` 分别设为可信的产物源码提交
和 Arch 包 SHA‑256。设置 `KERNEL_ARTIFACT_REQUIRE_FORMAT=verified-binary-repack`，将
`KERNEL_SUPPORT_REPO` 指向含该提交的 `linux_latte` Git 仓库，然后在 Arch 构建环境中
运行 `bash scripts/build_dnx_package.sh`。构建器使用同一提交里的板载固件和配置。

LPAT30 和 LPAT31 分别使用独立的可选 Arch 包
`linux-latte-integrated-7-2-lpat30` 和 `linux-latte-integrated-7-2-lpat31`，不替换
默认内核或 LPAT9。LPAT30 含已在真机验证的双摄方向接口；LPAT31 额外修复了后摄
马达从运行时低功耗恢复、断电归零时未走到目标位置的问题。压包、校验通过不代表
已完成 DNX 刷机或 S0i3 验收。

离线镜像实验可同时设置 `MIPAD2_EFI_SIGNING_KEY` 与
`MIPAD2_EFI_SIGNING_CERT`，使用成对的 PEM 签名材料。私钥不会写入镜像；
构建会用该证书验签内核、GRUB 和 EFI 回退入口。实验用证书不能替代目标设备的
信任配置，不代表可在真机开启 Secure Boot 时直接启动。

此前候选版本的测试记录见 [7.2 部署证据](kernel/KERNEL_DELIVERY_7_2.md)。

## 6.14 整合候选分支（历史）

本分支 `codex/mipad2-6.14-integrated` 对接同名 Linux 6.14 整合分支；原
`arch_linux` 不改。Actions 仅手动运行，必须填写已经推送的完整内核提交 SHA。
修正清洁源码打包路径，并补入 USB 串口休眠恢复 hook；所有支持文件来自同一内核提交。
目前没有完成本分支整套镜像构建或刷机验收，不替代已验证稳定系统。详见
[内核整合说明](kernel/README.md)。

## Secure Boot / MOK security note

The current legacy Mi Pad 2 MOK is retained only for compatibility with tablets that already enrolled its certificate. The private key must never be copied into a finished image or one-click flash package; the build now keeps it only in a temporary build-time path and deletes it immediately after signing, while the package stages only the four flasher inputs it needs. Because the legacy private key has existed in repository history, it should be considered compromised for trust purposes. A future device-side migration should generate a new MOK, enroll the new certificate on the tablet first, then switch signing to the new key and remove the legacy private key from active builds.

Kernel upgrades now run a pre-transaction Secure Boot check. If Secure Boot is enabled and `/etc/mipad2-secureboot/MOK.key` or `/boot/EFI/MOK.crt` is missing, the upgrade is rejected before pacman changes the kernel package. Provision and enroll a new device-specific MOK before upgrading such a tablet; do not restore the compromised legacy private key to the image. Upgrades with Secure Boot disabled are unaffected.

## 一键刷机

1. 在 GitHub Actions 下载 `xiaomi-latte-cachyos-one-click`。
2. 完整解压 ZIP，不能在压缩包预览界面中运行。
3. 平板进入 DNX/Fastboot 模式并用 USB 连接电脑。
4. 双击 `ONE_KEY_FLASH.bat`。

包内已经包含 Google 官方 Windows Platform-Tools，不需要安装或配置
`fastboot.exe`。脚本会自动：

1. 校验所有刷机镜像的 SHA256；
2. 等待 fastboot 设备；
3. 启动原版 `fastboot.efi`；
4. 验证设备代号必须为 `latte`；
5. 写入原版 OEM 变量和 GPT；
6. 写入 boot 与 CachyOS GNOME system；
7. 自动重启。

任一步失败都会立即停止，不会继续写入后续分区。

只修复启动分区可运行：

```text
DNX_flash-boot.bat
```

## 7.2 镜像的本地播放

新建 7.2 镜像的 mpv 默认使用 OpenGL 输出，仅尝试对 H.264 和 VP8 使用
VA-API 硬解并回拷；不支持时仍可软解。这一组合在 Mi Pad 2 实机的隔离
Wayland 会话中验证；它不会改 Brave，也不会覆盖已有的系统 mpv 配置。
用户可以在 ~/.config/mpv/mpv.conf 或命令行覆盖这些默认值。

## 生成物

### Windows 一键刷机

```text
xiaomi-latte-cachyos-one-click
├── ONE_KEY_FLASH.bat
├── flash-one-click.ps1
├── platform-tools/fastboot.exe
├── images/gpt.bin
├── images/xiaomi-latte-boot.img
├── images/xiaomi-latte-rootfs.img
├── device_files/fastboot.efi
└── SHA256SUMS
```

### 一键 U 盘安装盘

`xiaomi-latte-cachyos-usb-imgxz` 只包含 U 盘安装镜像 `.img.xz` 和对应
SHA256，不再与 Windows 一键刷机包混装。

1. 用 Rufus、balenaEtcher 或 `xzcat | dd` 把 `.img.xz` 写入整个 U 盘；
2. 小米平板 2 从该 U 盘启动；
3. systemd 安装服务会在登录界面前自动运行；
4. 无需点击或输入，安装器会自动清空内部 `/dev/mmcblk0`，复制当前系统和用户数据、
   写入同一套签名 EFI、更新 UUID/GRUB 并自动关机；
5. 拔掉 U 盘，再开机即可进入内部 eMMC 上的系统。

安装器会验证启动源不是内部 eMMC、校验目标容量，并使用 Btrfs 只读快照复制
系统和用户数据（分别创建可写的 @ 与 @home）；不会把运行中的可变文件系统直接 `dd` 到内部存储。
Btrfs 快照不包含嵌套子卷；如果来源的 @ 或 @home 含有嵌套子卷（包括只读快照），
安装器会在清空前停止，不会静默漏掉这些数据。独立于 @ 与 @home 的其他顶层子卷不复制。
从内部 eMMC 启动时，安装服务会自动跳过，不会覆盖自身。
新镜像的 GRUB 从固件实际选中的 EFI 分区读取配置，不依赖 U 盘的 FAT 标识。
安装器在清空前验证来源启动文件，随后为 eMMC 生成不同的 FAT 标识并更新 fstab；
若旧 U 盘不具备这一启动方案，会在清空前要求重新生成镜像。
目前这条传统 USB 安装流程只在系统能确认 Secure Boot 已关闭时运行；
开启、无法读取状态，或检测到从 UKI 启动时，都会在写入 eMMC 前停止。离线签名的验证并不代表
当前安装器能为新根分区生成可安全启动的目标。

## 启动链

启动分区提供：

- 使用原项目 MOK 直接签名的 U 盘入口 `BOOTX64.EFI`；
- 内容相同、使用原项目 MOK 签名的 `grubx64.efi`；
- 内嵌 ESP UUID/标签搜索逻辑的 GRUB bootstrap；
- 外置 `EFI/BOOT/grub.cfg` 和 `EFI/arch/grub.cfg` 双重回退；
- 原项目 MOK 签名的内核。

Mi Pad 2 的固件会在进入 GRUB 前直接校验 U 盘回退入口，并拒绝第三方
Microsoft UEFI CA 签名的 shim。因此 U 盘入口不再使用 shim，而是直接复用
原系统已经登记的项目 MOK 证书。

## 首次启动

首次启动会自动执行 `btrfs filesystem resize max /`，让 system 分区使用
GPT 分配的全部剩余空间。

默认账户：

```text
用户名：user
密码：123456
```

测试防息屏默认不启用，需要时执行：

```bash
sudo mp2-test-no-idle enable
sudo mp2-test-no-idle disable
```

## Mi Pad 2 默认体验优化

`arch_linux` 镜像构建时会直接应用以下平板优化，无需首次启动后再手工配置：

- GNOME 50 原生屏幕键盘使用紧凑 4 行 extended 布局，保留 Tab、Ctrl、Alt 和方向键，并缩小按键/候选栏间距；
- GNOME 更新到新的 50.x 版本后通过 Pacman hook 自动重新应用 OSK 补丁；跨 GNOME 大版本会安全跳过；
- zram 使用 `lz4`、容量为内存的 75%，并使用 `vm.swappiness=60`、`vm.page-cluster=0`；
- NetworkManager 默认关闭 Wi-Fi powersave，减少流媒体和交互时的短暂停顿；
- 默认安装 `rtkit`，供 PipeWire/WirePlumber 获取实时调度；
- 默认浏览器使用 Brave，启用经 Mi Pad 2 实机验证的 Wayland/VA-API 参数，并关闭 VP9/AV1 软件解码路径；
- Brave 默认关闭 Rewards、Wallet、VPN、Talk、AI Chat、News、Tor、IPFS、后台模式和遥测；
- GNOME 保留 `IBus + libpinyin`，默认输入源为 US + Intelligent Pinyin；
- Mi Pad 2 不具备的 Thunderbolt、WWAN、打印、Smartcard 和 Sharing 后台服务会被屏蔽，以减少常驻内存。

这些优化不修改自定义 GRUB 菜单或 GRUB 字体，也不包含 Snapshot 相机源码；相机应用的 Mi Pad 2 专用修复继续由 `E7G/snapshot` 维护。


### Mi Pad 2 navigation keys

Current `linux_latte:cachyos-mipad2` kernels handle the capacitive Menu/Home/Back keys in-kernel. New `arch_linux` images therefore do not install or enable the legacy Python `mipad2-navkeys` daemon. The old files remain in `device_files/` only for recovery with older kernels.
