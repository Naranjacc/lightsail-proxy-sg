#!/bin/sh
# First installation only: existing guards must use their own saved rollback.
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
[ "$(id -u)" -eq 0 ]
trial=/var/run/local.clash-dns-guard.trial
case "${1:-}" in
  --watch)
    sleep 120
    mkdir "$trial/decision" 2>/dev/null || exit 0
    ;;
  --rollback) ;;
  *) exit 2 ;;
esac
launchctl bootout system/local.clash-dns-guard 2>/dev/null || true
pfctl -a com.apple/000.clash-dns-guard -f /dev/null
token=/var/run/local.clash-dns-guard.token
if [ -s "$token" ]; then
  pfctl -X "$(cat "$token")"
  rm -f "$token"
fi
rm -f /usr/local/libexec/clash-dns-guard \
  /Library/LaunchDaemons/local.clash-dns-guard.plist \
  /etc/pf.anchors/local.clash-dns-guard
printf 'ROLLED_BACK\n' > "$trial/result"
