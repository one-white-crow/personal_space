#!/usr/bin/env bash
# ============================================================
#  咕嘎管家 · 新服务器一次性初始化（幂等，可重复执行）
#  做四件事：装 Docker/rsync、建目录骨架、可选装 Cloudflare Tunnel、
#           打印剩下的人工步骤。
#
#  用法（在本地仓库根目录执行，脚本经 stdin 送到服务器，无需先 scp）：
#    ssh root@<服务器IP> 'bash -s' < deploy/bootstrap.sh
#
#  可选：顺手安装 Cloudflare Tunnel（token 从 Cloudflare One 面板复制）
#    ssh root@<服务器IP> 'CLOUDFLARE_TUNNEL_TOKEN=<TOKEN> bash -s' < deploy/bootstrap.sh
# ============================================================
set -euo pipefail

if [ "$(id -u)" != "0" ]; then
  echo "请用 root 运行" >&2
  exit 1
fi

echo "== 1/4 安装基础软件 =="
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | bash -s -- --mirror Aliyun
fi
systemctl enable --now docker
apt-get update -y
apt-get install -y curl rsync tar ca-certificates

echo "== 2/4 创建目录骨架 =="
mkdir -p /opt/guga/backups /opt/portfolio

echo "== 3/4 配置 Cloudflare Tunnel（可选）=="
if [ -n "${CLOUDFLARE_TUNNEL_TOKEN:-}" ]; then
  if ! command -v cloudflared >/dev/null 2>&1; then
    mkdir -p --mode=0755 /usr/share/keyrings
    curl -fsSL https://pkg.cloudflare.com/cloudflare-public-v2.gpg -o /usr/share/keyrings/cloudflare-public-v2.gpg
    echo 'deb [signed-by=/usr/share/keyrings/cloudflare-public-v2.gpg] https://pkg.cloudflare.com/cloudflared any main' \
      > /etc/apt/sources.list.d/cloudflared.list
    apt-get update -y
    apt-get install -y cloudflared
  fi
  if ! systemctl is-active --quiet cloudflared; then
    cloudflared service install "$CLOUDFLARE_TUNNEL_TOKEN"
  fi
  systemctl is-active --quiet cloudflared && echo "cloudflared 运行中"
else
  echo "未提供 CLOUDFLARE_TUNNEL_TOKEN，跳过隧道安装（可稍后手动 cloudflared service install <TOKEN>）"
fi

echo "== 4/4 服务器侧初始化完成，剩余人工步骤 =="
cat <<'EOF'
1) 在 GitHub 仓库 Settings → Secrets and variables → Actions 配置：
   SERVER_HOST / SERVER_USER / SERVER_SSH_KEY
   PGPASSWORD / JWT_SECRET（必填）
   SERVER_PORT（默认 22，可省）
   SMTP_HOST / SMTP_PORT / SMTP_USER / SMTP_PASS / SMTP_FROM（可选，邮箱验证码）
2) 推送 main 分支（或手动触发 Deploy to Server workflow）完成首次部署。
3) 在 Cloudflare One → Networks → Tunnels → Routes 新增两条 Published application：
   - 子域留空 + 域名 hongshenyu.dpdns.org   → HTTP  http://localhost:80
   - 子域 me   + 域名 hongshenyu.dpdns.org   → HTTP  http://localhost:80
4) 若有旧备份，按 docs/服务器重建手册.md 的「恢复数据」恢复数据库 / uploads / 简历站。
5) 验证：
   curl -fsS https://hongshenyu.dpdns.org/api/health
   curl -fsSI https://me.hongshenyu.dpdns.org/
EOF
