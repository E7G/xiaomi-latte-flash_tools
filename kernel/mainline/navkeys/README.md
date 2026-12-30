# Mi Pad 2 下边框三键：菜单、主页、返回

仅用于 ML1、ML2、MAP1 和原版 Arch `7.3.11-arch1-2` 的软件枚举键盘。已正常映射时无需安装。
Arch 可在[触屏试用](../touch/README.md)成功、有该键盘节点时使用，不需因此重编内核。
这里的规则不会让触屏驱动开机自动加载；下次出现对应键盘时才会应用。
**不适用于只有原版内核、尚未枚举 FTSC1000 的机器。** 不是用于单次控制台验收的必需步骤；
不要为了按键切换默认内核。在已运行对应内核的 Arch/CachyOS 系统上，从本分支仓库根目录执行：

```sh
sh kernel/mainline/navkeys/navkeys.sh check
sudo sh kernel/mainline/navkeys/navkeys.sh install
```

第一条只读；安装会先复核机型、版本、输入设备名和物理路径、systemd 键表、旧服务以及已有映射。
仅新增 `/etc/udev/rules.d/61-mipad2-navkeys-74.rules`，不抓取键盘、不启用守护进程、不触发设备、不重启。
下次正常开机生效。撤销：`sudo sh kernel/mainline/navkeys/navkeys.sh remove`，仅删除与本版或上一版 ML1/ML2 规则散列一致的文件。更新前先撤销旧版，安装不会覆盖已有文件。
如果旧 7.2 规则已在 7.4 实际改键，安装会因为已有映射而停止；不要叠加或删除旧规则。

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
合成描述符不是原厂二进制，不证明物理 I²C、触摸手势或桌面对按键的实际响应。
