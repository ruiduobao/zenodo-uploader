#!/bin/bash
# zenodo_janitor.sh — free local disk safely: for every file that is
# 'completed' in the Zenodo draft, compare the local copy's MD5 with
# Zenodo's checksum; delete the local file only on an exact match.
#
# Env: ZENODO_TOKEN / ZENODO_TOKEN_FILE, ZENODO_RECORD_ID (required)
#      UPLOAD_DIRS (space separated, default ./uploads), LOG_FILE
set -u
TOKEN="${ZENODO_TOKEN:-$(cat "${ZENODO_TOKEN_FILE:-$HOME/.zenodo_token}")}"
BASE="https://zenodo.org/api/records/${ZENODO_RECORD_ID:?set ZENODO_RECORD_ID}/draft/files"
AUTH="Authorization: Bearer $TOKEN"
LOG="${LOG_FILE:-./zenodo_janitor.log}"
log(){ echo "[$(date -u +%H:%M:%S)] $*" >> "$LOG"; }
log "=== janitor started ==="
for cycle in $(seq 1 60); do
  curl -s -H "$AUTH" "$BASE" -o /tmp/jan_files.json
  python3 - <<'PYEOF' > /tmp/jan_todo.txt
import json
try:
    d = json.load(open('/tmp/jan_files.json'))
except Exception:
    raise SystemExit
for e in d.get('entries', []):
    if e.get('status') == 'completed' and e.get('checksum'):
        print(e['key'] + '\t' + e['checksum'].replace('md5:', ''))
PYEOF
  while IFS=$'\t' read -r KEY SUM; do
    [ -z "$KEY" ] && continue
    for DIR in ${UPLOAD_DIRS:-./uploads}; do
      P="$DIR/$KEY"
      if [ -f "$P" ]; then
        LOCAL=$(md5sum "$P" | awk '{print $1}')
        if [ "$LOCAL" = "$SUM" ]; then
          rm -f "$P"
          log "VERIFIED+DELETED $KEY md5=$SUM"
        else
          log "MD5_MISMATCH $KEY local=$LOCAL zenodo=$SUM (kept)"
        fi
      fi
    done
  done < /tmp/jan_todo.txt
  sleep 180
done
log "=== janitor finished ==="
