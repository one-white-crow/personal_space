#!/usr/bin/env bash
# ============================================================
#  咕嘎管家回退（Docker Compose）
#  服务器位置：/opt/guga/deploy/rollback.sh（由 CI rsync 自动同步）
#
#  用法：
#    bash deploy/rollback.sh list          看可回退的镜像与备份
#    bash deploy/rollback.sh               后端回退到上一版镜像
#    bash deploy/rollback.sh sha-abc1234   后端回退到指定版本
#    bash deploy/rollback.sh frontend      前端静态文件回退到上一份快照
#    bash deploy/rollback.sh frontend backups/frontend-20261026-153012.tar.gz
# ============================================================
set -euo pipefail

cd /opt/guga
IMAGE="ghcr.io/one-white-crow/personal_space-backend"
TARGET="${1:-}"

health() {
  sleep 3
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if curl -fsS -m 3 http://localhost/api/health >/dev/null 2>&1; then
      echo "✅ 健康检查通过"
      return 0
    fi
    sleep 2
  done
  echo "❌ 健康检查仍未通过，看日志：docker compose logs --tail 80 backend" >&2
  return 1
}

if [ "$TARGET" = "list" ]; then
  echo "可回退的后端镜像（新 → 旧）："
  docker images "$IMAGE" --format '  {{.Tag}}  {{.CreatedSince}}  {{.Size}}' | grep 'sha-' | head -10
  echo
  echo "当前生效：$(cat .current_tag 2>/dev/null || echo '未知（可能是 latest）')"
  echo "上一版    ：$(cat .previous_tag 2>/dev/null || echo '无')"
  echo
  echo "数据库快照："
  ls -1t backups/pre-*.dump 2>/dev/null | head -5 | sed 's/^/  /' || echo "  （无）"
  echo
  echo "前端快照："
  ls -1t backups/frontend-*.tar.gz 2>/dev/null | head -5 | sed 's/^/  /' || echo "  （无）"
  exit 0
fi

if [ "$TARGET" = "frontend" ]; then
  SNAP="${2:-$(ls -1t backups/frontend-*.tar.gz 2>/dev/null | head -1)}"
  [ -n "$SNAP" ] && [ -f "$SNAP" ] || { echo "找不到前端快照，先跑 rollback.sh list 看看" >&2; exit 1; }
  echo "解包前端快照: $SNAP"
  tar xzf "$SNAP" -C /opt/guga
  docker compose exec -T nginx nginx -t
  docker compose exec -T nginx nginx -s reload
  echo "✅ 前端已回退。浏览器需强刷（Ctrl+Shift+R），Service Worker 可能要清一次缓存。"
  exit 0
fi

if [ -z "$TARGET" ]; then
  TARGET="$(cat .previous_tag 2>/dev/null || true)"
  [ -n "$TARGET" ] || { echo "没有 .previous_tag，请直接指定版本：rollback.sh sha-xxxxxxx" >&2; exit 1; }
  echo "未指定版本，回退到上一版: $TARGET"
fi

docker image inspect "$IMAGE:$TARGET" >/dev/null 2>&1 \
  || { echo "本地没有镜像 $IMAGE:$TARGET，执行 docker pull 后再试" >&2; exit 1; }

echo "1/3 用 $TARGET 重启 backend"
IMAGE_TAG="$TARGET" docker compose up -d --no-build backend

echo "2/3 健康检查"
health || exit 1

echo "3/3 记录当前版本"
CUR="$(cat .current_tag 2>/dev/null || true)"
if [ -n "$CUR" ] && [ "$CUR" != "$TARGET" ]; then
  echo "$CUR" > .previous_tag
  echo "    上一版记作: $CUR"
fi
echo "$TARGET" > .current_tag

cat <<EOF

回退完成: $TARGET

数据库没有自动回退。如果这次问题出在表结构变更上，需要手动恢复：
  docker compose stop backend
  docker compose exec -T db pg_restore -U guga -d guga --clean --if-exists < backups/pre-<时间戳>.dump
  docker compose start backend

⚠️  pg_restore 会覆盖当前数据，快照之后的写入会丢。先确认再执行。
EOF
