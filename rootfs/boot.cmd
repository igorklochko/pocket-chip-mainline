# Which board: a PocketCHIP has an ID chip on the 1-Wire bus, a CHIP alone has none.
# A missed answer looks like "none", so ask several times. To choose by hand,
#   setenv model chip          (or pocketchip) at the U-Boot prompt, then: boot
#   echo model=chip > /boot/model.txt          for every start
if test -z "${model}"; then
	if ubifsload 0x44000000 /boot/model.txt; then env import -t 0x44000000 ${filesize} model; fi
fi
if test "${model}" != chip && test "${model}" != pocketchip; then
	setenv model chip
	for i in 1 2 3 4 5; do
		if test "${model}" = chip && w1 read 0 0 0 0x80 0x45000000; then
			# 'CHIP', then at offset 9 the product number: 1 is the PocketCHIP
			if itest.l *0x45000000 == 0x50494843 && itest.b *0x45000009 == 0 && itest.b *0x4500000a == 1; then setenv model pocketchip; fi
		fi
	done
fi
echo "Board: ${model}"
if test "${model}" = pocketchip; then
	setenv fdtname sun5i-r8-pocketchip
	setenv headless
	if test -z "${dipovl}"; then setenv dipovl /lib/firmware/nextthingco/chip/early/x-chip-pocketchip.dtbo; fi
else
	setenv fdtname sun5i-r8-chip-nand
	setenv headless 'pocketchip.headless systemd.unit=multi-user.target'
fi

# Mainline kernel first; if it cannot be loaded, fall through to the x-chip
# 6.12 kernel below. To force the old one, at the U-Boot prompt:
#   setenv oldkernel 1; boot
if test -z "${oldkernel}"; then
	setenv bootargs "console=tty0 console=ttyS0,115200 ubi.mtd=rootfs root=ubi0:rootfs rootfstype=ubifs rootflags=bulk_read rw rootwait fw_devlink=permissive ${headless}"
	if ubifsload 0x42000000 /boot/vmlinuz-@@MAINLINE_KVER@@ && ubifsload 0x43000000 /boot/dtbs/@@MAINLINE_KVER@@/${fdtname}.dtb; then
		bootz 0x42000000 - 0x43000000
	fi
	echo "mainline kernel failed, trying the fallback kernel"
fi

