# 小米平板 2：电量 100% 时仍要区分满电和放电

如果系统能识别电池，但拔电后仍显示“已充满”，可先在仓库根目录运行
`python3 -IB kernel/mainline/quick/check.py`。它读取电源类的状态、电流和外部供电，
不会直接访问 I²C 寄存器或改动充电参数。采样不是原子的；刚插拔后先等读数稳定。
**负电流和 Full 只是排查线索**，sysfs 没有同时提供原始 DSG 位。
如果根本没有电池设备，请另查[板级枚举](enum/README.md)，这个补丁不能创建电池。

### 接了电源，为什么还在掉电？

- `Charging` 等英文是电量计状态，旁边的净充电 / 净放电由 BQ27520 的 `current_now` 符号判断。
  它是电池侧读数，不是适配器输出电流。电量百分比直接读取 `capacity`，不按 `charge_now / charge_full` 重算。
- 只有确认绑定唯一 BQ25890，才报告其供电状态。在线仍可能净放电，例如 USB 口供电小于整机消耗。
  若驱动提供 `usb_type`，只显示方括号标出的当前类型；它不证明物理接口种类或可用功率。
  原版 7.4 没有该属性时报告类型未知，不从输入限流值推断，也不表示不能充电。
- 状态、在线标志、类型或净电流方向在采样期间变化时请稍后再试。
  [LPAT31 的观测与两条内核线的回放](https://github.com/E7G/linux_latte/pull/102#issuecomment-8222454750)
  不等于原版 7.4 已在平板上通过充电测试。

## 只改一处，不必套用整组电源补丁

`discharge.patch` 从 [7.2 修复](https://github.com/E7G/linux_latte/pull/120) 移植，
与 7.4 的 `03-power.patch` 中该文件的改动逐字节一致。已用完整项目配方编译的
ML1、ML2、MAP1、AUD1 已包含此改动，请勿重复应用。

在 x86_64 Linux 上，使用普通用户、Git、Python 3、C 编译器和 UBSan。把第一参数换成
**未改动**的 Linux 7.4 或 [Arch 7.3.11-arch1 源码](https://github.com/archlinux/linux/tree/af1d1bf3b31cc08ee10ad1c7da2222ea2ec98017)。
以下命令只在新目录生成已适配的源文件并做测试，不改输入树，不安装任何东西：

```sh
bash kernel/mainline/gauge/prepare.sh /path/to/linux-7.4 "$PWD/gauge-review"
```

确认后要集成到自己维护的干净内核树，可以在仓库根目录用以下命令（会修改指定源码树一个文件），
再按原发行版方式重新构建。不要把测试用的 .ko 装到正在使用的系统。

```sh
patch="$PWD/kernel/mainline/gauge/discharge.patch"
git -C /path/to/linux-7.4 apply --check "$patch" && git -C /path/to/linux-7.4 apply "$patch"
```

不变更充电器、不强制把电量降到 99%、不改电流单位、不修改总线重试或休眠策略。
要求 DMI 厂商与机型完全匹配、芯片为 BQ2752X，且 FC、DSG 同时置位、平均电流为负。
**不以 USB 是否插入作为放电判断**。电池有可能在外部供电在线时仍输出净电流。

## 依据与复现

LPAT31 断开外部供电时，已有的驱动读取记录显示地址 0x55 的寄存器
0x0a 返回 29 02，0x14 返回 bc fc，0x20 返回 64 00（小端）。
即 flags 0x0229、−836 mA、100%；当时 Linux 状态为 Full，充电器 online=0。
[原厂 Android 实现](https://github.com/latte-dev/android_kernel_xiaomi_latte/blob/d2afb1de9a761ff01dafdf9efe4736e521ab71f6/drivers/power/bq27520_battery.c)
优先判断放电。这里复用原始读数，不重放任何硬件写操作。

- 两套源码各跑 192 种输入，O0/O2 + UBSan，覆盖即时和缓存分支；未改上游文件不能通过该用例。
- [无盘测试](../../../.github/workflows/mipad2-touch.yml) 使用 Linux 7.4 测试配置及 Arch
  7.3.11-arch1-2 发行内核。后者的基线直接取自发行包，单文件候选也保留原版 I²C 传输模块。
  驱动只与带有专用测试 DMI 的模拟适配器交互。它接受寄存器选择加 2 字节读取，拒绝写入。
- 每套内核分别测试目标板、近似机型、近似厂商；每次启动比较原版、只改状态和同时改状态与
  I²C 传输的版本，各测 BQ27520 与 BQ27510，逐个卸载并检查设备消失。每套共 126 个
  sysfs 快照；仅目标板的 BQ27520 在上述标志重叠且电流为负时，从 Full 变为 Discharging。
  两份 174 行对照报告一致，SHA-256 为
  `36f182f19b22a2f292910780cb330227ffeb0e1a01794c21b5427f180fe57e63`。
- 模拟电量计不验证实际 I²C 枚举、墙充、功耗、UPower 刷新或物理插拔效果。
