# Mi Pad 2 ML2：补回 Binder 的 7.4 候选

LPAT31 有 C Binder 和 binderfs。这里锁定的 Linux 7.4 源码只提供 Rust Binder；
**ML1 没有 Binder，不能满足 Waydroid 的这项要求**。ML2 仍用同一份上游归档和七组平板补丁，
启用上游 Rust Binder、binderfs 和三个默认设备，版本名为 `7.4.0-mipad2-ml2`。
这是独立实验包，不是无补丁上游支持，也不是可直接刷入平板的升级包。

## 最简单的完整复现

从仓库根目录在 x86-64 Linux 执行，使用有 Docker 访问权限的普通用户。
主机需 Docker、curl、binutils、静态 BusyBox 和常用 GNU 工具，预留约 20 GiB 空间。目标目录必须不存在。

```bash
bash kernel/mainline/binder/container.sh "$PWD/ml2-results"
```

容器使用固定 Arch 基础镜像和 2026-12-12 包快照。构建与测试以非 root 用户执行，不挂主机 /boot
或设备。可指定 JOBS 和 LPAT31_ARCHIVE，后者仍验证回退归档摘要。默认下载项目的固定回退归档。
输出仅包括 artifacts、Module.symvers、工具版本与 vm/ 下的镜像和记录，不导出签名私钥。
GitHub 工作流的 ML2 作业独立执行本命令。每次构建单独签名，不要交叉使用内核和模块。

## 已有 GitHub 原包：离线核验，不用重新编译

使用本次成功作业 **mipad2-7.4-ml2-binder-lab** 的原始 ZIP 和 GitHub 提供的
artifact digest，不要重新打包，也不要用待测下载自己算出的摘要作为信任来源。
普通 Linux 用户需 Python 3.11+、GNU 工具、kmod（支持 zstd）、OpenSSL 和 zstd。

```bash
python3 -I -B kernel/mainline/binder/verify.py mipad2-7.4-ml2-binder-lab.zip --sha256 "$TRUSTED_DIGEST"
```

核对构建配方、内嵌配置、证书、签名模块与符号版本、启动镜像中的两个模块和早期串口，
并复核 Binder、切根和回退日志。只读取原包，在临时目录处理；不执行包内代码，不加载模块，
不启动 VM。用同样参数调用 `test-verify.py` 可另做篡改拒绝测试（末尾故意截断 zstd 数据）。
完整容器在编译前检查 Arch 的 `/usr/share/edk2/x64`；单独运行 IPC 测试也支持 Ubuntu
的 `/usr/share/OVMF`，外部 SDK 可显式设置 `OVMF_DIR`，缺文件即退出。

## 只在本机编内核

在有完整工具链的 Arch 或 WSL2 Linux 文件系统中：

```bash
bash kernel/mainline/binder/build.sh
```

在[原 ML1 依赖](../README.md)基础上，还需要匹配的 Rust、Rust 标准库源码、rust-bindgen、
libclang、libelf（含 libdw）、zlib 和开发头文件。本地验证组合为 Arch Rust 1.100.1、bindgen 0.73.2、
Clang/LLVM/LLD 23.1.7。若工具链不匹配，rustavailable 或最终配置审计会失败，不静默退回 ML1。
可用 `prepare` 只生成源码配置，`check` 检查主机用例、驱动对象和 Binder 子目录。
WORK 默认根为 ~/.cache/mipad2/7.4.0-mipad2-ml2，另隔离在 binder 子目录。支持
`TARBALL=/绝对路径/linux-7.4.tar.xz`，仍校验原始哈希。复核时用空工作区，不能保证手改旧树可复现。

为了保留 MODVERSIONS，使用 DWARF5、GENDWARFKSYMS 和 EXTENDED_MODVERSIONS，关闭 ThinLTO；
不是为了编译通过而关闭模块 ABI 校验。DWARF 增加构建空间，分发的模块仍会剥离调试数据并签名。
生成器从固定的 ML1 构建工具和清单派生私有副本，不修改旧包的验证条件。只构建内核时不生成启动镜像。

## 验收边界

- 对应构建的 Module.symvers 必须覆盖全部 37 个模块的导入版本，包括 module_layout。比对 bzImage 内嵌
  配置和证书、模块 CMS 签名、篡改拒绝、11 个历史 PCI 别名。别名不代表设备已绑定。
- 以无 AVX/BMI、无网卡的 UEFI 虚拟机加载 veth、brcmutil、cfg80211 和 brcmfmac。用静态测试程序
  挂载 binderfs，检查 binder、hwbinder、vndbinder 的协议版本 8，动态创建三个 anbox-* 设备，
  再通过 anbox-binder 实际跨进程传送请求和应答。只验证内核接口，不代表 Waydroid 已能启动。
- 使用配套 mkinitcpio 镜像测试没有 UDC 时的超时切根，以及在同一虚拟磁盘上单次选择 ML2、再启动
  LPAT31。使用测试 PID 1，不是平板用户空间，不包括 ML1 的实机准备和定时返回流程。
- 本地构建后可在具备上述依赖及 [Arch VM 依赖](../tablet/README.md)的测试环境执行以下命令。
  只使用可信输入，PACKAGE 指含 artifacts 和 lib 的 package.* 目录；每次使用新输出目录。

```bash
bash kernel/mainline/binder/qualify.sh "$PACKAGE" "$OUT/Module.symvers" "$LPAT31_ARCHIVE" "$PWD/ml2-vm"
# 可选的对照实验：同一程序在云端 LPAT31 应通过，固定 ML1 则应明确得到 ENODEV
bash kernel/mainline/binder/test-vm.sh lpat31 "$LPAT31_ARCHIVE" "$PWD/compare-lpat31"
bash kernel/mainline/binder/test-vm.sh ml1 "$ML1_VMLINUZ" "$PWD/compare-ml1"
```

**请勿将 ML2 交给 ML1 的 stage.py 或 trial.py，也不要替换 LPAT31。** ML2 尚无实机回退、桌面、
Waydroid 整机或功耗结论。最小 VM 不含 regulatory.db，不测试无线连通性。
