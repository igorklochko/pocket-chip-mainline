# Runs on the device (installer or installed system). Writes nothing to NAND.
[ -d /sys/kernel/debug/gpio ] || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "== keyboard (retry)"; [ -e /sys/bus/i2c/drivers/tca8418_keypad/1-0034 ] || echo 1-0034 > /sys/bus/i2c/drivers/tca8418_keypad/bind
ls /sys/bus/i2c/drivers/tca8418_keypad /sys/bus/i2c/devices; dmesg | grep -iE 'tca8418|i2c' | tail -5
echo "== pins"; grep -E 'pin (47|48|50|98|114|193) ' /sys/kernel/debug/pinctrl/1c20800.pinctrl/pinmux-pins; cat /sys/kernel/debug/gpio
echo "== regulators"; cat /sys/kernel/debug/regulator/regulator_summary
echo "== power"; for f in /sys/class/power_supply/*; do echo "$f"; cat "$f/uevent"; done
echo "== display"; for c in /sys/class/drm/card*-*; do echo "$c $(cat $c/status) $(cat $c/modes)"; done
grep . /sys/class/backlight/*/brightness /sys/class/graphics/fb0/virtual_size
echo "== deferred"; cat /sys/kernel/debug/devices_deferred
echo "== sdio"; cat /sys/bus/sdio/devices/*/uevent
echo "== nand"; grep . /sys/class/mtd/mtd*/ecc_failures /sys/class/mtd/mtd*/corrected_bits
echo "== uptime $(cat /proc/uptime)"
