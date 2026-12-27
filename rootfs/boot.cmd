# PocketCHIP: mainline kernel first; if it cannot be loaded, fall through to
# the x-chip 6.12 kernel below. To force the old one, at the U-Boot prompt:
#   setenv oldkernel 1; boot
if test -z "${oldkernel}"; then
	setenv bootargs 'console=tty0 console=ttyS0,115200 ubi.mtd=rootfs root=ubi0:rootfs rootfstype=ubifs rootflags=bulk_read rw rootwait fw_devlink=permissive'
	if ubifsload 0x42000000 /boot/vmlinuz-@@MAINLINE_KVER@@ && ubifsload 0x43000000 /boot/dtbs/@@MAINLINE_KVER@@/sun5i-r8-pocketchip.dtb; then
		bootz 0x42000000 - 0x43000000
	fi
	echo "mainline kernel failed, trying the fallback kernel"
fi

