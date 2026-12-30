# Mi Pad 2：原版 Linux 7.4 的传感器适配

仅适用于**已经能启动并识别 Intel ISH 加速度计**的系统。这里没有整机启动、供电或触控修复。
已有 LPAT31、ML1、ML2 的系统用原来的内核方向矩阵即可，不用另外安装。

## 不编内核，补充桌面方向

在平板的本分支仓库根目录执行。使用 systemd-udev 和读取 `ACCEL_MOUNT_MATRIX` 的桌面传感器服务（如 Arch/CachyOS 的 `iio-sensor-proxy`）：

```sh
sh kernel/mainline/sensors/accel.sh check
sudo sh kernel/mainline/sensors/accel.sh install
```

第一条只读；第二条已经包含同样的检查，可直接执行。只在 `Xiaomi Inc / Mipad2`、Intel ISHTP
`001F:8086:0001` 或 `0002`、`accel_3d` 三轴节点齐全、没有内核方向矩阵和现有 udev 校准时，
新增 `/etc/udev/rules.d/78-mipad2-accel.rules`。不覆盖同名文件，不更新 hwdb，不切换内核、重启服务或修改 GRUB。
规则只给加速度计提供 LPAT31 桌面约定 `diag(1,1,-1)`，不是 Android 陀螺仪的 `diag(-1,1,-1)`。
不修改原始轴值，不改变陀螺仪、磁力计或重力传感器的 sysfs 元数据。
依据：[7.2 方向处理](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/drivers/hid/hid-sensor-hub.c)
及[实机检查项](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file/tests/mipad2-hardware-smoke.sh)。

下次正常启动后，用 `monitor-sensor --accel` 检查竖屏、两侧横屏、倒置竖屏，再检查桌面是否跟随。
撤销：`sudo sh kernel/mainline/sensors/accel.sh remove`，只删除与本版摘要一致的规则，下次启动生效。
如果设备未枚举，先检查 `CONFIG_INTEL_ISH_HID`、`CONFIG_HID_SENSOR_HUB`、`CONFIG_HID_SENSOR_ACCEL_3D` 和对应模块；
规则本身不提供缺失的驱动。

## 可选：单独修正指南针角度比例

[compass-7.4.patch](compass-7.4.patch) 是独立的两行驱动改动，**不是**上面的方向规则。
仅用于干净的 Linux 7.4 源码树，编译前在该树根目录执行
`git apply --check /绝对路径/compass-7.4.patch`，检查通过后再 `git apply /绝对路径/compass-7.4.patch`。
ML1、ML2 的 [04-sensors.patch](../patches/04-sensors.patch) 已涵盖此改动，不要叠加。

7.4 的 HID 磁力计驱动用倾斜补偿磁北字段推导共享的 `in_rot_scale`。若单位显式标为度，
原版换算表没有对应项，导致跳过指数。独立补丁只补该项；这是通用驱动改动，不按 DMI 限定。
不处理缺少此字段或多种角度字段的指数不一致等情况，未提交上游。

## 开发者复现（仅虚拟机）

依赖见 [CI](../../../.github/workflows/mipad2-sensors.yml)，x86_64 Linux 普通用户，静态 BusyBox、支持 `udevadm verify` 的 systemd。
使用 [Linux 7.4 归档](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz) 和
[固定 ML2 ZIP](https://github.com/E7G/xiaomi-latte-flash_tools/releases/download/mipad2-74-ml2-binder-lab-20261230/mipad2-7.4-ml2-binder-lab.zip)。
在 Linux 文件系统的新工作目录执行，两个输入都由脚本核验 SHA-256：

```bash
dir=/本仓库绝对路径/kernel/mainline/sensors
bash "$dir/build-test.sh" linux-7.4.tar.xz test-images
bash "$dir/test-vm.sh" test-images mipad2-7.4-ml2-binder-lab.zip results
```

`test-images` 仅供无磁盘 QEMU，**不能安装到平板**。脚本用相同的 tinyconfig 派生配置先构建未打补丁的内核，
再只增加独立指南针补丁。测试用 UEFI + TCG，引入真正的 udevadm 和内核 IIO 驱动，UHID 提供合成描述符和数据。
8 次启动：原版两个目标 ID、独立补丁、其他 ID、近似型号、近似厂商、已发布 ML2 两个目标 ID。
每次检查 5 类 IIO 设备的原始读数、方向、规则匹配及已有校准优先级；检查安装、重复安装、撤销和同名文件保护。
对原始值 12345、度单位、指数 −2 的样本，原版比例为 1，独立补丁和 ML2 为 0.01（123.45°）。
该实验不模拟真实 ISH 传输、姿态变化、桌面服务或屏幕旋转，不证明实机可用。
