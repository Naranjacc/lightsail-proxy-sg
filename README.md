# lightsail-proxy-sg

AWS Lightsail 新加坡个人代理，一次部署即得：**IPv6 VLESS/REALITY 主节点 + IPv4 Hysteria2 备用节点**，Mac / Windows / Android / iOS 共用一条 HTTPS 订阅，附带月流量统计与 macOS DNS 防护。

> 本项目是对 [aws-lightsail-clash-ai](https://github.com/bloodkilory/aws-lightsail-clash-ai)（AI 可执行手册）的二次迭代，针对实测踩坑做了修复与补充，详见下文「关键修复」。

## 架构

```
┌─ Mac: Clash Verge Rev ──HTTPS 订阅(8443)──► Caddy 订阅服务
│   TUN                        │
│   ├─ IPv6 VLESS/REALITY ────► Xray (TCP 443, 双栈) ──► 目标网站
│   └─ IPv4 Hysteria2 ────────► Hysteria2 (UDP 443)
└─ Android: FlClash ──────────────────────────────┘
流量统计: meter.py(15min) ─► Lightsail 指标 API(只读 IAM)
macOS DNS 防护: PF 拦物理网卡 53/853，DNS 全走 TUN
```

- 主节点：VLESS + REALITY，SNI 伪装 `www.amazon.com`，支持 X25519MLKEM768 后量子密钥交换。
- 备用节点：Hysteria2，认证 + Salamander 混淆。
- 故障切换：`fallback` 组 IPv6 优先、IPv4 备用，60 秒健康检查，`lazy:false`。
- 证书：Let's Encrypt 静态 IP 短期证书，Caddy 自动续期（需 80 端口开放）。

## 目录结构

```
.
├── templates/           # 配置模板（用 @@VAR@@ 占位，无任何真实凭据）
│   ├── xray.json / xray.service
│   ├── hysteria.json / hysteria.service
│   ├── clash.yaml       # 客户端完整配置（含 route-exclude-address）
│   ├── Caddyfile / clash-subscription.service / traffic-header.caddy
│   ├── meter.py / lightsail-traffic.service / lightsail-traffic.timer
│   ├── iam-policy.json
│   └── macos-dns-guard.sh / local.clash-dns-guard.plist / macos-dns-rollback.sh
├── scripts/             # 一键客户端配置脚本（见下）
│   ├── setup-client.sh   # 导入订阅 + 开 TUN + 装 DNS 防护
│   ├── install-dns-guard.sh  # DNS 防护安装（被 setup-client.sh 调用）
│   └── qr.sh             # 生成手机扫码用的订阅二维码
├── render.py            # 生成器：读 templates/ + params.json，产出 bundle/
├── params.example.json  # 参数示例（填入你自己的 IP）
└── README.md
```

`render.py` 首次运行会生成 `identity.json`（X25519 密钥、UUID、订阅 token、Hysteria 密码），重复运行复用同一身份，**不会轮换凭据**。私钥与订阅 URL 只留在服务器，`bundle/`、`identity.json`、`params.json` 均被 `.gitignore` 排除。

## 快速开始

1. 准备 AWS 账号（新账号先解锁区域，见下）。
2. 新加坡创建 Lightsail 实例：Ubuntu 24.04 LTS、$7/月 2TB、**双栈**，绑定静态 IPv4。
3. 配防火墙（IPv4 与 IPv6 分开，见下）。
4. 在服务器上：
   ```bash
   sudo install -d -m 700 /root/lightsail-proxy
   cd /root/lightsail-proxy
   # 放入本项目（render.py + templates/）与 params.json
   # 安装官方二进制：xray / caddy / hysteria，并校验哈希
   python3 render.py          # 生成 bundle/
   # 按 templates 内的 systemd 单元安装 xray / hysteria / clash-subscription / lightsail-traffic
   ```
5. 客户端导入订阅 URL（`bundle/subscription-url.txt`），开 TUN 模式。

## 部署步骤

### 0. AWS 账号与赠金

- 新式注册默认给「免费计划」，注册即得 $100，完成 Explore AWS 任务（7 选 5）再得最高 $100。
- **赠金覆盖 Lightsail**（2025-07-16 起的新机制，取代了 90 天试用）。
- ⚠️ 免费计划账户**不要加入 AWS Organizations / Control Tower**，否则赠金立即作废。

### 1. 区域解锁（新账号必读）

新式注册**不能自选区域**，AWS 按账单地址国家自动分配（亚洲地址常落在悉尼 `ap-southeast-2`）。要用新加坡需解锁：

1. 升级付费计划。
2. 激活高级功能：<https://settings.aws.com> → Projects → **Explore advanced features**。
3. 激活后控制台出现**区域选择器**，才能选 `ap-southeast-1`。
4. 激活不可逆、解除消费上限；赠金保留（可能挪到 team 管理账户名下）。

### 2. 创建实例

- 区域 `ap-southeast-1`，平台 Linux，OS Only → **Ubuntu 24.04 LTS**。
- 套餐：$7/月（1GB / 2 vCPU / 40GB / 2TB），**双栈（Dual-stack）**。
- 绑定静态公网 IPv4，记下 IPv4 与 IPv6。

### 3. 防火墙（IPv4 与 IPv6 分开配，两者都要！）

**IPv4 入站**：

| 协议 | 端口 | 来源 | 用途 |
|---|---|---|---|
| TCP | 22 | 浏览器 SSH / 固定来源 | 维护（勿删，见下）|
| TCP | 80 | 0.0.0.0/0 | ACME 验证 |
| TCP | 443 | 0.0.0.0/0 | Xray REALITY |
| UDP | 443 | 0.0.0.0/0 | Hysteria2 |
| TCP | 8443 | 0.0.0.0/0 | HTTPS 订阅 |

**IPv6 入站**（常见漏配点）：

| 协议 | 端口 | 来源 |
|---|---|---|
| TCP | 443 | ::/0 |

> ⚠️ 漏掉 IPv6 的 TCP 443 会导致主节点（IPv6）完全不通，只走 IPv4 备用。这是最容易漏的一步。

### 4. 服务端部署

1. 下载官方二进制并校验哈希：Xray、Caddy（装为 `caddy-subscription`）、Hysteria。精确版本/URL/哈希见 [`BINARIES.md`](BINARIES.md)。
2. 验证目标 TLS：`xray tls ping www.amazon.com`（确认 TLS 1.3 + ML-KEM）。
3. 写入 `params.json`，跑 `python3 render.py` 生成 `bundle/`。
4. 按 `templates/` 内对应 systemd 单元，依次安装并启动：
   - Xray（`xray.service`，先 `xray run -test`）
   - 订阅服务（`clash-subscription.service`，先用 `Caddyfile.staging` 测，再切正式 CA）
   - Hysteria2（`hysteria.service`，复用 Caddy 的 IP 证书）
   - 流量统计（`lightsail-traffic.service` + `.timer`，需先建只读 IAM 用户并把凭据写到 `/etc/clash-subscription/traffic-credentials.json`，0600）

### 5. 客户端

- **macOS / Windows**：Clash Verge Rev（同一客户端，各有对应安装包），导入订阅 URL，开 **TUN 模式**。Windows 与 Mac 共用同一份 `clash.yaml`（含 `route-exclude-address` 防 IPv6 回环），配置方法完全一致；macOS 的 PF DNS 防护为 Mac 专属，Windows 由 Clash Verge Rev 自带 fake-ip + DNS 接管，无需额外安装。
- **Android**：FlClash，导入订阅，选「节点选择 → AWS 新加坡」自动组，开 VPN。
- **iOS**：大陆 App Store 无此类 app，需**非国区 Apple ID**。推荐 **Hiddify**（开源 GPLv3、免费无广告、基于 sing-box，支持 VLESS/REALITY + Hysteria2，且能直接导入本项目的 Clash 订阅）；备选 **hideip.net**（同样开源、sing-box 核心）。导入订阅 URL 后开系统 VPN 即可。
- 客户端若报 `load geosite data error`：设置 → 资源 → 更新 GeoSite / GeoIP。

## 关键修复（相对原项目的改动）

### 1. IPv6 TUN 回环 → route-exclude-address

**现象**：IPv6 主节点健康检查 Timeout，自动组永远降级到 IPv4；抓包发现服务器完全收不到客户端 IPv6 连接；路由表显示服务器 IPv6 被路由到 Clash 的 TUN（`utun`）而非物理网卡。

**根因**：Clash TUN 的 `auto-route` 把 `2000::/3`（覆盖全部全局 IPv6）路由进 TUN，**代理服务器自身的 IPv6 也被劫持**，拨号形成回环；`auto-detect-interface` 在此场景下救不回来。

**修复**：`clash.yaml` 的 `tun` 段显式排除服务器 IP：

```yaml
tun:
  dns-hijack:
  - any:53
  route-exclude-address:
  - "@@SERVER_IPV6@@/128"
  - "@@SERVER_IPV4@@/32"
```

### 2. IPv6 防火墙单独开 443

Lightsail 的 IPv4 / IPv6 防火墙是**两套独立规则**，IPv6 侧必须单独加 TCP 443。

### 3. 区域解锁步骤

原手册默认「完整 AWS 账号能进新加坡」，但新式注册账号默认锁区域，本文补充了升级 + 激活高级功能的完整路径。

### 4. 浏览器 SSH 依赖 SSH 规则

Lightsail 浏览器 SSH 依赖防火墙里存在一条 SSH 规则。不要整条删除，来源选「anywhere IPv4」或「custom + Allow Lightsail browser SSH」。

## 一键客户端配置（scripts/）

把电脑/手机的客户端配置也变成一条命令：

| 脚本 | 作用 |
|---|---|
| `scripts/setup-client.sh [订阅URL]` | 一键配好 macOS：导入订阅 → 开 TUN → 装 DNS 防护（需 sudo）；加 `--skip-dns-guard` 跳过防护 |
| `scripts/qr.sh [订阅URL]` | 本地生成订阅二维码 PNG，手机扫码导入（URL 不外传）|
| `scripts/install-dns-guard.sh` | 单独安装 macOS DNS 防护（带 120s 自动回退），由 setup-client.sh 调用 |

```bash
scripts/setup-client.sh 'https://<ip>:8443/<token>/clash.yaml'
scripts/qr.sh 'https://<ip>:8443/<token>/clash.yaml'
```

- 前置：macOS 已装 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev/releases)。
- 二维码生成依赖 `qrencode`（`brew install qrencode`）或系统 `swiftc`（Xcode 命令行工具）。
- 手机端（iOS Hiddify / Android FlClash）仍需手动装 App，但扫码即完成导入。

## 维护

- 证书自动续期，保持 80 端口开放。
- 流量每月 1 日 08:00（UTC+8）重置，卡片显示的是 UTC 月累计。
- 订阅 URL 含节点凭据，只私下交付。
- macOS DNS 防护是 fail-closed：关掉 Clash 会导致本机无法解析域名（有意为之，防泄漏）。

## License

MIT。模板与生成器逻辑源自 [aws-lightsail-clash-ai](https://github.com/bloodkilory/aws-lightsail-clash-ai)。
