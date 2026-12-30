# Mi Pad 2 下边框三键：菜单、主页、返回

仅用于原版 `7.4.0`、Arch `7.3.11-arch1-2` 和 ML1、ML2、MAP1、AUD1、TG2 的软件枚举键盘。已正常映射时无需安装。
原版内核可在[触屏试用](../touch/README.md)成功、有该键盘节点时使用，不需因此重编内核。
这里的规则不会让触屏驱动开机自动加载；下次出现对应键盘时才会应用。
**不适用于只有原版内核、尚未枚举 FTSC1000 的机器。** 不是用于单次控制台验收的必需步骤；
不要为了按键切换默认内核。在已运行对应内核的 Arch/CachyOS 系统上，从本分支仓库根目录执行：

```sh
sh kernel/mainline/navkeys/navkeys.sh check
sudo sh kernel/mainline/navkeys/navkeys.sh install
```

第一条只读；安装会先复核机型、版本、输入设备名和物理路径、systemd 键表、旧服务以及已有映射。
仅新增 `/etc/udev/rules.d/61-mipad2-navkeys-74.rules`，不抓取键盘、不启用守护进程、不触发设备、不重启。
重启后，等触屏键盘再次出现时生效（外置触屏模块仍需手工加载）。撤销：`sudo sh kernel/mainline/navkeys/navkeys.sh remove`，仅删除与本版或前三版规则散列一致的文件。更新前先撤销旧版，安装不会覆盖已有文件。
如果旧 7.2 规则已在 7.4 实际改键，安装会因为已有映射而停止；不要叠加或删除旧规则。

TG2 在构建机上另测真实 udev 和 evdev。用自己刚构建的 [TG2](../touchguard/README.md)
容器输出，普通用户运行 `bash kernel/mainline/navkeys/test-tg2.sh "`HOME/tg2-results/artifacts" "`HOME/tg2-keys"`。
依赖与下方虚拟机相同。模拟按键在正确机型上映射，近似机型保留原始事件；不代表实机触摸已通过。

## 为什么不直接复用旧规则

设备名为 `hid-over-i2c 2808:509C Keyboard`、物理路径 `i2c-FTSC1000`，
而 systemd 自带键表使用 `FTSC1000:00 2808:509C Keyboard`。这套桥接只导入原有键表。
在 systemd 262 上实测，旧 7.2 规则同一行的 `IMPORT{builtin}` 可以在 `RESULT` 拒绝版本之前执行，
即使没有设置匹配标志也已经改键。新版 7.2 和 7.4 规则均先匹配版本再跳到独立的导入行。
此分支只修正 7.2 构建输入，不会自动更新已安装的系统。7.2 仍仅用其原有文件名，7.4 不进入 7.2 的打包流程。

## 复核真实事件

使用 [CI](../../../.github/workflows/mipad2-bezel-keys.yml) 中的 Arch 工具和静态 BusyBox，普通用户、完整仓库：

```bash
bash kernel/mainline/navkeys/test-vm.sh mipad2-7.4-ml1-lab.zip mipad2-7.4-ml2-binder-lab.zip mipad2-72-lpat31.tar.zst new-results \
  mipad2-7.4-map1-display-lab.zip linux-7.3.11.arch1-2-x86_64.pkg.tar.zst
```

脚本验证固定的五份归档、内核和 Arch 的两个 HID 模块摘要（不传最后两项时仅测原三份）；LPAT31 使用云端回退包，不是平板本机镜像。
QEMU 内由 UHID 模拟复合触屏和键盘，启动真正的 systemd-udevd，在相同 evdev 文件描述符上比对按下和松开。
菜单由 Meta+S 变为 KEY_MENU (139)，主页由 Ctrl+Esc 变为 KEY_LEFTMETA (125)，返回由退格变为 KEY_BACK (158)。
对照包括 ML2 仅装 7.2 规则、LPAT31 仅装 7.4 规则、ML2/MAP1/Arch 相近型号和五个内核同时存在两套规则的情况。
另测只读检查、重复安装、撤销、拒绝覆盖自定义文件。
CI 运行上述 10 次启动。另可在最后追加 [AUD1 原始构建](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/52716072662) 的
`vmlinuz-7.4.0-mipad2-aud1`，脚本先验证镜像摘要，再追加机型正反例。

### 原版内核：触摸和三键共用一个 I²C 设备

[i2c/ci.sh](i2c/ci.sh) 另测两次 UEFI 启动，使用 Arch 二进制包及匹配 headers、未打补丁的 Linux 7.4 源码。
也可以在上述容器中单独运行，目录参数分别是包含两个原名 Arch 包的目录、解压好的干净内核源码，以及新的输出目录：

```bash
cd kernel/mainline/navkeys/i2c
bash test.sh --arch /path/to/arch-packages /tmp/arch-input
bash build.sh /path/to/linux-7.4 /tmp/upstream-build
bash test.sh /tmp/upstream-build /tmp/upstream-input
```

虚拟机通过触屏试用脚本加载外置模块，检查触摸和按键来自同一 HID 父设备。使用真实的 I²C-HID、hid-multitouch、
systemd-udevd 和 evdev，逐行比对[按下、松开与触点坐标](i2c/expected.txt)，覆盖原始、安装、重载、撤销后重载四个阶段。
测试内核裁剪过配置，只用于虚拟机，不能装到平板。
合成描述符不是原厂二进制，不证明物理 I²C、触摸手势或桌面对按键的实际响应。
