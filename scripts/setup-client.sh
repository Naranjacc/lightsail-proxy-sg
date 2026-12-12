#!/bin/bash
# 一键配置 macOS 客户端：导入订阅 → 开 TUN → 装 DNS 防护
# 用法:
#   scripts/setup-client.sh [订阅URL] [--skip-dns-guard]
# 不传 URL 会交互式询问；--skip-dns-guard 跳过 DNS 防护安装。
set -euo pipefail

APP_NAME="Clash Verge"
APP_PATH="/Applications/${APP_NAME}.app"
DATA_DIR="$HOME/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev"
PROFILES_YAML="$DATA_DIR/profiles.yaml"
PROFILE_DIR="$DATA_DIR/profiles"
PROFILE_NAME="AWS-SG-Clash.yaml"

log()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

URL=""
SKIP_DNS_GUARD=0
for a in "$@"; do
  [ "$a" = "--skip-dns-guard" ] && { SKIP_DNS_GUARD=1; continue; }
  [ -z "$URL" ] && URL="$a"
done

# ---- 前置检查 ----
[ "$(uname -s)" = "Darwin" ] || die "仅支持 macOS"
[ -d "$APP_PATH" ] || die "未找到 Clash Verge Rev（$APP_PATH）。请先安装：https://github.com/clash-verge-rev/clash-verge-rev/releases"

if [ -z "$URL" ]; then printf '订阅 URL: '; read -r URL; fi
[[ "$URL" == https://* ]] || die "订阅 URL 需以 https:// 开头"

# ---- 首次启动初始化（若从未运行过，launch 生成配置目录）----
if [ ! -d "$DATA_DIR" ]; then
  log "首次启动 Clash Verge 以初始化配置……"
  open "$APP_PATH" >/dev/null 2>&1 || true
  for ((i = 0; i < 20; i++)); do [ -d "$DATA_DIR" ] && break; sleep 1; done
  osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1 || true
  sleep 2
fi

# ---- 关闭运行中的 Clash Verge，避免配置被覆盖 ----
if pgrep -x clash-verge >/dev/null 2>&1; then
  log "检测到 Clash Verge 运行中，先退出……"
  osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1 || true
  for ((i = 0; i < 10; i++)); do pgrep -x clash-verge >/dev/null 2>&1 || break; sleep 1; done
fi

mkdir -p "$PROFILE_DIR"

# ---- 下载并校验订阅 ----
uid="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 12)"
log "下载订阅并校验……"
curl -fsSL --max-time 20 -o "$PROFILE_DIR/$uid.yaml" "$URL" || die "订阅下载失败：检查 URL 或网络"
grep -q '^proxies:' "$PROFILE_DIR/$uid.yaml" || die "订阅内容不是有效 Clash 配置（缺 proxies 段）"
log "订阅节点："
grep -E '^- name:' "$PROFILE_DIR/$uid.yaml" | sed 's/^- name:/   -/'

# ---- 注册 profile 并置为 current ----
ts="$(date +%s)"
[ -f "$PROFILES_YAML" ] && cp "$PROFILES_YAML" "$PROFILES_YAML.bak.$(date +%s)"
python3 - "$PROFILES_YAML" "$uid" "$URL" "$ts" "$PROFILE_NAME" <<'PY'
import sys, re
path, uid, url, ts, name = sys.argv[1:6]
try:
    s = open(path, encoding="utf-8").read()
except FileNotFoundError:
    s = "# Profiles Config for Clash Verge\n\ncurrent: null\nitems:\n"

if url in s:  # 已存在同 URL 条目：复用其 uid，仅更新 current
    i = s.find(url)
    start = s.rfind("\n- uid: ", 0, i)
    m = re.search(r"^- uid: (\S+)", s[start + 1:], re.M) if start != -1 else None
    if m:
        s = re.sub(r"^current:.*$", f"current: {m.group(1)}", s, flags=re.M)
        open(path, "w", encoding="utf-8").write(s)
        print(f"已存在同订阅，复用 {m.group(1)} 并置为 current")
        sys.exit(0)

block = (f"- uid: {uid}\n  type: remote\n  name: {name}\n  file: {uid}.yaml\n"
         f"  url: {url}\n  updated: {ts}\n  option:\n"
         f"    update_interval: 60\n    allow_auto_update: true\n")
s = s.rstrip() + "\n" + block + "\n"
if re.search(r"^current:.*$", s, re.M):
    s = re.sub(r"^current:.*$", f"current: {uid}", s, flags=re.M)
else:
    s = s.replace("items:", f"current: {uid}\nitems:", 1)
open(path, "w", encoding="utf-8").write(s)
print(f"已添加 {uid} 并置为 current")
PY

# ---- 开启 TUN ----
VERGE_YAML="$DATA_DIR/verge.yaml"
if [ -f "$VERGE_YAML" ]; then
  cp "$VERGE_YAML" "$VERGE_YAML.bak.$(date +%s)"
  python3 - "$VERGE_YAML" <<'PY'
import sys, re
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
if re.search(r"^enable_tun_mode:.*$", s, re.M):
    s = re.sub(r"^enable_tun_mode:.*$", "enable_tun_mode: true", s, flags=re.M)
else:
    s = s.rstrip() + "\nenable_tun_mode: true\n"
open(p, "w", encoding="utf-8").write(s)
print("TUN 已开启")
PY
else
  warn "未找到 verge.yaml，首次启动后请手动开启 TUN"
fi

# ---- 安装 DNS 防护 ----
if [ "$SKIP_DNS_GUARD" -eq 0 ]; then
  log "安装 DNS 防护（需 sudo 输入密码）……"
  sudo -v
  HERE="$(cd "$(dirname "$0")" && pwd)"
  TEMPLATES="$(cd "$HERE/../templates" && pwd)"
  sudo "$HERE/install-dns-guard.sh" "$TEMPLATES"
else
  warn "已跳过 DNS 防护（--skip-dns-guard）"
fi

# ---- 重启 ----
log "重新启动 Clash Verge……"
open "$APP_PATH" >/dev/null 2>&1 || true

echo
log "✅ 配置完成"
echo "  - 订阅已导入（$PROFILE_NAME）"
echo "  - TUN 模式已开启"
[ "$SKIP_DNS_GUARD" -eq 0 ] && echo "  - DNS 防护已安装"
echo
echo "启动后：左侧「代理」→ 选「AWS 新加坡」→ 确认右上角 TUN 开关已开。"
