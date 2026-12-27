#!/usr/bin/env bash
# Daily copy of a local install's database to a folder on this computer: scripts/backup_local.sh
# The copy is read back and must hold the main tables before older copies are removed.
#
# Keeps the newest 30 copies and the first one of each of the last 12 months.
# The GitHub tokens inside are encrypted with ENCRYPTION_KEY from backend/.env, which isn't copied.
# Without that key a restored history is complete, but GitHub has to be reconnected.
#
# Restore into an empty database:
#   docker compose exec db sh -c 'createdb -U "$POSTGRES_USER" restore_test'
#   docker compose exec -T db sh -c 'pg_restore -U "$POSTGRES_USER" -d restore_test --no-owner' < FILE
set -euo pipefail
umask 077

repo="$(cd "$(dirname "$0")/.." && pwd)"
dest="${ORRERY_BACKUP_DIR:-$HOME/backups/orrery}"
keep_daily=30
keep_monthly=12

fail() {
  echo "Backup failed: $1" >&2
  exit 1
}

cd "$repo"
mkdir -p "$dest"
file="$dest/orrery-$(date +%F).dump"
trap 'rm -f "$file.part" "$file.list"' EXIT

docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" --format=custom "$POSTGRES_DB"' \
  >"$file.part" || fail "the database could not be copied"
docker compose exec -T db pg_restore --list <"$file.part" >"$file.list" || fail "the copy can't be read"
for table in users github_accounts repos traffic_daily follower_counts follower_events; do
  grep -q "TABLE DATA public $table " "$file.list" || fail "the copy has no $table table"
done
mv -f "$file.part" "$file"

mapfile -t copies < <(find "$dest" -maxdepth 1 -name 'orrery-????-??-??.dump' -printf '%f\n' | sort -r)
declare -A keep=() first=()
for copy in "${copies[@]:0:keep_daily}"; do keep[$copy]=1; done
# Newest first, so the last one seen for a month is its first copy.
for copy in "${copies[@]}"; do first[${copy:7:7}]=$copy; done
mapfile -t months < <(printf '%s\n' "${!first[@]}" | sort -r | head -n "$keep_monthly")
for month in "${months[@]}"; do keep[${first[$month]}]=1; done
for copy in "${copies[@]}"; do
  [ -n "${keep[$copy]:-}" ] || rm -f "$dest/$copy"
done

# Lets /health/backup answer. The copy is good even when the API is down.
secret="$(sed -n 's/^CRON_SECRET=//p' backend/.env)"
printf 'X-Cron-Secret: %s' "$secret" |
  curl -fsS --max-time 20 -X POST -H @- http://localhost:8001/jobs/backup-saved ||
  echo "The API was not told about this backup"
echo "Saved $file ($(stat -c %s "$file") bytes), ${#keep[@]} copies kept"
