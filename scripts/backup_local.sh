#!/usr/bin/env bash
# Daily copy of a local install's database: scripts/backup_local.sh
# The copy is read back and must hold the main tables before older copies are removed.
#
#   ORRERY_BACKUP_DIR    where the copies go (~/backups/orrery)
# A second, encrypted copy for a cloud folder, made when the first three are set:
#   ORRERY_OFFSITE_DIR   where the .age files go
#   ORRERY_OFFSITE_MOUNT the mount point of that folder. Nothing is written while it isn't mounted.
#   ORRERY_AGE_KEY       an age key file. Keep a copy of the key somewhere else: without it those files are useless.
#   ORRERY_OFFSITE_REMOTE  optional, the same folder as an rclone remote (name:path). A mount can answer from its own
#                        cache, so the run then waits until the file read from the remote itself is the same.
# With ORRERY_OTLP set, a run that worked sends orrery_backup_last_success_timestamp_seconds.
#
# Both places keep the newest 30 copies and the first one of each of the last 12 months.
# The GitHub tokens inside are encrypted with ENCRYPTION_KEY from backend/.env, which isn't copied.
# Without that key a restored history is complete, but GitHub has to be reconnected.
#
# Restore into an empty database (first line only for an encrypted copy):
#   age -d -i KEY orrery-DATE.dump.age > orrery-DATE.dump
#   docker compose exec db sh -c 'createdb -U "$POSTGRES_USER" restore_test'
#   docker compose exec -T db sh -c 'pg_restore -U "$POSTGRES_USER" -d restore_test --no-owner' < orrery-DATE.dump
# To use it, stop the API and the hourly timer (it may start the API again), swap the two databases and start both again. The old one stays as before_restore:
#   docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d postgres \
#     -c "ALTER DATABASE $POSTGRES_DB RENAME TO before_restore" -c "ALTER DATABASE restore_test RENAME TO $POSTGRES_DB"'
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

# thin_out FOLDER SUFFIX: removes the copies that are neither recent nor the first of their month.
thin_out() {
  local folder="$1" suffix="$2" copy month
  local -a copies months
  local -A keep=() first=()
  mapfile -t copies < <(find "$folder" -maxdepth 1 -name "orrery-????-??-??$suffix" -printf '%f\n' | sort -r)
  for copy in "${copies[@]:0:keep_daily}"; do keep[$copy]=1; done
  # Newest first, so the last one seen for a month is its first copy.
  for copy in "${copies[@]}"; do first[${copy:7:7}]=$copy; done
  mapfile -t months < <(printf '%s\n' "${!first[@]}" | sort -r | head -n "$keep_monthly")
  for month in "${months[@]}"; do keep[${first[$month]}]=1; done
  for copy in "${copies[@]}"; do
    [ -n "${keep[$copy]:-}" ] || rm -f "$folder/$copy"
  done
  echo "$folder: ${#keep[@]} copies kept"
}

cd "$repo"
mkdir -p "$dest"
name="orrery-$(date +%F).dump"
file="$dest/$name"
offsite=""
trap 'rm -f "$file.part" "$file.list" ${offsite:+"$offsite.part"}' EXIT

docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" --format=custom "$POSTGRES_DB"' \
  >"$file.part" || fail "the database could not be copied"
docker compose exec -T db pg_restore --list <"$file.part" >"$file.list" || fail "the copy can't be read"
# The list is at the start of the file. Only a full read notices a copy that was cut off.
docker compose exec -T db pg_restore -f /dev/null <"$file.part" || fail "the copy is not complete"
for table in users github_accounts repos traffic_daily follower_counts follower_events; do
  grep -q "TABLE DATA public $table " "$file.list" || fail "the copy has no $table table"
done
mv -f "$file.part" "$file"
echo "Saved $file ($(stat -c %s "$file") bytes)"
thin_out "$dest" .dump

if [ -n "${ORRERY_OFFSITE_DIR:-}${ORRERY_OFFSITE_MOUNT:-}${ORRERY_AGE_KEY:-}${ORRERY_OFFSITE_REMOTE:-}" ]; then
  [ -n "${ORRERY_OFFSITE_DIR:-}" ] && [ -n "${ORRERY_OFFSITE_MOUNT:-}" ] && [ -n "${ORRERY_AGE_KEY:-}" ] ||
    fail "ORRERY_OFFSITE_DIR, ORRERY_OFFSITE_MOUNT and ORRERY_AGE_KEY must all be set"
  # Under a mount that is gone there is an empty folder, and a copy written there never leaves the computer.
  mountpoint -q "$ORRERY_OFFSITE_MOUNT" || fail "$ORRERY_OFFSITE_MOUNT is not mounted"
  mkdir -p "$ORRERY_OFFSITE_DIR"
  offsite="$ORRERY_OFFSITE_DIR/$name.age"
  recipient="$(age-keygen -y "$ORRERY_AGE_KEY")" || fail "the age key can't be read"
  age -r "$recipient" -o "$offsite.part" "$file" || fail "the encrypted copy could not be written"
  age -d -i "$ORRERY_AGE_KEY" "$offsite.part" | cmp -s - "$file" || fail "the encrypted copy can't be read back"
  mv -f "$offsite.part" "$offsite"
  if [ -n "${ORRERY_OFFSITE_REMOTE:-}" ]; then
    # Byte by byte, because an older copy of the same day can have the same size.
    until=$((SECONDS + 300))
    while ! timeout 60 rclone cat --retries 1 --contimeout 10s "$ORRERY_OFFSITE_REMOTE/$name.age" 2>"$file.list" |
      cmp -s - "$offsite"; do
      [ "$SECONDS" -lt "$until" ] ||
        fail "$ORRERY_OFFSITE_REMOTE does not have this copy after 5 minutes: $(tail -n 1 "$file.list")"
      sleep 10
    done
  fi
  echo "Saved $offsite${ORRERY_OFFSITE_REMOTE:+, and it is on $ORRERY_OFFSITE_REMOTE}"
  thin_out "$ORRERY_OFFSITE_DIR" .dump.age
fi

# Lets /health/backup answer. The copy is good even when the API is down.
secret="$(sed -n 's/^CRON_SECRET=//p' backend/.env)"
printf 'X-Cron-Secret: %s' "$secret" |
  curl -fsS --max-time 20 -X POST -H @- "${ORRERY_API_URL:-http://localhost:8001}/jobs/backup-saved" ||
  echo "The API was not told about this backup"
python3 scripts/send_metrics.py "orrery.backup.last_success_timestamp=$(date +%s):s" || echo "The metric was not sent"
