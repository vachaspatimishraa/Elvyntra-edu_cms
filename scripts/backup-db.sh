#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PGLITE_DIR="${PGLITE_DIR:-$ROOT_DIR/backend/storage/pgdata}"
UPLOAD_DIR="${UPLOAD_DIR:-$ROOT_DIR/backend/storage/uploads}"
BACKUP_DIR="${BACKUP_DIR:-$ROOT_DIR/backups}"
KEEP_DAYS="${KEEP_DAYS:-14}"
TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
STAGE_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

mkdir -p "$BACKUP_DIR"

if [[ -n "${DATABASE_URL:-}" ]]; then
  if ! command -v pg_dump >/dev/null 2>&1; then
    echo "ERROR: pg_dump is required when DATABASE_URL is set." >&2
    exit 1
  fi
  pg_dump --format=custom --no-owner --no-privileges --file="$STAGE_DIR/edu_crm.dump" "$DATABASE_URL"
elif [[ -d "$PGLITE_DIR" ]]; then
  mkdir -p "$STAGE_DIR/pgdata"
  cp -a "$PGLITE_DIR/." "$STAGE_DIR/pgdata/"
else
  echo "ERROR: Neither DATABASE_URL nor PGLITE_DIR ($PGLITE_DIR) exists." >&2
  exit 1
fi

if [[ -d "$UPLOAD_DIR" ]]; then
  mkdir -p "$STAGE_DIR/uploads"
  cp -a "$UPLOAD_DIR/." "$STAGE_DIR/uploads/" 2>/dev/null || true
fi

ARCHIVE_PATH="$BACKUP_DIR/educrm-pg-backup-$TIMESTAMP.tar.gz"
tar -C "$STAGE_DIR" -czf "$ARCHIVE_PATH" .
(
  cd "$BACKUP_DIR"
  sha256sum "$(basename "$ARCHIVE_PATH")" > "$(basename "$ARCHIVE_PATH").sha256"
)

if [[ "$KEEP_DAYS" =~ ^[0-9]+$ ]] && [[ "$KEEP_DAYS" -gt 0 ]]; then
  find "$BACKUP_DIR" -maxdepth 1 -type f \( -name "educrm-pg-backup-*.tar.gz" -o -name "educrm-pg-backup-*.tar.gz.sha256" \) -mtime +"$KEEP_DAYS" -delete
fi

echo "Backup created: $ARCHIVE_PATH"
