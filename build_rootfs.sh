#!/bin/bash
set -e
# set -x
shopt -s expand_aliases

UserName="${UserName:-user}"
UserPasswd="${UserPasswd:-123456}"
HostName="${HostName:-mipad2}"
desktop_type="${desktop_type:-gnome}"
ROOTFS_SIZE="${ROOTFS_SIZE:-8G}"
KERNEL_PACKAGE="${KERNEL_PACKAGE:-}"
KERNEL_PKGBASE="${KERNEL_PKGBASE:-}"

# Optional source-camera candidate. Validate its explicit manifest pin before
# touching NBD, mounts or images. Default builds retain the stock camera path.
CAMERA_CANDIDATE_PACKAGE="${CAMERA_CANDIDATE_PACKAGE:-}"
CAMERA_CANDIDATE_MANIFEST_SHA256="${CAMERA_CANDIDATE_MANIFEST_SHA256:-}"
if [[ -n "$CAMERA_CANDIDATE_PACKAGE" || -n "$CAMERA_CANDIDATE_MANIFEST_SHA256" ]]; then
	[[ -n "$CAMERA_CANDIDATE_PACKAGE" && -n "$CAMERA_CANDIDATE_MANIFEST_SHA256" ]] || {
		echo 'Camera candidate package and manifest SHA must be supplied together' >&2
		exit 1
	}
	CAMERA_CANDIDATE_PACKAGE="$(realpath -e -- "$CAMERA_CANDIDATE_PACKAGE")"
	python3 ./scripts/install_camera_candidate.py "$CAMERA_CANDIDATE_PACKAGE" \
		--manifest-sha256 "$CAMERA_CANDIDATE_MANIFEST_SHA256" --validate-only
fi

# A pinned integrated-kernel input is validated before any NBD/image operation.
# The explicit opt-in leaves legacy unpinned package selection unchanged.
KERNEL_PACKAGE_SHA256="${KERNEL_PACKAGE_SHA256:-}"
KERNEL_ARTIFACT_MANIFEST="${KERNEL_ARTIFACT_MANIFEST:-}"
KERNEL_ARTIFACT_REQUIRE_FORMAT="${KERNEL_ARTIFACT_REQUIRE_FORMAT:-source-ci}"
KERNEL_SUPPORT_REPO="${KERNEL_SUPPORT_REPO:-}"
family_args=()
if [[ -n "${EXPECTED_KERNEL_FAMILY:-}" ]]; then
	[[ -n "$KERNEL_ARTIFACT_MANIFEST" ]] || { echo 'Kernel family pin requires an artifact manifest' >&2; exit 1; }
	family_args=(--require-family "$EXPECTED_KERNEL_FAMILY")
fi
case "$KERNEL_ARTIFACT_REQUIRE_FORMAT" in
  source-ci|verified-binary-repack) ;;
  *) echo 'Unsupported required kernel artifact format' >&2; exit 1 ;;
esac
if [[ -n "$KERNEL_ARTIFACT_MANIFEST" || -n "${EXPECTED_KERNEL_SOURCE_COMMIT:-}" || -n "${EXPECTED_KERNEL_SHA256:-}" ]]; then
	[[ -n "$KERNEL_ARTIFACT_MANIFEST" && -n "$KERNEL_PACKAGE" && -n "${EXPECTED_KERNEL_SOURCE_COMMIT:-}" && -n "${EXPECTED_KERNEL_SHA256:-}" ]] || {
		echo 'CI kernel requires artifact manifest, package, source commit and SHA256 together' >&2; exit 1;
	}
	[[ -z "$KERNEL_PACKAGE_SHA256" || "$KERNEL_PACKAGE_SHA256" == "$EXPECTED_KERNEL_SHA256" ]] || {
		echo 'Conflicting kernel SHA256 pins' >&2; exit 1;
	}
	proof="$(python3 ./scripts/resolve_kernel_artifact.py verify \
		--manifest "$KERNEL_ARTIFACT_MANIFEST" --package "$KERNEL_PACKAGE" \
		--expected-source-commit "$EXPECTED_KERNEL_SOURCE_COMMIT" \
		--expected-sha256 "$EXPECTED_KERNEL_SHA256" --require-format "$KERNEL_ARTIFACT_REQUIRE_FORMAT" "${family_args[@]}")"
	artifact_base="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["pkgbase"])' <<< "$proof")"
	[[ -z "$KERNEL_PKGBASE" || "$KERNEL_PKGBASE" == "$artifact_base" ]] || {
		echo 'Kernel artifact conflicts with explicit package base' >&2; exit 1;
	}
	KERNEL_PKGBASE="$artifact_base"
elif [[ -n "$KERNEL_PACKAGE_SHA256" ]]; then
	[[ -n "$KERNEL_PACKAGE" ]] || { echo 'Pinned kernel requires explicit KERNEL_PACKAGE' >&2; exit 1; }
	[[ -z "$KERNEL_PKGBASE" || "$KERNEL_PKGBASE" == linux-latte-integrated || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-daily3 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-adc1 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-adc2 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-lpat9 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-lpat30 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-lpat31 ]] || {
		echo 'Pinned integrated package conflicts with explicit kernel base' >&2; exit 1;
	}
	KERNEL_PACKAGE="$(realpath -e -- "$KERNEL_PACKAGE")"
	proof="$(python3 ./scripts/preflight_integrated_kernel_package.py "$KERNEL_PACKAGE" --sha256 "$KERNEL_PACKAGE_SHA256")"
	artifact_base="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["pkgbase"])' <<< "$proof")"
	[[ -z "$KERNEL_PKGBASE" || "$KERNEL_PKGBASE" == "$artifact_base" ]] || {
		echo 'Pinned kernel package conflicts with explicit package base' >&2; exit 1;
	}
	KERNEL_PKGBASE="$artifact_base"
fi

if [[ "$KERNEL_ARTIFACT_REQUIRE_FORMAT" == verified-binary-repack ]]; then
	: "${KERNEL_ARTIFACT_MANIFEST:?A verified release requires a kernel artifact manifest}"
	: "${KERNEL_SUPPORT_REPO:?A verified release requires its kernel source Git repository}"
	KERNEL_SUPPORT_REPO="$(realpath -e -- "$KERNEL_SUPPORT_REPO")"
	python3 ./scripts/stage_kernel_support.py "$KERNEL_SUPPORT_REPO" ./rootfs \
		--source-commit "$EXPECTED_KERNEL_SOURCE_COMMIT" --dry-run >/dev/null
fi

# An isolated candidate can be signed with its own trust root, rather than
# requiring the repository's historical tablet certificate. Validate the pair
# before loading NBD or creating any image, and never copy the private key.
efi_key="${MIPAD2_EFI_SIGNING_KEY:-}"
efi_cert="${MIPAD2_EFI_SIGNING_CERT:-}"
if [[ -n "$efi_key" || -n "$efi_cert" ]]; then
	[[ -n "$efi_key" && -n "$efi_cert" && -f "$efi_key" && -f "$efi_cert" ]] || {
		echo 'Supply both EFI signing key and certificate files' >&2; exit 1;
	}
	efi_key="$(realpath -e -- "$efi_key")"
	efi_cert="$(realpath -e -- "$efi_cert")"
	if ! key_pub="$(openssl pkey -in "$efi_key" -passin pass: -pubout)" ||
	   ! cert_pub="$(openssl x509 -in "$efi_cert" -pubkey -noout)" ||
	   [[ -z "$key_pub" || "$key_pub" != "$cert_pub" ]] ||
	   ! openssl x509 -in "$efi_cert" -noout -checkend 0 >/dev/null; then
		echo 'EFI signing certificate does not match the readable key, or is expired' >&2
		exit 1
	fi
fi

if [[ $EUID -ne 0 ]]; then
	echo 'This script must be run as root' >&2
	exit 1
fi
if [[ ! -d /sys/module/nbd ]]; then
	modprobe nbd max_part=8
fi
boot_dev=/dev/nbd0
rootfs_dev=/dev/nbd1
mount_dir="$(realpath -m ./rootfs)"
device_file="$(realpath -m ./device_files)"
mkdir -p ./images /run/lock

# 判断文件夹是否存在，不存在则创建
if [ ! -d $mount_dir ]; then
	mkdir -p $mount_dir
fi

is_mount() {
	findmnt --mountpoint "$mount_dir" &>/dev/null
}

convert() {
	echo 转换镜像格式，从qcow2到img
	# qcow2 to img
	pushd ./images
	echo convert boot.qcow2 to xiaomi-latte-boot.img
	qemu-img convert -p -f qcow2 -O raw -S 4k boot.qcow2 xiaomi-latte-boot.img
	echo convert rootfs.qcow2 to xiaomi-latte-rootfs.img
	qemu-img convert -p -f qcow2 -O raw -S 4k rootfs.qcow2 xiaomi-latte-rootfs.img
	popd
}

gpt(){
	python gpt_ini2bin.py
}

rm_img() {
	umount_img
	sleep 1
	pushd ./images
	rm -f ./boot.qcow2 ./rootfs.qcow2 ./xiaomi-latte-boot.img ./xiaomi-latte-rootfs.img
	popd
}

create_img() {
	pushd ./images
	# Must match gpt.ini and the USB image ESP exactly.
	qemu-img create -f qcow2 boot.qcow2 256M
	qemu-img create -f qcow2 rootfs.qcow2 "$ROOTFS_SIZE"
	popd
}

# 初始状态没有连接镜像
flag_connect=0
connect_img() {
	if [[ $flag_connect != 0 ]]; then
		umount_img
		disconnect_img
	fi
	pushd ./images
	echo connect boot.qcow2 to $boot_dev
    qemu-nbd -n -c $boot_dev -f qcow2 boot.qcow2
	echo connect rootfs.qcow2 to $rootfs_dev
	qemu-nbd -n -c $rootfs_dev -f qcow2 rootfs.qcow2
	popd
	flag_connect=1
}

disconnect_img() {
	if [[ $flag_connect == 0 ]]; then
		return
	fi
	qemu-nbd -d $boot_dev || true
	qemu-nbd -d $rootfs_dev || true

	# qemu-nbd disconnect is asynchronous on GitHub runners.  Wait until
	# the kernel no longer reports an attached NBD process before qemu-img
	# reopens the qcow2 files, otherwise conversion can race the old lock.
	for dev in "$boot_dev" "$rootfs_dev"; do
		block="${dev##*/}"
		for _ in {1..50}; do
			pid_file="/sys/block/$block/pid"
			[[ ! -r "$pid_file" ]] && break
			pid="$(cat "$pid_file" 2>/dev/null || true)"
			[[ -z "$pid" || "$pid" == 0 ]] && break
			sleep 0.1
		done
	done
	udevadm settle --timeout=5 || true
	sync
	flag_connect=0
}

format() {
	connect_img
	sleep 1

    mkfs.vfat -F 32 -n boot $boot_dev
	mkfs.btrfs -L rootfs $rootfs_dev

	mount $rootfs_dev $mount_dir
	pushd $mount_dir
	btrfs subvolume create @
	btrfs subvolume create @home
	btrfs subvolume set-default @
	popd
	umount $mount_dir
}

mount_img() {
	if is_mount; then
		return
	fi
	if [[ $flag_connect == 0 ]]; then
		connect_img
		sleep 1
	fi

	echo mount rootfs
    mount -t btrfs -o compress=zstd,subvol=@ $rootfs_dev $mount_dir
	mkdir -p $mount_dir/{boot,home}
	echo mount boot
	mount $boot_dev $mount_dir/boot
	echo mount home
	mount -t btrfs -o compress=zstd,subvol=@home $rootfs_dev $mount_dir/home
}

umount_img() {
	if ! is_mount; then
		disconnect_img
		return
	fi
    umount -R $mount_dir || true
	disconnect_img
}

firmware=(
	linux-firmware-broadcom
	linux-firmware-intel
	wireless-regdb
	libva-intel-driver
	intel-ucode
	vulkan-intel
)

packages=(
# Shell
python
bash-completion zsh-completions sudo reflector pkgfile less btop
zsh-autosuggestions zsh-syntax-highlighting
vim
# 日用浏览器
xdg-utils rtkit
# 字体
noto-fonts-{cjk,emoji} ttf-cascadia-code
# 音频
alsa-utils pipewire-{alsa,audio,pulse} gst-plugins-base gst-plugin-pipewire
# 文件系统
btrfs-progs dosfstools exfatprogs gptfdisk
# 网络
networkmanager
# 蓝牙
bluez-utils
# 视频
mpv v4l-utils i2c-tools libva-utils
# 电源配置
power-profiles-daemon
# 线程优化
irqbalance
# zram
zram-generator
)

plasma=(
# 精简 Plasma Wayland 桌面和原生登录管理器
plasma-{desktop,pa,nm,systemmonitor} plasma-login-manager breeze-gtk kde-gtk-config
powerdevil kscreen kinfocenter systemsettings
# 日用组件
konsole dolphin kate ark okular gwenview spectacle kcalc kamoso kdeconnect sshfs
# 中文输入法、屏幕键盘、自动旋转
fcitx5-im kcm-fcitx5 fcitx5-chinese-addons plasma-keyboard iio-sensor-proxy
# 蓝牙
bluedevil
plasma-wayland-protocols
)

gnome=(
# Minimal GNOME Wayland tablet desktop
gdm gnome-shell gnome-session gnome-control-center
nautilus gnome-console gnome-text-editor gnome-system-monitor
gnome-keyring xdg-desktop-portal-gnome
# GNOME Snapshot is the normal camera UI; qv4l2 remains a low-level debugger.
snapshot qt6-base qt6-wayland qt6-5compat iio-sensor-proxy
# Chinese input through GNOME-native IBus
ibus ibus-libpinyin
)

alias run="arch-chroot $mount_dir"
install_kernel_preset() {
	local preset release_receipt
	preset="$mount_dir/etc/mkinitcpio.d/$KERNEL_PKGBASE.preset"
	release_receipt="$mount_dir/usr/share/doc/$KERNEL_PKGBASE/kernel-release"
	if [[ "$KERNEL_PKGBASE" == linux-latte-integrated-7-2 &&
	      ( -e "$release_receipt" || -L "$release_receipt" ) ]]; then
		# Only the source-build 7.2 package supplies this receipt. Keep the
		# kernel copy/signing to our separate ESP hook, not mkinitcpio.
		[[ -f "$release_receipt" && ! -L "$release_receipt" &&
		   "$(cat "$release_receipt")" == "$kernel_release" ]] || {
			echo 'Source-build kernel release receipt does not match installed kernel' >&2; exit 1
		}
		install -m0644 "$device_file/mipad2-source-7.2.preset" "$preset"
	else
		cat > "$preset" <<EOF
ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/usr/lib/modules/$kernel_release/vmlinuz"
PRESETS=('default' 'fallback')
default_image="/boot/initramfs-$KERNEL_PKGBASE.img"
fallback_image="/boot/initramfs-$KERNEL_PKGBASE-fallback.img"
fallback_options="-S autodetect"
EOF
	fi
}

install_packages() {
	# 安装基础包
	pacstrap -C "${device_file}"/pacman.conf -c $mount_dir base iptables-nft ${firmware[@]} grub efibootmgr sbsigntools
	# pacstrap -C selects the build host's config but does not install that
	# config into the target; keep the signed-package policy and mirrors there.
	install -Dm0644 "$device_file/pacman.conf" "$mount_dir/etc/pacman.conf"

	if [[ -z "$KERNEL_PACKAGE" ]]; then
		KERNEL_PACKAGE="$(find "$device_file" -maxdepth 1 -name 'linux-latte-cachyos-*.pkg.tar.zst' -print -quit)"
	fi
	[[ -f "$KERNEL_PACKAGE" ]] || { echo "Kernel package not found: $KERNEL_PACKAGE" >&2; exit 1; }
	echo "Install $KERNEL_PACKAGE"
	pacstrap -C "${device_file}"/pacman.conf -U $mount_dir "$KERNEL_PACKAGE"
	mapfile -t installed_releases < <(find "$mount_dir/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n')
	[[ ${#installed_releases[@]} == 1 ]] || { echo 'Expected exactly one image-build kernel release' >&2; exit 1; }
	kernel_release="${installed_releases[0]}"
	if [[ -f "$mount_dir/usr/lib/modules/$kernel_release/pkgbase" ]]; then
		detected_pkgbase="$(cat "$mount_dir/usr/lib/modules/$kernel_release/pkgbase")"
		[[ "$detected_pkgbase" == linux-latte-cachyos || "$detected_pkgbase" == linux-latte-integrated || "$detected_pkgbase" == linux-latte-integrated-7-2 || "$detected_pkgbase" == linux-latte-integrated-7-2-daily3 || "$detected_pkgbase" == linux-latte-integrated-7-2-adc1 || "$detected_pkgbase" == linux-latte-integrated-7-2-adc2 || "$detected_pkgbase" == linux-latte-integrated-7-2-lpat9 || "$detected_pkgbase" == linux-latte-integrated-7-2-lpat30 || "$detected_pkgbase" == linux-latte-integrated-7-2-lpat31 ]] || {
			echo 'Unsupported kernel package base' >&2; exit 1;
		}
		[[ -z "$KERNEL_PKGBASE" || "$KERNEL_PKGBASE" == "$detected_pkgbase" ]] || {
			echo 'Explicit kernel package base disagrees with installed package' >&2; exit 1;
		}
		KERNEL_PKGBASE="$detected_pkgbase"
	else
		KERNEL_PKGBASE="${KERNEL_PKGBASE:-linux-latte-cachyos}"
	fi
	[[ "$KERNEL_PKGBASE" == linux-latte-cachyos || "$KERNEL_PKGBASE" == linux-latte-integrated || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-daily3 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-adc1 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-adc2 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-lpat9 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-lpat30 || "$KERNEL_PKGBASE" == linux-latte-integrated-7-2-lpat31 ]] || {
		echo 'Unsupported kernel package base' >&2; exit 1;
	}
	if [[ "$KERNEL_PKGBASE" == linux-latte-integrated && ! "$kernel_release" =~ ^6\.14\.0-mipad2-integrated-r[0-9]+$ ]]; then
		echo 'Integrated image requires a Linux6.14 integrated kernel' >&2; exit 1;
	fi
	if [[ "$KERNEL_PKGBASE" == linux-latte-integrated-7-2 && ! "$kernel_release" =~ ^7\.2\.(0|[1-9][0-9]*)-mipad2-integrated-r[0-9]+$ ]]; then
		echo 'Linux7.2 image requires a Linux7.2 integrated kernel' >&2; exit 1;
	fi
	case "$KERNEL_PKGBASE" in
	  linux-latte-integrated-7-2-daily3|linux-latte-integrated-7-2-adc1|linux-latte-integrated-7-2-adc2|linux-latte-integrated-7-2-lpat9|linux-latte-integrated-7-2-lpat30|linux-latte-integrated-7-2-lpat31)
	    flavor="${KERNEL_PKGBASE#linux-latte-integrated-7-2-}"
	    release_pattern="^7\\.2\\.(0|[1-9][0-9]*)-mipad2-integrated-${flavor}$"
	    [[ "$kernel_release" =~ $release_pattern ]] || {
	      echo 'Image kernel release does not match candidate package flavor' >&2; exit 1;
	    }
	    ;;
	esac
	install -Dm0644 "$mount_dir/usr/lib/modules/$kernel_release/vmlinuz" \
		"$mount_dir/boot/vmlinuz-$KERNEL_PKGBASE"

	declare -n desktop=$desktop_type
	pacstrap -C "${device_file}"/pacman.conf -c $mount_dir ${packages[@]} ${desktop[@]} mkinitcpio
	install_kernel_preset

	if ! grep -qs "archlinuxcn" $mount_dir/etc/pacman.conf;then
		cat <<EOF >> $mount_dir/etc/pacman.conf
[archlinuxcn]
SigLevel = Optional TrustAll
Server = https://repo.archlinuxcn.org/\$arch
Server = https://mirrors.cernet.edu.cn/archlinuxcn/\$arch
Server = https://mirrors.bfsu.edu.cn/archlinuxcn/\$arch

EOF
	fi

	# 添加源后必须立马更新，不让报错
	run pacman-key --init
	run pacman-key --populate archlinux
	run pacman -Sy archlinuxcn-keyring --noconfirm
	run pacman-key --populate archlinuxcn
	# Only bootstrap the community keyring with TrustAll.  Every subsequent
	# repository package must have a trusted signature.
	sed -i '/^SigLevel = Optional TrustAll$/d' "$mount_dir/etc/pacman.conf"
	run pacman -S yay timeshift pamac-aur plymouth brave-bin --noconfirm
}

install_mipad2_mpv_defaults() {
	local mpv_dir="$mount_dir/etc/mpv"
	local conf="$mpv_dir/mpv.conf"
	[[ -d "$mount_dir/etc" && ! -L "$mount_dir/etc" ]] || return 1
	# Leave a packaged or otherwise pre-existing configuration untouched,
	# including a symlink that does not resolve inside the image yet.
	if [[ -L "$mpv_dir" || -e "$conf" || -L "$conf" ]]; then
		return 0
	fi
	install -Dm0644 "$device_file/mipad2-mpv.conf" "$conf"
}

config_packages() {
	echo 安装 pacman 内核签名 hook
	install -Dm0755 "${device_file}"/mipad2-kernel-install $mount_dir/usr/local/sbin/mipad2-kernel-install
	install -Dm0644 "${device_file}"/kernel.hook $mount_dir/etc/pacman.d/hooks/
	install -Dm0755 "${device_file}"/mipad2-kernel-preflight $mount_dir/usr/local/sbin/mipad2-kernel-preflight
	install -Dm0644 "${device_file}"/kernel-preflight.hook $mount_dir/etc/pacman.d/hooks/
	echo 更新 udev hwdb
	install_mipad2_navkeys_rule

	echo 生成 fstab
	boot_uuid=$(blkid -s UUID -o value "$boot_dev")
	root_uuid=$(blkid -s UUID -o value "$rootfs_dev")
	[[ -n $boot_uuid && -n $root_uuid ]] || {
		echo 'Unable to read filesystem UUIDs' >&2
		return 1
	}
	cat > "$mount_dir/etc/fstab" <<EOF
UUID=$root_uuid / btrfs rw,relatime,compress=zstd:3,ssd,discard=async,space_cache=v2,subvol=/@ 0 0
UUID=$boot_uuid /boot vfat rw,relatime,fmask=0022,dmask=0022,codepage=437,iocharset=ascii,shortname=mixed,utf8,errors=remount-ro 0 2
UUID=$root_uuid /home btrfs rw,relatime,compress=zstd:3,ssd,discard=async,space_cache=v2,subvol=/@home 0 0
EOF
	grep -Eq '^[^#]+[[:space:]]+/boot[[:space:]]+vfat[[:space:]]' $mount_dir/etc/fstab || {
		echo 'Generated fstab has no valid /boot vfat mount' >&2
		return 1
	}
	if [[ ! -L $mount_dir/lib || $(readlink "$mount_dir/lib") != usr/lib ]]; then
		echo '/lib must be the standard usr/lib symlink' >&2
		return 1
	fi

	echo 链接 vi 到 vim
	run ln -sf /usr/bin/vim /usr/bin/vi

	echo 配置 sudo
	install -Dm0440 /dev/stdin "$mount_dir/etc/sudoers.d/10-wheel" <<'EOF'
%wheel ALL=(ALL:ALL) NOPASSWD: ALL
EOF

	echo 配置 timezone
	run ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime

	echo 配置 locale
	sed -i 's/#zh_CN.U/zh_CN.U/' $mount_dir/etc/locale.gen
	run locale-gen
	echo 'LANG=zh_CN.UTF-8' > $mount_dir/etc/locale.conf

	echo 配置 hostname
	echo $HostName > $mount_dir/etc/hostname

	echo 配置 zram
	cat <<EOF > $mount_dir/etc/systemd/zram-generator.conf
[zram0]
zram-size = ram * 3 / 4
compression-algorithm = lz4
swap-priority = 100
EOF

	# Low-latency memory and Wi-Fi defaults measured on the 2 GiB Mi Pad 2.
	install -Dm0644 "$device_file/99-mipad2-lowlatency.conf" \
		"$mount_dir/etc/sysctl.d/99-mipad2-lowlatency.conf"
	install -Dm0644 "$device_file/20-mipad2-wifi-powersave.conf" \
		"$mount_dir/etc/NetworkManager/conf.d/20-mipad2-wifi-powersave.conf"
	install_mipad2_mpv_defaults

	echo 配置 service
	enable="systemctl enable"
	cat <<EOF >> $mount_dir/usr/lib/systemd/system/systemd-zram-setup@.service
[Install]
WantedBy=multi-user.target
EOF
	run $enable systemd-zram-setup@zram0.service
	run $enable irqbalance
	run $enable NetworkManager
	if [[ $desktop_type == 'gnome' ]];then
		# Native OSK on the qualified GNOME versions: compact 4-row
		# extended layout, full-width keys and tighter candidate spacing.
		install -Dm0755 "$device_file/mipad2-gnome-osk-patch" \
			"$mount_dir/usr/local/sbin/mipad2-gnome-osk-patch"
		install -Dm0644 "$device_file/95-mipad2-gnome-osk.hook" \
			"$mount_dir/etc/pacman.d/hooks/95-mipad2-gnome-osk.hook"
		run /usr/local/sbin/mipad2-gnome-osk-patch

		# Keep Brave lean and use the VA-API path verified on Cherry Trail.
		install -Dm0644 "$device_file/brave-lean-policy.json" \
			"$mount_dir/etc/brave/policies/managed/lean-browser.json"

		# Hardware absent on Mi Pad 2: keep GNOME dependencies installed but
		# stop their background services from consuming RAM.
		run sh -c 'systemctl mask bolt.service >/dev/null 2>&1 || true'
		run sh -c 'for unit in org.gnome.SettingsDaemon.PrintNotifications.service org.gnome.SettingsDaemon.Smartcard.service org.gnome.SettingsDaemon.Wwan.service org.gnome.SettingsDaemon.Sharing.service; do systemctl --global mask "$unit" >/dev/null 2>&1 || true; done'

		run $enable gdm.service
		mkdir -p $mount_dir/etc/gdm
		cat <<EOF > $mount_dir/etc/gdm/custom.conf
[daemon]
AutomaticLoginEnable=True
AutomaticLogin=$UserName

[security]

[xdmcp]

[chooser]

[debug]
EOF
	fi
	if [[ $desktop_type =~ 'plasma' ]];then
		run $enable plasmalogin.service
		run sh -c 'command -v balooctl6 >/dev/null && balooctl6 suspend || true'
		run sh -c 'command -v balooctl6 >/dev/null && balooctl6 disable || true'
		echo 配置 Plasma Login Manager
		mkdir -p $mount_dir/etc/plasmalogin.conf.d
		cat <<EOF > $mount_dir/etc/plasmalogin.conf.d/autologin.conf
[Autologin]
User=$UserName
Session=plasma.desktop
EOF

		echo 修复 dolphin ntfs报错
		cat <<EOF >> $mount_dir/etc/udisks2/mount_options.conf
[defaults]
ntfs_defaults=uid=\$UID,gid=\$GID,noatime,prealloc
EOF

		echo 配置 fcitx ENVIRONMENT
		cat <<EOF >> $mount_dir/etc/environment
XMODIFIERS=@im=fcitx
SDL_IM_MODULE=fcitx
GLFW_IM_MODULE=ibus
KWIN_IM_SHOW_ALWAYS=1
EOF
	fi

	run $enable bluetooth
	# Keep the navigation mapping in the kernel/udev keymap, without an
	# exclusive evdev grab or a background remapping daemon.
	run sh -c 'systemctl disable mipad2-navkeys.service >/dev/null 2>&1 || true'
	run sh -c 'rm -f /etc/systemd/system/mipad2-navkeys.service /usr/local/libexec/mipad2-navkeys.py'
	install -Dm0755 "$device_file/mipad2-thermal-guard" \
		"$mount_dir/usr/local/sbin/mipad2-thermal-guard"
	install -Dm0644 "$device_file/mipad2-thermal-guard.service" \
		"$mount_dir/etc/systemd/system/mipad2-thermal-guard.service"
	run $enable mipad2-thermal-guard.service
	# Build the autofocus helper natively at image-build time. The final
	# tablet image gets only the small C binary; no Python AF runtime is needed.
	install -d "$mount_dir/usr/local/bin"
	cc -O2 -Wall -Wextra "$device_file/mipad2-camera-af.c" \
		-o "$mount_dir/usr/local/bin/mipad2-camera-af"
	strip --strip-unneeded "$mount_dir/usr/local/bin/mipad2-camera-af"
	chmod 0755 "$mount_dir/usr/local/bin/mipad2-camera-af"
	install -Dm0755 "$device_file/mipad2-camera-init-focus" \
		"$mount_dir/usr/local/sbin/mipad2-camera-init-focus"
	install -Dm0755 "$device_file/mipad2-camera-launch" \
		"$mount_dir/usr/local/bin/mipad2-camera-launch"
	install -Dm0644 "$device_file/mipad2-camera-init-focus.service" \
		"$mount_dir/etc/systemd/system/mipad2-camera-init-focus.service"
	run $enable mipad2-camera-init-focus.service
	install -Dm0755 "$device_file/mipad2-vaapi-smoke" \
		"$mount_dir/usr/local/sbin/mipad2-vaapi-smoke"
	install -Dm0644 "$device_file/mipad2-vaapi-audit.service" \
		"$mount_dir/etc/systemd/system/mipad2-vaapi-audit.service"
	run $enable mipad2-vaapi-audit.service
	run $enable mipad2-usb-serial.service
	run $enable mipad2-hardware-audit.service
	install -Dm0755 "$device_file/mipad2-grow-root" \
		"$mount_dir/usr/local/libexec/mipad2-grow-root"
	install -Dm0644 "$device_file/mipad2-grow-root.service" \
		"$mount_dir/etc/systemd/system/mipad2-grow-root.service"
	run $enable mipad2-grow-root.service
	install -Dm0755 "$device_file/mipad2-install-to-emmc" \
		"$mount_dir/usr/local/sbin/mipad2-install-to-emmc"
	install -Dm0644 "$device_file/mipad2-usb-installer.service" \
		"$mount_dir/etc/systemd/system/mipad2-usb-installer.service"
	run $enable mipad2-usb-installer.service
	mkdir -p "$mount_dir/etc/systemd/system/serial-getty@ttyGS0.service.d"
	cat > "$mount_dir/etc/systemd/system/serial-getty@ttyGS0.service.d/autologin.conf" <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin $UserName --noclear %I \$TERM
EOF

	echo 配置 包管理器
	run sed -i 's/#Color/Color/' /etc/pacman.conf

	echo 配置 i915
	# i915 is built in. Keep the file for module builds, while the same
	# conservative Cherry Trail settings are also added to the kernel command line.
	echo 'options i915 enable_fbc=0 enable_psr=0' > $mount_dir/etc/modprobe.d/i915.conf
	echo 配置 plymouth mkinitramfs.conf hooks
	run sed -i 's/^HOOKS=(\([^)]*\))/HOOKS=(\1 plymouth)/' /etc/mkinitcpio.conf
	# Action runner is not Mi Pad 2: do not let autodetect drop tablet modules.
	run sed -i 's/[[:space:]]autodetect//g' /etc/mkinitcpio.conf
	# mkinitcpio 某些版本默认启用sd_vconsole hook导致报错修复
	echo "KEYMAP=us" > $mount_dir/etc/vconsole.conf
	run mkinitcpio -P

	echo 配置 ENVIRONMENT
	cat <<EOF >> $mount_dir/etc/environment
# intel vulkan 视频加速
ANV_DEBUG=video-decode,video-encode
LIBVA_DRIVER_NAME=i965

EOF
}

config_zsh_profile() {
	local user_rc="/home/$UserName/.zshrc"
	local plugins='plugins=(git sudo safe-paste extract command-not-found zsh-autosuggestions zsh-syntax-highlighting)'

	# Do not modify the package template or run an interactive omz command
	# in the chroot. Give the new user a readable file even under umask 077.
	run install -m 0600 -o "$UserName" -g "$UserName" /usr/share/oh-my-zsh/zshrc "$user_rc"
	run sed -i -e 's|^[#[:space:]]*ZSH_CUSTOM=.*|ZSH_CUSTOM=/usr/share/zsh|' \
		-e 's/^ZSH_THEME=.*/ZSH_THEME="ys"/' -e "s/^plugins=.*/$plugins/" "$user_rc"
	run grep -qxF 'ZSH_CUSTOM=/usr/share/zsh' "$user_rc"
	run grep -qxF 'ZSH_THEME="ys"' "$user_rc"
	run grep -qxF "$plugins" "$user_rc"
	run zsh -n "$user_rc"
	run install -m 0600 -o root -g root "$user_rc" /root/.zshrc
}

config_user() {
	echo 添加 $UserName 用户
	run useradd -m -G wheel,lp,video -s '/usr/bin/zsh' $UserName
	run pacman -S oh-my-zsh-git --noconfirm
	config_zsh_profile
	mkdir -p "$mount_dir/home/$UserName/.config/autostart"
	if [[ $desktop_type =~ 'plasma' ]]; then
		cat > "$mount_dir/home/$UserName/.config/kwinrc" <<'EOF'
[Wayland]
InputMethod[$e]=/usr/share/applications/org.kde.plasma.keyboard.desktop
VirtualKeyboardEnabled=true

[Xwayland]
Scale=2
EOF
		cat > "$mount_dir/home/$UserName/.config/autostart/mipad2-display.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Mi Pad 2 display scale
Exec=/usr/local/libexec/mipad2-plasma-display
OnlyShowIn=KDE;
X-KDE-autostart-phase=1
EOF
		install -Dm0755 "$device_file/mipad2-plasma-display" \
			"$mount_dir/usr/local/libexec/mipad2-plasma-display"
	fi
	run chown -R $UserName:$UserName /home/$UserName/.config

	if [[ $desktop_type == 'gnome' ]]; then
		run su $UserName -c 'dbus-run-session gsettings set org.gnome.desktop.interface enable-animations false'
		run su $UserName -c 'dbus-run-session gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true'
		run su "$UserName" -c "dbus-run-session gsettings set org.gnome.desktop.input-sources sources \"[('xkb', 'us'), ('ibus', 'libpinyin')]\""
		run su $UserName -c 'dbus-run-session gsettings set org.gnome.desktop.session idle-delay 0'
		run su $UserName -c "dbus-run-session gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'"
		run su $UserName -c "dbus-run-session gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type 'nothing'"
		install -d -m0755 "$mount_dir/home/$UserName/.local/share/applications"
		install -d -m0755 "$mount_dir/home/$UserName/.config"
		install -m0644 "$device_file/brave-flags.conf" "$mount_dir/home/$UserName/.config/brave-flags.conf"
		cat > "$mount_dir/home/$UserName/.config/mimeapps.list" <<'EOF'
[Default Applications]
text/html=brave-browser.desktop
x-scheme-handler/http=brave-browser.desktop
x-scheme-handler/https=brave-browser.desktop

[Added Associations]
text/html=brave-browser.desktop;
x-scheme-handler/http=brave-browser.desktop;
x-scheme-handler/https=brave-browser.desktop;
EOF
		install -m0644 "$device_file/mipad2-camera.desktop" "$mount_dir/home/$UserName/.local/share/applications/org.gnome.Snapshot.desktop"
		install -m0644 "$device_file/qv4l2.desktop" "$mount_dir/home/$UserName/.local/share/applications/qv4l2.desktop"
		run chown -R $UserName:$UserName /home/$UserName/.config /home/$UserName/.local
	fi

	# Keep automatic idle sleep disabled at the desktop level, but do not
	# disable the kernel/systemd suspend verb. Manual suspend is required for
	# Cherry Trail S0ix and has been validated on Mi Pad 2 with RTC resume.
	mkdir -p "$mount_dir/etc/systemd/sleep.conf.d"
	rm -f "$mount_dir/etc/systemd/sleep.conf.d/90-mipad2-no-suspend.conf"
	cat > "$mount_dir/etc/systemd/sleep.conf.d/90-mipad2-power.conf" <<'EOF'
[Sleep]
AllowSuspend=yes
AllowHibernation=no
AllowSuspendThenHibernate=no
AllowHybridSleep=no
EOF

	echo 设置 密码
	run bash -c "echo root:$UserPasswd|chpasswd"
	run bash -c "echo $UserName:$UserPasswd|chpasswd"
}

config_grub(){
	# grub 不注册efi
	run grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=arch \
		--removable --no-nvram \
		--modules="part_gpt fat btrfs search search_fs_uuid search_label test configfile normal linux"
	run sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet"/GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash plymouth.nolog i915.enable_fbc=0 i915.enable_psr=0"/' /etc/default/grub
	run grub-mkconfig -o /boot/grub/grub.cfg
	if [[ -d ./EFI ]]; then
		cp -a ./EFI/. "$mount_dir/boot/EFI/"
	fi
	chown -R root:root $mount_dir/boot/EFI
	install -Dm0644 "$device_file/mipad2-grub-esp-local.cfg" \
		"$mount_dir/boot/EFI/BOOT/grub.cfg"
	install -Dm0644 "$mount_dir/boot/EFI/BOOT/grub.cfg" \
		"$mount_dir/boot/EFI/arch/grub.cfg"
	if [[ -n "$efi_key" ]]; then
		install -Dm0644 "$efi_cert" "$mount_dir/boot/EFI/MOK.crt"
		openssl x509 -in "$efi_cert" -outform DER -out "$mount_dir/boot/MOK.cer"
	else
		efi_key="$device_file/MOK.key"
		install -Dm0644 "$device_file/MOK.cer" "$mount_dir/boot/"
		install -Dm0644 "$device_file/MOK.crt" "$mount_dir/boot/EFI/"
	fi

	# arch-chroot keeps stdin for the signing process. No private key is
	# installed in the target filesystem, even if either signer fails.
	run grub-mkstandalone --format=x86_64-efi \
		--output=/boot/EFI/BOOT/grubx64.efi \
		--modules="part_gpt fat btrfs search search_fs_uuid search_label regexp test configfile normal linux" \
		boot/grub/grub.cfg=/boot/EFI/BOOT/grub.cfg
	run sbsign --key /dev/stdin --cert /boot/EFI/MOK.crt \
		--output /boot/EFI/BOOT/grubx64.efi.signed /boot/EFI/BOOT/grubx64.efi < "$efi_key"
	run mv /boot/EFI/BOOT/grubx64.efi.signed /boot/EFI/BOOT/grubx64.efi
	run cp /boot/EFI/BOOT/grubx64.efi /boot/EFI/BOOT/BOOTX64.EFI
	run sbsign --key /dev/stdin --cert /boot/EFI/MOK.crt \
		--output "/boot/vmlinuz-$KERNEL_PKGBASE" "/boot/vmlinuz-$KERNEL_PKGBASE" < "$efi_key"
	for efi_image in "/boot/vmlinuz-$KERNEL_PKGBASE" /boot/EFI/BOOT/BOOTX64.EFI /boot/EFI/BOOT/grubx64.efi; do
		run sbverify --cert /boot/EFI/MOK.crt "$efi_image" || return 1
	done
	if [[ -e "$mount_dir/boot/EFI/MOK.key" || -e "$mount_dir/root/.mipad2-build/MOK.key" ]]; then
		echo 'Refusing to ship private signing material in image' >&2
		return 1
	fi
	boot_signature_hash="$(sha256sum < "$mount_dir/boot/EFI/BOOT/grubx64.efi")" || return 1
	fallback_signature_hash="$(sha256sum < "$mount_dir/boot/EFI/BOOT/BOOTX64.EFI")" || return 1
	[[ "$boot_signature_hash" == "$fallback_signature_hash" ]] || return 1
	# The USB installer only re-IDs a loader built with the local-ESP contract.
	printf '%s\n' "${boot_signature_hash%% *}" > "$mount_dir/boot/EFI/BOOT/mipad2-esp-local-v1.sha256"
	run grub-script-check /boot/EFI/BOOT/grub.cfg
	run grub-script-check /boot/grub/grub.cfg
}

cleanup_rootfs() {
	# Signing keys are build-time material only. Remove them even when a prior
	# signing step aborted and cleanup is being retried.
	run rm -f /root/.mipad2-build/MOK.key || true
	rmdir "$mount_dir/root/.mipad2-build" 2>/dev/null || true
	run sh -c 'rm -rf /var/cache/pacman/pkg/* /home/*/.cache/yay /tmp/*' || true
}

install_mipad2_navkeys_rule() {
	if [[ "$kernel_release" =~ ^7\.2\.[0-9]+-mipad2- ]]; then
		install -Dm0644 "$device_file/61-mipad2-navkeys-72.rules" \
			"$mount_dir/usr/lib/udev/rules.d/61-mipad2-navkeys-72.rules"
		run systemd-hwdb --strict update
	else
		run udevadm hwdb --update
	fi
}

update_pkgfile() {
	# pkgfile's command lookup cache is optional at boot.  ArchlinuxCN mirrors
	# intermittently close TLS connections, so an outage must not discard an
	# otherwise valid rootfs after package installation and EFI signing.
	local attempt status
	for attempt in 1 2 3; do
		if run timeout --kill-after=5s 60s pkgfile --update; then
			return 0
		else
			status=$?
		fi
		echo "pkgfile cache update failed (attempt $attempt/3, status $status)" >&2
		# Don't start another full transfer after the deadline, kill,
		# or a missing executable. Retry short transient failures only.
		case "$status" in
			124|125|126|127|137) break ;;
		esac
		[[ $attempt == 3 ]] || sleep 5
	done
	echo 'Continuing without the optional pkgfile cache' >&2
	return 0
}

# BEGIN USB_SNAPSHOT_LAYOUT
prepare_usb_snapshot_layout() {
	case "$KERNEL_PKGBASE" in
	  linux-latte-integrated-7-2|linux-latte-integrated-7-2-*) ;;
	  *) return 0 ;;
	esac

	# On Btrfs, systemd-tmpfiles' Q lines otherwise create nested subvolumes
	# for these directories. Precreate regular directories in the fresh
	# image before the base package hooks run: @ can snapshot their data.
	install -d -m 0700 -- "$1/var/lib/machines" "$1/var/lib/portables"
}

require_flat_usb_snapshot_layout() {
	case "$KERNEL_PKGBASE" in
	  linux-latte-integrated-7-2|linux-latte-integrated-7-2-*) ;;
	  *) return 0 ;;
	esac

	local subvolume nested
	for subvolume in "$1" "$1/home"; do
		nested=$(LC_ALL=C btrfs subvolume list -o "$subvolume") || return 1
		if [[ -n "$nested" ]]; then
			printf 'USB image has nested Btrfs subvolumes in %s:\n%s\n' \
				"$subvolume" "$nested" >&2
			return 1
		fi
	done
}
# END USB_SNAPSHOT_LAYOUT

all() {
	gpt
	rm_img
	create_img
	format
	mount_img
	prepare_usb_snapshot_layout "$mount_dir"

	install_packages
	if [[ "$KERNEL_ARTIFACT_REQUIRE_FORMAT" == verified-binary-repack ]]; then
		python3 ./scripts/stage_kernel_support.py "$KERNEL_SUPPORT_REPO" "$mount_dir" \
			--source-commit "$EXPECTED_KERNEL_SOURCE_COMMIT" >/dev/null
	fi
	config_packages
	config_user
	if [[ -n "$CAMERA_CANDIDATE_PACKAGE" ]]; then
		python3 ./scripts/install_camera_candidate.py "$CAMERA_CANDIDATE_PACKAGE" \
			--manifest-sha256 "$CAMERA_CANDIDATE_MANIFEST_SHA256" --rootfs "$mount_dir"
	fi
	config_grub
	update_pkgfile
	cleanup_rootfs
	require_flat_usb_snapshot_layout "$mount_dir"
	# The GNOME profile lives in @home, not the default @ subvolume.  Fail
	# before image conversion if that mount or its user configuration is lost.
	if [[ $desktop_type == gnome ]]; then
		findmnt --mountpoint "$mount_dir/home"
		test -s "$mount_dir/home/$UserName/.config/brave-flags.conf"
		test -s "$mount_dir/home/$UserName/.config/mimeapps.list"
	fi

	umount_img
	convert
}

if [ -z $1 ];then
	trap 'umount_img || true; disconnect_img || true' EXIT
	all
else
    $1
fi
