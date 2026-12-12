#!/bin/sh
# 安装 macOS DNS 防护（PF 拦截物理网卡 en*/bridge* 的 53/853），带 120 秒自动回退保险。
# 需以 root 运行；守护脚本与 plist 从 SRC 读取（默认 ../templates，可用 $1 覆盖）。
set -eu
umask 077
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
[ "$(id -u)" -eq 0 ] || { echo "需 root 运行（用 sudo）" >&2; exit 1; }
SRC="${1:-$(cd "$(dirname "$0")/../templates" && pwd)}"
trial=/var/run/local.clash-dns-guard.trial

echo "===== 前置检查 ====="
for t in /usr/local/libexec/clash-dns-guard \
         /etc/pf.anchors/local.clash-dns-guard \
         /Library/LaunchDaemons/local.clash-dns-guard.plist \
         /var/run/local.clash-dns-guard.token; do
  [ ! -e "$t" ] || { echo "已存在旧防护: $t —— 先运行 macos-dns-rollback.sh 再装"; exit 1; }
done
pfctl -sr 2>/dev/null | grep -F 'anchor "com.apple/*"' >/dev/null || { echo "PF 主规则缺 com.apple/* anchor，停止"; exit 1; }
echo "前置检查通过"

echo "===== 启动 120 秒自动回退保险 ====="
mkdir -m 700 "$trial"
install -o root -g wheel -m 700 "$SRC/macos-dns-rollback.sh" "$trial/rollback.sh"
nohup /bin/sh "$trial/rollback.sh" --watch > "$trial/watch.log" 2>&1 < /dev/null &

echo "===== 安装守护脚本与 plist ====="
install -d -o root -g wheel -m 755 /usr/local/libexec
install -o root -g wheel -m 755 "$SRC/macos-dns-guard.sh" /usr/local/libexec/clash-dns-guard
install -o root -g wheel -m 644 "$SRC/local.clash-dns-guard.plist" /Library/LaunchDaemons/local.clash-dns-guard.plist

echo "===== 加载 PF 规则 ====="
/usr/local/libexec/clash-dns-guard
echo "--- 当前防护规则 ---"
pfctl -a com.apple/000.clash-dns-guard -sr

echo "===== 验证（120 秒内）====="
fail=0
printf "国外 HTTPS (google 204): "
curl -fsS -o /dev/null --max-time 10 https://www.google.com/generate_204 && echo "PASS" || { echo "FAIL"; fail=1; }
printf "国内 HTTPS (baidu 200):  "
curl -fsS -o /dev/null --max-time 10 https://www.baidu.com && echo "PASS" || { echo "FAIL"; fail=1; }
printf "DNS 经 TUN (fake-ip):   "
if nslookup google.com 2>/dev/null | grep -q "198\.18\."; then echo "PASS"; else echo "FAIL"; fail=1; fi

if [ "$fail" -ne 0 ]; then
  echo "===== 验证失败，自动回退 ====="
  /bin/sh "$trial/rollback.sh" --rollback
  echo "已回退，未改动系统"
  exit 1
fi

echo "===== 验证通过，提交 ====="
mkdir "$trial/decision"
if ! launchctl bootstrap system /Library/LaunchDaemons/local.clash-dns-guard.plist; then
  /bin/sh "$trial/rollback.sh" --rollback
  echo "bootstrap 失败，已回退"
  exit 1
fi
printf 'COMMITTED\n' > "$trial/result"
echo "===== 安装完成 ====="
launchctl print system/local.clash-dns-guard 2>/dev/null | grep -E "state|pid|program" | head -3
