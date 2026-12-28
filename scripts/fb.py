#!/usr/bin/env python3
"""Minimal fastboot client for U-Boot on the PocketCHIP. Needs only Python on Linux.

fb.py STEP...   runs the steps in order, stops at the first failure
  put FILE ADDR   copy FILE to RAM at ADDR (hex) and check it there
  run COMMAND     run a U-Boot command, at most 56 characters
  continue        leave fastboot
"""
import ctypes, fcntl, glob, os, struct, sys, time, zlib

BUF, CRC = 0x42000000, 0x45D80000  # U-Boot's fastboot buffer, scratch word for checks
CLAIM, BULK, CHUNK = 0x8004550F, 0xC0185502, 65536  # usbfs ioctls (64-bit)
RULE = 'SUBSYSTEM=="usb", ATTRS{idVendor}=="1f3a", MODE="0660", TAG+="uaccess"'


class Fail(Exception):
    pass


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def find():
    for d in glob.glob("/sys/bus/usb/devices/*"):
        if read(d + "/idVendor") == "1f3a" and read(d + "/idProduct") == "1010":
            for i in glob.glob(d + ":*"):
                if [read(f"{i}/bInterface{k}") for k in ("Class", "SubClass", "Protocol")] == ["ff", "42", "03"]:
                    return d, i
    return None


class Usb:
    def __init__(self, wait=40):
        end, denied = time.monotonic() + wait, 0
        while True:
            try:
                if dev := find():
                    self.open(*dev)
                    return
            except PermissionError:  # udev needs a moment to set the permissions
                denied += 1
                if denied > 15:
                    raise Fail("the PocketCHIP runs U-Boot, but may not be opened. Put this line in\n"
                               f"/etc/udev/rules.d/70-sunxi-fel.rules and replug:\n{RULE}")
            except (OSError, ValueError):  # still being set up
                pass
            if time.monotonic() > end:
                raise Fail("U-Boot did not appear on USB. Use a USB port of the PC itself, no hub")
            time.sleep(0.2)

    def open(self, dev, intf):
        eps = [int(read(e + "/bEndpointAddress"), 16) for e in glob.glob(intf + "/ep_*")]
        self.ep_in = next((e for e in eps if e & 0x80), 0)
        self.ep_out = next((e for e in eps if not e & 0x80), 0)
        if not (self.ep_in and self.ep_out):
            raise ValueError("endpoints")
        num = int(read(intf + "/bInterfaceNumber"), 16)
        node = f"/dev/bus/usb/{int(read(dev + '/busnum')):03d}/{int(read(dev + '/devnum')):03d}"
        self.fd = os.open(node, os.O_RDWR | os.O_CLOEXEC)
        try:
            fcntl.ioctl(self.fd, CLAIM, struct.pack("I", num))
        except OSError:
            os.close(self.fd)
            raise

    def bulk(self, ep, buf, size, seconds):
        # bytearray: with bytes, ioctl() returns the buffer instead of the length
        arg = bytearray(struct.pack("IIIP", ep, size, int(seconds * 1000), ctypes.addressof(buf)))
        return fcntl.ioctl(self.fd, BULK, arg)

    def send(self, data):
        for o in range(0, len(data), CHUNK):
            part = data[o:o + CHUNK]
            buf = ctypes.create_string_buffer(part, len(part))
            if self.bulk(self.ep_out, buf, len(part), 10) != len(part):
                raise Fail("short USB transfer")

    def answer(self, seconds):
        buf = ctypes.create_string_buffer(512)
        while True:
            n = self.bulk(self.ep_in, buf, 512, seconds)
            r = buf.raw[:n].rstrip(b"\0").decode(errors="replace")
            if r[:4] in ("INFO", "TEXT"):
                print("  " + r[4:])
            elif r[:4] in ("OKAY", "DATA"):
                return r[:4], r[4:]
            else:
                raise Fail(f"U-Boot answered '{r}'")

    def cmd(self, text, seconds=60):
        if len(text) > 64:
            raise Fail(f"command too long: {text}")
        self.send(text.encode())
        try:
            return self.answer(seconds)
        except Fail as e:
            raise Fail(f"'{text}' failed: {e}") from None

    def put(self, path, addr):
        with open(path, "rb") as f:
            data = f.read()
        size, start = len(data), time.monotonic()
        limit = int(self.cmd("getvar:max-download-size")[1], 16)
        if not 0 < size <= limit:
            raise Fail(f"{path}: {size} bytes, limit {limit}")
        if addr < BUF + limit and addr + size > BUF:
            raise Fail(f"{addr:x} is inside the fastboot buffer")
        kind, n = self.cmd(f"download:{size:08x}")
        if kind != "DATA" or int(n, 16) != size:
            raise Fail(f"unexpected answer {kind}{n}")
        self.send(data)
        self.answer(60)
        self.cmd(f"oem run:cp.b {BUF:x} {addr:x} {size:x}")
        self.cmd(f"oem run:crc32 {addr:x} {size:x} {CRC:x}")
        want = int.from_bytes(zlib.crc32(data).to_bytes(4, "big"), "little")  # stored big-endian
        self.cmd(f"oem run:itest.l *{CRC:x} == {want:x}")
        print(f"sent {os.path.basename(path)}: {size/1e6:.1f} MB in {time.monotonic()-start:.1f} s, checksum ok", flush=True)


def main(a):
    steps = []
    while a:
        n = {"put": 2, "run": 1, "continue": 0}.get(a[0])
        if n is None or len(a) <= n:
            sys.exit(__doc__)
        steps.append(a[:n + 1])
        a = a[n + 1:]
    if not steps:
        sys.exit(__doc__)
    usb = Usb()
    for s in steps:
        if s[0] == "put":
            usb.put(s[1], int(s[2], 16))
        elif s[0] == "run":
            usb.cmd("oem run:" + s[1], 180)
        else:
            usb.cmd("continue")


try:
    main(sys.argv[1:])
except Fail as e:
    sys.exit(f"ERROR: {e}")
except OSError as e:
    sys.exit(f"ERROR: USB: {e.strerror}. Is the cable still connected?")
