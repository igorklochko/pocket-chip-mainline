# Sourced by the other scripts.
TOP=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
. "$TOP/versions.env"
C=$TOP/.cache; OUT=$TOP/out
US=$C/src/u-boot; UO=$C/build-uboot; LS=$C/src/linux; LO=$C/build-linux
NTC_ZIP=${NTC_ZIP:-$TOP/../chip-code/stable-pocketchip-b126.zip}
# empty: keep setlocalversion from appending "+" to the kernel release
export LOCALVERSION=
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi-
export PATH=$C/tools/bin:$C/tools/bc/usr/bin:$C/tools/gcc-$GCC_VER-nolibc/arm-linux-gnueabi/bin:$C/venv/bin:$PATH
JOBS=${JOBS:-8}
die() { echo "ERROR: $*" >&2; exit 1; }
# check_config <fragment> <.config>: fail if Kconfig silently dropped an option
check_config() {
  local l rc=0
  while read -r l; do case $l in CONFIG_*) grep -qxF -- "$l" "$2" || { echo "not honoured: $l" >&2; rc=1; };; esac; done < "$1"
  return $rc
}
