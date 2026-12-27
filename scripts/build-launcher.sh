#!/bin/bash
# Patched pocket-home for armhf -> out/pocket-home
# Not part of "make all": launcher/pocket-home is a prebuilt copy of the result.
# Host needs: clang lld llvm git curl make patch ar tar xz (no root, no container)
set -euo pipefail; . "$(dirname "$0")/env.sh"; mkdir -p "$OUT" "$C/dl/debs" "$C/src"
REPO=https://github.com/nextthingco/PocketCHIP-pocket-home
REV=$(cat "$TOP/launcher/SOURCE_COMMIT"); LOCK=$TOP/launcher/sysroot.lock
SR=$C/sysroot-armhf; PH=$C/src/pocket-home; B=$C/build-launcher; ROOTFS=$C/dl/pocketchip-rootfs.tar.gz
for t in clang++ ld.lld llvm-strip llvm-readelf; do command -v $t >/dev/null || die "install clang, lld and llvm ($t is missing)"; done
echo "$ROOTFS_SHA256  $ROOTFS" | sha256sum -c --status || die "run 'make setup' first"

# --- sysroot: libraries from the image the launcher runs on, headers from Debian ---
stamp=$(cat "$LOCK" <(echo "$ROOTFS_SHA256") | sha256sum | cut -d' ' -f1)
if [ "$(cat "$SR/.stamp" 2>/dev/null)" != "$stamp" ]; then
  fetch() { # fetch <sha256> <path>; Debian drops superseded versions, snapshot keeps them
    local f=$C/dl/debs/${2##*/} u
    for u in "" https://deb.debian.org/debian https://snapshot.debian.org/archive/debian/20261227T000000Z; do
      [ -z "$u" ] || curl -fsSL --max-time 60 -o "$f" "$u/$2" || continue
      ! echo "$1  $f" | sha256sum -c --status 2>/dev/null || return 0
    done
    echo "cannot fetch $2" >&2; return 1
  }
  export -f fetch; export C
  grep -v '^#' "$LOCK" | xargs -P 6 -L 1 bash -c 'fetch "$1" "$2"' _
  rm -rf "$SR"; mkdir -p "$SR"
  tar -C "$SR" -xzf "$ROOTFS" --no-same-owner ./lib ./usr/lib/arm-linux-gnueabihf ./usr/lib/ld-linux-armhf.so.3
  while read -r _ p; do
    ar p "$C/dl/debs/${p##*/}" data.tar.xz | tar -C "$SR" -xJf - --no-same-owner --keep-directory-symlink
  done < <(grep -v '^#' "$LOCK")
  echo "$stamp" > "$SR/.stamp"
fi

# --- source: always the pinned commit plus our patch, built in a clean copy ---
[ -d "$PH/.git" ] || git init -q "$PH"
git -C "$PH" cat-file -e "$REV^{commit}" 2>/dev/null || git -C "$PH" fetch -q --depth 1 "$REPO" "$REV"
rm -rf "$B"; mkdir -p "$B/bin"; git -C "$PH" archive --prefix=src/ "$REV" | tar -C "$B" -xf -
(cd "$B/src" && patch -s -p1 --fuzz=0) < "$TOP"/launcher/0001-*.patch
for t in clang clang++; do
  printf '#!/bin/sh\nexec %s --target=arm-linux-gnueabihf --sysroot=%q -fuse-ld=lld -Wno-everything "$@"\n' $t "$SR" > "$B/bin/$t"
done
chmod +x "$B"/bin/*
# The generated makefile names host paths; the R8 is a Cortex-A8.
cd "$B/src/Builds/LinuxMakefile"
sed -i "s|-I /usr/include/freetype2|-I $SR/usr/include/freetype2|g; s|-I /usr/include ||g" Makefile
CPU='-mcpu=cortex-a8 -mfpu=neon -mfloat-abi=hard'
env -u ARCH -u CROSS_COMPILE make -j"$JOBS" CONFIG=Release CC="$B/bin/clang" CXX="$B/bin/clang++" DEPFLAGS= TARGET_ARCH="$CPU" \
  LDFLAGS="-Wl,--as-needed $CPU -fvisibility=hidden -lX11 -lXext -ldl -lfreetype -lpthread -lrt -lasound -li2c" > "$C/launcher.log" 2>&1 ||
  { grep -nE 'error|undefined' "$C/launcher.log" | head -20; die "launcher build, see $C/launcher.log"; }
N=$B/src/build/Release/pocket-home; llvm-strip "$N"

# --- it must need exactly the libraries that the packaged launcher needs ---
needed() { llvm-readelf -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort; }
tar -C "$B" -xzf "$ROOTFS" ./usr/bin/pocket-home
diff <(needed "$B/usr/bin/pocket-home") <(needed "$N") || die "the library list differs from the packaged launcher"
llvm-readelf -A "$N" | grep 'AAPCS VFP' >/dev/null || die "not a hard-float ARM binary"
cp "$N" "$OUT/pocket-home"
echo "launcher ok ($(stat -c%s "$N") bytes, $(clang --version | head -1))"
cmp -s "$N" "$TOP/launcher/pocket-home" && echo "identical to launcher/pocket-home" ||
  echo "differs from launcher/pocket-home: test it on the device, then copy it there"
