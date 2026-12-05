#!/usr/bin/env bash
# Fstool 授权服务一键部署（CentOS / RHEL / Alma / Rocky / Ubuntu 通用）
# 用法：bash deploy_license.sh
# 输出：ADMIN_TOKEN / JWT_SECRET（务必抄走），以及本机自检结果

set -euo pipefail

DOMAIN="${DOMAIN:-fstool-lic.duckdns.org}"
PORT="${PORT:-8787}"
DIR=/opt/fstool-license

echo "==> 1/6 安装 Node.js"
if ! command -v node >/dev/null 2>&1; then
  if command -v dnf >/dev/null 2>&1; then
    dnf install -y nodejs >/dev/null
  else
    curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null
    apt-get install -y nodejs >/dev/null
  fi
fi
node -v

echo "==> 2/6 拉取服务端代码"
mkdir -p "$DIR"
curl -fsSL https://raw.githubusercontent.com/Didonb666/tide/main/license-server/server.js -o "$DIR/server.js"
ls -l "$DIR/server.js"

echo "==> 3/6 生成 systemd 服务"
printf '%s\n' \
  '[Unit]' 'Description=Fstool License Server' 'After=network.target' '' \
  '[Service]' 'Type=simple' "WorkingDirectory=$DIR" "Environment=PORT=$PORT" \
  'Environment=HOST=127.0.0.1' "Environment=DATA_FILE=$DIR/data.json" \
  'Environment=ADMIN_TOKEN=CHANGE_ME_ADMIN' 'Environment=JWT_SECRET=CHANGE_ME_SECRET' \
  "ExecStart=$(command -v node) $DIR/server.js" 'Restart=always' 'RestartSec=3' '' \
  '[Install]' 'WantedBy=multi-user.target' > "$DIR/fstool-license.service"

A="$(head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32)"
S="$(head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32)"
sed -i "s/CHANGE_ME_ADMIN/$A/;s/CHANGE_ME_SECRET/$S/" "$DIR/fstool-license.service"

cp "$DIR/fstool-license.service" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now fstool-license
sleep 1
systemctl is-active fstool-license

echo "==> 4/6 安装 Caddy"
if ! command -v caddy >/dev/null 2>&1; then
  if command -v dnf >/dev/null 2>&1; then
    dnf install -y 'dnf-command(copr)' >/dev/null
    dnf copr enable -y @caddy/caddy >/dev/null
    dnf install -y caddy >/dev/null
  else
    apt-get install -y debian-keyring debian-archive-keyring apt-transport-https curl >/dev/null
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
    apt-get update >/dev/null && apt-get install -y caddy >/dev/null
  fi
fi
caddy version | head -n 1

echo "==> 5/6 配置反向代理"
printf '%s\n' "$DOMAIN {" "    reverse_proxy 127.0.0.1:$PORT" "}" > /etc/caddy/Caddyfile
cat /etc/caddy/Caddyfile
systemctl enable --now caddy
systemctl reload caddy || systemctl restart caddy

echo "==> 6/6 本机自检"
sleep 6
curl -s "http://127.0.0.1:$PORT/" || true
echo ""
curl -s "https://$DOMAIN/" || echo "（HTTPS 还没就绪，稍等 20 秒再试）"
echo ""

echo "==================== 请抄走这两行 ===================="
echo "ADMIN_TOKEN=$A"
echo "JWT_SECRET=$S"
echo "======================================================"
