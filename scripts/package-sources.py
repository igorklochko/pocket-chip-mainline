#!/usr/bin/env python3
"""package-sources.py ROOTFS.tar.gz INITRD.uimage EXTRA_LICENSES OUT_DIR

For the complete package: lists every Debian and x-chip package in the two
images with its source, and adds the license texts that the installer lacks."""
import gzip, io, os, re, sys, tarfile

XCHIP = {  # source package -> repository in https://github.com/nextthingco
    'chip-configs': 'chip-configs', 'chip-desktop-configs': 'chip-desktop-configs',
    'chip-dt-overlays': 'CHIP-dt-overlays', 'chip-hwtest': 'CHIP-hwtest', 'chip-power': 'chip-power',
    'pocket-home': 'PocketCHIP-pocket-home', 'pocketchip-batt': 'pocketchip-batt',
    'pocketchip-configs': 'pocketchip-configs', 'pocketchip-load': 'pocketchip-load',
    'pocketchip-onboard': 'pocketchip-onboard'}


def packages(status):
    out = {}
    for block in status.decode(errors='replace').split('\n\n'):
        d = dict(re.findall(r'^(\S+): (.*)$', block, re.M))
        if 'Package' in d and ' installed' in d.get('Status', ''):
            m = re.match(r'(\S+)(?: \((.*)\))?', d.get('Source', d['Package']))
            out[d['Package']] = (d['Version'], m[1], m[2] or d['Version'])
    return out


def cpio(data):  # the "newc" format
    pos = 0
    while True:
        assert data[pos:pos + 6] == b'070701', 'not a newc archive'
        f = [int(data[pos + 6 + 8 * i:pos + 14 + 8 * i], 16) for i in range(13)]
        size, namesize = f[6], f[11]
        name = data[pos + 110:pos + 109 + namesize].decode()
        start = (pos + 110 + namesize + 3) & ~3
        if name == 'TRAILER!!!':
            return
        yield name.removeprefix('./'), data[start:start + size]
        pos = (start + size + 3) & ~3


def source(binary, src, ver):
    if src in XCHIP:
        return 'https://github.com/nextthingco/' + XCHIP[src]
    if binary.startswith('linux-image'):
        return 'https://snapshot.debian.org/package/linux/ and https://github.com/nextthingco/x-chip-linux-deb'
    return f'https://snapshot.debian.org/package/{src}/{ver}/'


def write(path, title, pkgs):
    with open(path, 'w') as f:
        f.write(title + '\n\n')
        for p, (v, s, sv) in sorted(pkgs.items()):
            f.write(f'{p} {v}\n    source: {s} {sv}  {source(p, s, sv)}\n')


rootfs, initrd, extra, out = sys.argv[1:]
status, texts = b'', {}
with tarfile.open(rootfs, 'r:gz') as t:
    for m in t:
        n = m.name.removeprefix('./')
        if n == 'var/lib/dpkg/status':
            status = t.extractfile(m).read()
        elif m.isfile() and (c := re.fullmatch(r'usr/share/doc/([^/]+)/copyright', n)):
            texts[c[1]] = t.extractfile(m).read()
debian = packages(status)
with open(initrd, 'rb') as f:
    f.seek(64)  # U-Boot image header
    installer = packages(dict(cpio(gzip.decompress(f.read())))['var/lib/dpkg/status'])
assert len(debian) > 300 and len(installer) > 50, 'package lists are too short'

by_source = {}
for p, (_, s, _) in debian.items():
    if p in texts:
        by_source.setdefault(s, texts[p])
for name in os.listdir(extra):
    with open(os.path.join(extra, name), 'rb') as f:
        by_source.setdefault(name.removesuffix('.txt'), f.read())
os.makedirs(out + '/installer', exist_ok=True)
for s in sorted({s for _, s, _ in installer.values()}):
    if s not in by_source:
        sys.exit(f'no license text for the installer package {s}')
    with open(f'{out}/installer/{s}.txt', 'wb') as f:
        f.write(by_source[s])
write(out + '/debian-packages.txt', 'Packages in .cache/dl/pocketchip-rootfs.tar.gz (license texts: /usr/share/doc/*/copyright inside it)', debian)
write(out + '/installer-packages.txt', 'Packages in .cache/dl/initrd.uimage (license texts: installer/)', installer)
print(f'{len(debian)} Debian and {len(installer)} installer packages listed')
