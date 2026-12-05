#!/usr/bin/env bash
# Fstool 节点一键部署：Xray + VLESS + REALITY（TCP 443）
#
# 用法（root）：
#   curl -fsSL https://raw.githubusercontent.com/Didonb666/tide/main/scripts/deploy_node.sh | bash
#
# 参数（可选，环境变量）：
#   PORT=443         监听端口
#   DEST=www.samsung.com:443   REALITY 伪装目标
#   SNI=www.samsung.com        伪装域名（与 DEST 一致）
#
# 脚本末尾会打印一条 vless:// 链接，直接导入客户端即可。

set -euo pipefail

PORT="${PORT:-443}"
DEST="${DEST:-www.samsung.com:443}"
SNI="${SNI:-www.samsung.com}"

echo "==> 安装 Xray"
if ! command -v xray >/dev/null 2>&1; then
  bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install >/dev/null
fi
xray version | head -n 1

echo "==> 生成密钥"
UUID="$(cat /proc/sys/kernel/random/uuid)"
KEYS="$(xray x25519)"
PRIV="$(echo "$KEYS" | awk '/Private/{print $NF}')"
PUB="$(echo "$KEYS" | awk '/Public/{print $NF}')"
SHORT="$(openssl rand -hex 8)"
[ -z "$PRIV" ] && { echo "x25519 生成失败"; exit 1; }

echo "==> 写配置"
mkdir -p /usr/local/etc/xray
cat >/usr/local/etc/xray/config.json <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "listen": "0.0.0.0",
      "port": ${PORT},
      "protocol": "vless",
      "settings": {
        "clients": [ { "id": "${UUID}", "flow": "xtls-rprx-vision" } ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "${DEST}",
          "serverNames": [ "${SNI}" ],
          "privateKey": "${PRIV}",
          "shortIds": [ "${SHORT}" ]
        }
      },
      "sniffing": { "enabled": true, "destOverride": [ "http", "tls", "quic" ] }
    }
  ],
  "outbounds": [ { "protocol": "freedom", "tag": "direct" } ]
}
JSON

xray -test -config /usr/local/etc/xray/config.json

echo "==> 启动服务"
systemctl enable xray >/dev/null 2>&1 || true
systemctl restart xray
sleep 1
systemctl is-active xray

IP="$(curl -s4 --max-time 8 https://api.ipify.org || echo '你的服务器IP')"
LINK="vless://${UUID}@${IP}:${PORT}?encryption=none&security=reality&sni=${SNI}&fp=safari&pbk=${PUB}&sid=${SHORT}&type=tcp&flow=xtls-rprx-vision#Fstool-${IP}"

echo ""
echo "================ 复制下面这一整行 ================"
echo "$LINK"
echo "=================================================="
echo ""
echo "端口 ${PORT} 需要放行（cloud 安全组 / firewalld）。"
