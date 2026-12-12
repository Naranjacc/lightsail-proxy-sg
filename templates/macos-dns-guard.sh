#!/bin/sh
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
render_rules() {
  awk '/^(en|bridge)[0-9]+$/ {
    if (n++) interfaces = interfaces ", "; interfaces = interfaces $0
  } END {
    if (!n) exit 1
    printf "block drop out quick on { %s } proto { tcp udp } from any to any port { 53, 853 }\n", interfaces
  }'
}
if [ "${1:-}" = --print-rules ]; then
  shift
  printf '%s\n' "$@" | render_rules
  exit
fi
[ "$#" -eq 0 ]
[ "$(id -u)" -eq 0 ]
anchor=com.apple/000.clash-dns-guard
rules=/etc/pf.anchors/local.clash-dns-guard
temporary=$(mktemp /etc/pf.anchors/.clash-dns-guard.XXXXXX)
trap 'rm -f "$temporary"' EXIT
ifconfig -l | tr ' ' '\n' | render_rules > "$temporary"
pfctl -n -a "$anchor" -f "$temporary"
chmod 644 "$temporary"
mv "$temporary" "$rules"
pfctl -a "$anchor" -f "$rules"
token=/var/run/local.clash-dns-guard.token
if [ ! -s "$token" ]; then
  output=$(pfctl -E 2>&1)
  value=$(printf '%s\n' "$output" | awk '/Token/ {print $NF}')
  [ -n "$value" ]
  umask 077
  printf '%s\n' "$value" > "$token"
fi
