#!/usr/bin/env bash
# Hourly start of the jobs of a local install, then says when GitHub was last read: scripts/run_jobs_local.sh
#
# The times come from the database, so they also stand still when the worker is stuck or GitHub has to be
# reconnected, not only when the API is down. With ORRERY_OTLP set they are sent as metrics:
#   orrery_check_last_success_timestamp_seconds    followers, stars and forks (hourly)
#   orrery_traffic_last_success_timestamp_seconds  views and clones (daily)
# The app counts a repo GitHub refuses (App uninstalled, suspended or without its permission) as read. So the
# traffic time is only sent while the newest saved day is at most 2 days older than it.
set -euo pipefail

cd "$(dirname "$0")/.."
api="${ORRERY_API_URL:-http://localhost:8001}"

secret="$(sed -n 's/^CRON_SECRET=//p' backend/.env)"
# Through stdin, so the secret isn't in the process list. The retries cover a boot where the API isn't up yet.
started=0
printf 'X-Cron-Secret: %s' "$secret" |
  curl -fsS --max-time 60 --retry 20 --retry-delay 6 --retry-all-errors -o /dev/null -X POST -H @- "$api/jobs/run" ||
  started=$?

# A check takes a few seconds. A longer one shows up in the next hour's numbers.
sleep "${ORRERY_JOBS_WAIT:-45}"
read -r checked traffic fresh newest < <(docker compose exec -T db sh -c \
  'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -AtF " " -c "SELECT coalesce(extract(epoch FROM min(checked_at))::bigint, 0), coalesce(extract(epoch FROM min(traffic_read_at))::bigint, 0), coalesce((SELECT max(date) FROM traffic_daily) >= (min(traffic_read_at) AT TIME ZONE '"'UTC'"')::date - 2, false), coalesce((SELECT max(date) FROM traffic_daily)::text, '"'none'"') FROM github_accounts"')

metrics=()
[ "$checked" = 0 ] || metrics+=("orrery.check.last_success_timestamp=$checked:s")
[ "$traffic" = 0 ] || [ "$fresh" != t ] || metrics+=("orrery.traffic.last_success_timestamp=$traffic:s")
[ "${#metrics[@]}" = 0 ] || python3 scripts/send_metrics.py "${metrics[@]}" || echo "The metrics were not sent"
echo "GitHub last read $(date -d "@$checked" '+%F %T'), traffic $(date -d "@$traffic" '+%F %T') (newest day $newest)"
[ "$traffic" = 0 ] || [ "$fresh" = t ] || echo "No new traffic days are coming in: check that the GitHub App is still installed" >&2
[ "$started" = 0 ] || { echo "The jobs were not started (curl exit $started)" >&2; exit 1; }
