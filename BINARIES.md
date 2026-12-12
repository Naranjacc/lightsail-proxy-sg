# 二进制版本清单（重建服务器的锚点）

固化了当前部署（2026-12-12）在用的三件二进制：精确版本、下载 URL、已安装二进制的 sha256。重建服务器时照此下载并校验，即可得到与现网完全一致的版本，不必再查版本、也不必担心 URL 腐化。

- 架构：`linux/amd64`（x86_64，Lightsail $7 套餐）
- 安装路径：`/usr/local/bin/{xray, caddy-subscription, hysteria}`
- 下载在**服务器上**执行（境外带宽快），不在大陆本机
- sha256 是「已安装二进制」的哈希（解压/改名后的最终文件），不是 zip/tar 归档的哈希

## Xray — 26.10.21

- URL：`https://github.com/XTLS/Xray-core/releases/download/v26.10.21/Xray-linux-64.zip`
- sha256（解压出的 `xray`）：`a27e3f95ab6ce270956d0cecd32eda4686a811afc71c64a6a734a3dede14883e`

## Caddy — v2.11.7（装为 `caddy-subscription`）

- URL：`https://github.com/caddyserver/caddy/releases/download/v2.11.7/caddy_2.11.7_linux_amd64.tar.gz`
- sha256（解压出的 `caddy`）：`678ade3bfc088749c81a681adc603333ee0bb023b6a6cfe3c0f58bef8ff854e9`

## Hysteria — v2.14.0

- URL：`https://github.com/HyNetworks/hysteria/releases/download/app/v2.14.0/hysteria-linux-amd64`
- sha256（下载的二进制，即最终文件）：`fc25edff9948708cb00a4ff01f3bccde677660aca050133bb1ad46c6860362d2`

## 下载 + 校验（在服务器上跑）

```bash
# Xray：从 zip 里解出 xray
curl -fL https://github.com/XTLS/Xray-core/releases/download/v26.10.21/Xray-linux-64.zip -o xray.zip
unzip -o xray.zip xray && sha256sum xray          # 应等于上面 Xray 的 sha256

# Caddy：从 tar.gz 里解出 caddy
curl -fL https://github.com/caddyserver/caddy/releases/download/v2.11.7/caddy_2.11.7_linux_amd64.tar.gz -o caddy.tar.gz
tar xzf caddy.tar.gz caddy && sha256sum caddy     # 应等于上面 Caddy 的 sha256

# Hysteria：下载即最终二进制
curl -fL https://github.com/HyNetworks/hysteria/releases/download/app/v2.14.0/hysteria-linux-amd64 -o hysteria
sha256sum hysteria                                 # 应等于上面 Hysteria 的 sha256
```

## 升级后更新本文件

升级某个二进制后：`/usr/local/bin/<名> version` 记新版本，`sha256sum /usr/local/bin/<名>` 记新哈希，回填上面对应条目。**固定版本长期可用，不要追 latest。**
