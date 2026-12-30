# Mi Pad 2：主线 7.4 只补板载蓝牙识别

如果 Wi-Fi 正常、蓝牙却没出现，先在平板上执行这条只读命令。**无需 root**，不会开关蓝牙、加载驱动或探测无线电。

```sh
sh kernel/mainline/bluetooth/check.sh
```

| 结果（退出码） | 怎么做 |
|---|---|
| BOUND (0) | 已找到板载 HCI，不加补丁。这不验证配对、音频和休眠。 |
| SKIP (1) | 平台不匹配、已有其他设备或状态不明确；不套用。 |
| CANDIDATE (2) | 固件隐藏了目标且未发现已注册的设备。先检查原始 UART 描述和内核配置，不能仅凭此结果断言补丁适用。 |
| ENUMERATED + CHECK (3) | 已枚举，排查驱动、固件及日志，不叠加补丁。 |

`/sys/bus/acpi/devices/BCM2E9C:00/status` 返回**固件原始** `_STA`。
即便系统已通过内核特例识别串口，这里也可能是 0。脚本核对 serial 设备的 firmware_node、
modalias、驱动和 HCI 的实际父节点，不接受外置 USB 适配器替代。

## 仅针对未打补丁的 Linux 7.4

也要修复电池？用[选配脚本](../quick/README.md)生成一份补丁，避免两处改动互相覆盖。

[独立补丁](bcm2e9c.patch)仅改 `drivers/acpi/x86/utils.c`。不要叠加到 LPAT31、ML1、ML2、MAP1
或其它已含该路径特例的树。确认 ACPI 原表有指向 URT1 的 UARTSerialBus 资源及相应 GPIO，
且系统启用了 ACPI、DMI、8250_DW、SERIAL_DEV_BUS、SERIAL_DEV_CTRL_TTYPORT、BT_HCIUART、
BT_HCIUART_SERDEV 和 BT_HCIUART_BCM。在本仓库根目录指定一份干净源码：

```bash
patch="$PWD/kernel/mainline/bluetooth/bcm2e9c.patch"
cd /path/to/linux-7.4
echo '0330ce0ad99094ca431c42f9410850a9fbc111f075f4c470e201dd8458a03bcd  drivers/acpi/x86/utils.c' | sha256sum -c - &&
  git apply --check "$patch" && git apply "$patch"
# 撤销源码改动：git apply -R "$patch"
```

这是**编译前**的源码操作，不是运行时安装。需按发行版流程编译独立内核；不替换稳定槽。
不改 OSID、ACPI 表、波特率或 GPIO，不注入固件，不绕过 serdev 的资源检查。
只在 Intel Airmont、精确 `Xiaomi Inc` / `Mipad2`、主 HID `BCM2E9C`、
路径 `\_SB_.PCI0.URT1.BTH1` 且由父总线枚举时允许 ACPI 识别。
父总线标记本身不证明 UART 可用；仍由上游 serdev 核对资源类型和控制器。

## 先把 Wi-Fi 主固件、板级校准和蓝牙补丁分开

普通用户运行 `python3 -IB kernel/mainline/quick/check.py`。Wi-Fi 没有接口时，先确认板载
`14e4:43ec` 是否已绑定 `brcmfmac`。下列文件不是互相替代的：

- `brcmfmac4356-pcie.bin` 是 Wi-Fi 主固件。Arch 的 `linux-firmware-broadcom` 包里
  它和 `.clm_blob` 都可能是指向同包 `../cypress/` 的链接。不要只拷贝 `brcm/` 目录。
  另有带机型名的 `.bin` 时也会检查。参考摘要只用于识别该版本，不建议降级。
- `brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt` 是板级校准。保留机型名与空格，
  不要用 Windows 的校准或通用 `.txt` 替换。已有匹配的压缩文件就无需再放未压缩副本。
- `BCM4356A2.hcd` 是蓝牙固件补丁。设备没有枚举时，仅复制它不会创建 HCI。
  如果磁盘文件匹配但驱动异常，再看本次启动日志和 initramfs，不因文件存在就断言已加载。

只需准备后两项时，任选一行，普通用户运行。首行联网，第二行可完全离线：

```bash
bash kernel/mainline/quick/mipad2 radio "$HOME/latte-radio" --download
bash kernel/mainline/quick/mipad2 radio "$HOME/latte-radio" --local /path/to/linux_latte/fix_file
```

把新目录复制去目标机后可运行 `(cd "$HOME/latte-radio" && sha256sum -c SHA256SUMS)`。
文件位于该目录内的 `usr/lib/firmware/brcm/`，由你按发行版流程仅补缺少的一项。
不修改校准、区域设置或 MAC，不替换现有文件，不卸载当前联网使用的驱动。
使用 [固定来源](https://github.com/E7G/linux_latte/tree/785e54aeaabd9ff33d748ec4307823cddcbe32b4/fix_file)。
若要准备相机、音频等全部八项，才需要 `support.py`。

## 原厂参考和配套文件

- [7.2 的板型和串口路径](https://github.com/E7G/linux_latte/blob/785e54aeaabd9ff33d748ec4307823cddcbe32b4/drivers/acpi/x86/utils.c#L105-L114)
  与 [LPAT31 的板载 HCI 记录](https://github.com/E7G/linux_latte/pull/98)。Windows oem24.inf
  把 BCM2E9C 指向 Pinole2E9C，选用 0242；不拿它覆盖 Linux 现有的 0268。
- 可通过 [support.py](../support.py) 单独准备 `brcm/BCM4356A2.hcd`，其内容匹配
  [Android 0268](https://github.com/latte-dev/android_vendor_xiaomi_latte/blob/aaf390134608e033e8c5b545568e68dab1ed2bdf/proprietary/etc/firmware/bt/BCM4356A2_001.003.015.0084.0268_ORC.hcd)
  （64031 字节，SHA-256 `a0043d2b08feca9541c72ddff7a14bd4a8811151aa0a1a19df575019cf608ca6`）。
- 本地核对 Arch 7.3.11-arch1-2 的 hci_uart 已声明 BCM2E9C，brcmfmac 也声明了 14e4:43ec。
  签名的 linux-firmware-broadcom 20261019-1 包内已有 Wi-Fi 板级 NVRAM，
  解压后与项目文件相同，无需再拷一份。此包没有 BCM4356A2.hcd。模块别名不代表硬件已绑定。

## 可复现实验

**固件文件路径**：使用 [工作流](../../../.github/workflows/mipad2-touch.yml) 的精简 7.4.0 内核、
同一份 Arch 固件归档和上述无线配套目录。也可传入原版 Arch 7.3.11-arch1-2 的构建头和 vmlinuz。
运行 `bash kernel/mainline/bluetooth/firmware-vm/test.sh PKG RADIO_DIR KBUILD VMLINUZ NEW_DIR`。
需静态 BusyBox、bsdtar、cpio、kmod、QEMU 和 OVMF。仅在测试虚拟机中调用内核
`request_firmware_direct`，检查缺失 Cypress 链接目标、完整发行包、补入 HCD、错误高优先级校准、
替换为已校验的未压缩校准。两内核去除版本行后的输出摘要相同：
`ea8f2577c79ad6ea297878d31d2d8ef055d8a2785c0de4ccef6224c218466731`。
校验读取后的字节，不执行固件，不证明真实 Wi-Fi 连通、蓝牙配对或实际请求了哪个候选文件。

**ACPI 与串口**：

普通用户、x86-64 Linux、[CI 所列依赖](../../../.github/workflows/mipad2-bluetooth.yml)，
使用新的输出目录。生成的两个极简内核均**关闭蓝牙协议栈**，仅作无磁盘 VM 对照，不可装机。

```bash
d=kernel/mainline/bluetooth/vm
python3 -IB "$d/test-check.py"
JOBS=4 bash "$d/build.sh" "$PWD/linux-7.4.tar.xz" "$PWD/uart-pair"
bash "$d/test.sh" "$PWD/uart-pair" "$PWD/uart-results"
```

8 个主机检查用例，10 次 QEMU 启动。通过合成 SSDT 和空控制器调用内核实际 ACPI 与 serdev 枚举。
同一隐藏设备在原版下无子设备，修正后出现一个有正确 ACPI 关联及 modalias 的客户端。
原生可见的设备两边都只有一个。近似型号、近似厂商、不同 CPU、路径、HID、无串口资源均不注册。
缺资源反例还检查不误建 platform 设备。没有真实 HCI、UART 数据、配对或蓝牙音频结论。
