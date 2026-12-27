#!/usr/bin/env python3
"""One-line progress bars that fit the terminal.

progress.py fel LABEL        < sunxi-fel output: redraw its bar, pass other lines on
progress.py send LABEL FILE  copy FILE to stdout with a bar on stderr
"""
import os, re, sys, time

TTY = sys.stderr.isatty()
BAR = re.compile(rb"\s*(\d+)% \[[= ]*\]\s*(.*?)\s*$")
last = [None]


def draw(label, pct, info, end=False):
    if not TTY:  # logs: one line per 10 %
        step = pct // 10
        if step != last[0]:
            last[0] = step
            print(f"{label}: {pct}% {info}", file=sys.stderr, flush=True)
        return
    width = (os.get_terminal_size(2).columns or 80) - 1  # stdout may be a pipe
    head, tail = f"{label} {pct:3d}% ", f" {info}"
    room = min(width - len(head) - len(tail) - 2, 40)
    if room >= 5:
        full = room * pct // 100
        line = f"{head}[{'#' * full}{'.' * (room - full)}]{tail}"
    else:
        line = (head + info)[:width]
    sys.stderr.write("\r\033[K" + line + ("\n" if end else ""))
    sys.stderr.flush()


def fel(label):
    buf, open_bar = b"", False
    while chunk := os.read(0, 65536):
        buf += chunk
        *parts, buf = re.split(rb"[\r\n]", buf)
        for p in parts:
            if m := BAR.match(p):
                pct = int(m[1])
                draw(label, pct, m[2].decode(), end=b"ETA" not in m[2])
                open_bar = b"ETA" in m[2]
            elif p.strip():
                if open_bar and TTY:
                    sys.stderr.write("\n")
                open_bar = False
                print(p.decode(errors="replace"), file=sys.stderr, flush=True)
    if open_bar and TTY:
        sys.stderr.write("\n")
    if buf.strip() and not BAR.match(buf):
        print(buf.decode(errors="replace"), file=sys.stderr)


def send(label, path):
    total, done, start, shown = os.path.getsize(path), 0, time.monotonic(), 0
    with open(path, "rb") as f:
        while chunk := f.read(65536):
            sys.stdout.buffer.write(chunk)
            done += len(chunk)
            now = time.monotonic()
            if now - shown > 0.25:
                shown = now
                rate = done / max(now - start, 0.001)
                eta = int((total - done) / rate)
                draw(label, done * 100 // total, f"{done/1e6:.0f}/{total/1e6:.0f} MB, {rate/1e6:.1f} MB/s, ETA {eta//60}:{eta%60:02d}")
        sys.stdout.buffer.flush()
    t = max(time.monotonic() - start, 0.001)
    draw(label, 100, f"{total/1e6:.0f} MB, {total/t/1e6:.1f} MB/s", end=True)


if len(sys.argv) == 3 and sys.argv[1] == "fel":
    fel(sys.argv[2])
elif len(sys.argv) == 4 and sys.argv[1] == "send":
    send(sys.argv[2], sys.argv[3])
else:
    sys.exit(__doc__)
