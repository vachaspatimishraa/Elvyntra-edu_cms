#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <path-to-educrm-pg-backup.tar.gz> [--yes]" >&2
  exit 1
fi

ARCHIVE_PATH="$1"
CONFIRM_FLAG="${2:-}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PGLITE_DIR="${PGLITE_DIR:-$ROOT_DIR/backend/storage/pgdata}"
UPLOAD_DIR="${UPLOAD_DIR:-$ROOT_DIR/backend/storage/uploads}"

if [[ ! -f "$ARCHIVE_PATH" ]]; then
  echo "ERROR: Backup archive not found: $ARCHIVE_PATH" >&2
  exit 1
fi

if [[ "$CONFIRM_FLAG" != "--yes" ]]; then
  echo "Refusing to overwrite live storage without --yes. Stop the backend service first, then run:" >&2
  echo "  $0 $ARCHIVE_PATH --yes" >&2
  exit 1
fi

if [[ -f "${ARCHIVE_PATH}.sha256" ]]; then
  (
    cd "$(dirname "$ARCHIVE_PATH")"
    sha256sum -c "$(basename "$ARCHIVE_PATH").sha256"
  )
fi

STAGE_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

tar -C "$STAGE_DIR" -xzf "$ARCHIVE_PATH"

if [[ -f "$STAGE_DIR/edu_crm.dump" ]]; then
  if [[ -z "${DATABASE_URL:-}" ]] || ! command -v pg_restore >/dev/null 2>&1; then
    echo "ERROR: DATABASE_URL and pg_restore are required to restore a PostgreSQL dump archive." >&2
    exit 1
  fi
  pg_restore --clean --if-exists --no-owner --no-privileges --dbname="$DATABASE_URL" "$STAGE_DIR/edu_crm.dump"
elif [[ -d "$STAGE_DIR/pgdata" ]]; then
  rm -rf "$PGLITE_DIR"
  mkdir -p "$PGLITE_DIR"
  cp -a "$STAGE_DIR/pgdata/." "$PGLITE_DIR/"
else
  echo "ERROR: Invalid backup archive; missing edu_crm.dump or pgdata." >&2
  exit 1
fi

rm -rf "$UPLOAD_DIR"
mkdir -p "$UPLOAD_DIR"
if [[ -d "$STAGE_DIR/uploads" ]]; then
  cp -a "$STAGE_DIR/uploads/." "$UPLOAD_DIR/" 2>/dev/null || true
fi

echo "Restore completed successfully."
