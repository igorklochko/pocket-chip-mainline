#!/bin/bash
# Keep the Wi-Fi settings of a PocketCHIP over a new installation.
#   wifi.sh backup chip@ADDRESS   copies them to wifi/ (with the passwords: never commit or share it)
#   wifi.sh pack                  writes them as tar.gz to stdout, for "device.sh flash"
set -euo pipefail; . "$(dirname "$0")/env.sh"
W=$TOP/wifi; shopt -s nullglob; umask 077
case ${1:-} in
backup)
  H=${2:-}; case $H in ''|-*) sed -n '2,4p' "$0"; exit 1;; esac
  T=$(mktemp -d); D=
  s() { ssh -o ControlMaster=auto -o ControlPersist=60 -o ControlPath="$T/ssh" "$@"; }
  trap '[ -z "$D" ] || s "$H" "rm -rf $D" || true; s -O exit "$H" 2>/dev/null || true; rm -rf "$T"' EXIT
  D=$(s "$H" 'mktemp -d /dev/shm/wifi.XXXXXX')   # RAM: the passwords leave no copy on the flash
  case $D in /dev/shm/wifi.*) ;; *) D=; die "no temporary folder on the device";; esac
  # only Wi-Fi, no VPN or other secrets
  s -t "$H" "sudo sh -c 'cd /etc/NetworkManager/system-connections && for f in *.nmconnection; do
    if grep -qxE \"type=(wifi|802-11-wireless)\" \"\$f\"; then install -m 600 -o \$SUDO_UID -g \$SUDO_GID \"\$f\" $D/; fi; done'"
  mkdir "$T/new"; s "$H" "tar -C $D -cf - ." | tar -C "$T/new" -xf -
  n=("$T"/new/*.nmconnection); [ ${#n[@]} -gt 0 ] || die "no saved Wi-Fi network on the device, wifi/ is unchanged"
  mkdir -p "$W"; chmod 700 "$W"; install -m 600 "${n[@]}" "$W/"
  echo "saved ${#n[@]} Wi-Fi network(s) in $W. The files hold the passwords." ;;
pack)
  [ -d "$W" ] && cd "$W" || die "no wifi/ folder"
  f=(*.nmconnection); [ ${#f[@]} -gt 0 ] || die "wifi/ holds no networks"
  # NetworkManager ignores files that others can read
  tar --owner=0 --group=0 --numeric-owner --mode=600 -czf - -- "${f[@]}" ;;
*) sed -n '2,4p' "$0"; exit 1 ;;
esac
