#!/bin/bash
# 生成订阅二维码 PNG（本地生成，URL 不外传），供手机扫码导入。
# 用法: scripts/qr.sh [订阅URL] [输出文件.png]
# 优先用 qrencode，否则用系统 swiftc + CoreImage（免依赖）。
set -euo pipefail

URL="${1:-}"
OUT="${2:-$HOME/Downloads/subscription-qr.png}"

if [ -z "$URL" ]; then printf '订阅 URL: '; read -r URL; fi
[[ "$URL" == https://* ]] || { echo "URL 需以 https:// 开头" >&2; exit 1; }

gen_with_swift() {
  local tmp_src="/tmp/clash-qr-$$.swift" tmp_bin="/tmp/clash-qr-$$"
  cat > "$tmp_src" <<'SWIFT'
import CoreImage.CIFilterBuiltins
import AppKit
let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write("usage: qr <text> <out.png>\n".data(using: .utf8)!)
    exit(1)
}
let filter = CIFilter.qrCodeGenerator()
filter.message = Data(args[1].utf8)
filter.correctionLevel = "M"
guard var img = filter.outputImage else { exit(2) }
img = img.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
let rep = NSBitmapImageRep(ciImage: img)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(3) }
try! png.write(to: URL(fileURLWithPath: args[2]))
SWIFT
  swiftc -O "$tmp_src" -o "$tmp_bin" 2>/dev/null
  "$tmp_bin" "$URL" "$OUT"
  rm -f "$tmp_src" "$tmp_bin"
}

mkdir -p "$(dirname "$OUT")" 2>/dev/null || OUT="/tmp/subscription-qr.png"

if command -v qrencode >/dev/null 2>&1; then
  qrencode -o "$OUT" -s 12 -m 2 "$URL"
elif command -v swiftc >/dev/null 2>&1; then
  gen_with_swift
else
  echo "需要 qrencode（brew install qrencode）或 swiftc（Xcode 命令行工具）" >&2
  exit 1
fi

echo "二维码已生成: $OUT"
open "$OUT"
