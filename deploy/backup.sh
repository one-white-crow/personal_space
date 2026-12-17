#!/usr/bin/env bash
# ============================================================
#  咕嘎管家 · 全量备份脚本（建议每日 cron 执行）
#  备份内容：PostgreSQL、日记图片卷、简历站 /opt/portfolio、服务端配置
#  默认目录：/opt/guga/backups/auto（保留 KEEP_DAYS 天，默认 14）
#
#  手动执行：
#    bash deploy/backup.sh
#  异地副本（可选，OFFSITE_DIR 需是已挂载好的目录：rclone mount / NFS / 另一块盘）：
#    OFFSITE_DIR=/mnt/oss/guga-backup bash deploy/backup.sh
#  定时执行（crontab -e）：
#    0 4 * * * /opt/guga/deploy/backup.sh >> /opt/guga/backups/backup.log 2>&1
# ============================================================
set -euo pipefail

if [ "$(id -u)" != "0" ]; then
  echo "请用 root 运行（需要读取 .env 并访问 Docker 卷）" >&2
  exit 1
fi

cd /opt/guga

BACKUP_DIR="${BACKUP_DIR:-/opt/guga/backups/auto}"
KEEP_DAYS="${KEEP_DAYS:-14}"
UPLOADS_VOLUME="${UPLOADS_VOLUME:-guga_uploads}"
PORTFOLIO_DIR="${PORTFOLIO_DIR:-/opt/portfolio}"
OFFSITE_DIR="${OFFSITE_DIR:-}"
# 复用 db 正在使用的镜像，保证本机已有，不会额外拉镜像
PG_IMAGE="postgres:16-alpine@sha256:721873c34ceb9f8d8fc265984940dc982404c105f19ad51be9fdc5970a6080ea"

TS=$(date +%Y%m%d-%H%M%S)

mkdir -p "$BACKUP_DIR"
umask 077

echo "[backup] $TS 开始备份 -> $BACKUP_DIR"

# 1) 数据库（自定义格式，可用 pg_restore 恢复）
docker compose exec -T db pg_dump -U guga -Fc guga > "$BACKUP_DIR/db-$TS.dump"

# 2) 日记图片（Docker 卷）
if docker volume inspect "$UPLOADS_VOLUME" >/dev/null 2>&1; then
  docker run --rm -v "$UPLOADS_VOLUME":/data:ro -v "$BACKUP_DIR":/backup "$PG_IMAGE" \
    tar czf "/backup/uploads-$TS.tar.gz" -C /data .
  # 容器内写入的文件不受宿主机 umask 影响，单独收紧权限
  chmod 600 "$BACKUP_DIR/uploads-$TS.tar.gz" 2>/dev/null || true
else
  echo "⚠️ 卷 $UPLOADS_VOLUME 不存在，跳过 uploads" >&2
fi

# 3) 简历站静态产物
if [ -d "$PORTFOLIO_DIR" ]; then
  tar czf "$BACKUP_DIR/portfolio-$TS.tar.gz" -C "$(dirname "$PORTFOLIO_DIR")" "$(basename "$PORTFOLIO_DIR")"
fi

# 4) 服务端配置（含 .env 密钥；umask 077 已保证仅 root 可读）
CONF_FILES=""
for f in .env nginx.conf docker-compose.yml deploy/rollback.sh deploy/backup.sh; do
  [ -e "$f" ] && CONF_FILES="$CONF_FILES $f"
done
if [ -n "$CONF_FILES" ]; then
  tar czf "$BACKUP_DIR/config-$TS.tar.gz" $CONF_FILES 2>/dev/null || true
fi

# 5) 本地保留期清理
find "$BACKUP_DIR" -maxdepth 1 -type f -mtime +"$KEEP_DAYS" -delete

# 6) 可选：同步到已挂载的异地目录
if [ -n "$OFFSITE_DIR" ]; then
  if [ -d "$OFFSITE_DIR" ]; then
    cp -a "$BACKUP_DIR"/*-"$TS".* "$OFFSITE_DIR"/
    find "$OFFSITE_DIR" -maxdepth 1 -type f -mtime +"$KEEP_DAYS" -delete
    echo "[backup] 已同步异地目录: $OFFSITE_DIR"
  else
    echo "⚠️ OFFSITE_DIR=$OFFSITE_DIR 不存在或未挂载，跳过异地拷贝" >&2
  fi
fi

echo "[backup] 完成:"
ls -lh "$BACKUP_DIR"/*-"$TS".* 2>/dev/null || true
