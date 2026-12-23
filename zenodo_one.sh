#!/bin/bash
# zenodo_one.sh — upload ONE file to a Zenodo draft (new Invenio API).
#
# Flow per file: create entry -> PUT /content (single stream) -> POST /commit.
# If a PUT breaks midway, Zenodo discards the pending entry, so every retry
# re-checks and re-creates the entry first. Only one uploader per file.
#
# Usage: zenodo_one.sh <KEY> <LOCAL_PATH>
# Env:   ZENODO_TOKEN (or ZENODO_TOKEN_FILE, default ~/.zenodo_token)
#        ZENODO_RECORD_ID (required: the numeric id of the draft record)
#        ZENODO_LOG_DIR (default: current dir)
set -u
TOKEN="${ZENODO_TOKEN:-$(cat "${ZENODO_TOKEN_FILE:-$HOME/.zenodo_token}")}"
BASE="https://zenodo.org/api/records/${ZENODO_RECORD_ID:?set ZENODO_RECORD_ID}/draft/files"
AUTH="Authorization: Bearer $TOKEN"
F="$1"; P="$2"
LOG="${ZENODO_LOG_DIR:-.}/zenodo_one_${F}.log"
log(){ echo "[$(date -u +%H:%M:%S)] $*" >> "$LOG"; }
ensure_entry(){
  code=$(curl -s -o /dev/null -w "%{http_code}" -H "$AUTH" "$BASE/$F")
  if [ "$code" != "200" ]; then
    ccode=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE" -H "$AUTH" -H "Content-Type: application/json" -d "[{\"key\":\"$F\"}]")
    log "entry missing (get=$code), create http=$ccode"
  fi
}
log "=== start $F from $P size=$(stat -c %s "$P") ==="
for attempt in $(seq 1 12); do
  ensure_entry
  log "PUT attempt $attempt"
  res=$(curl -s -o "/tmp/put_$F.json" -w "%{http_code} %{speed_upload} %{time_total} %{size_upload}" -T "$P" -X PUT "$BASE/$F/content" -H "$AUTH" -H "Content-Type: application/octet-stream")
  rc=$?
  log "PUT result rc=$rc $res"
  http=$(echo "$res" | awk '{print $1}')
  if [ "$http" = "200" ] || [ "$http" = "201" ]; then
    ccode=$(curl -s -o "/tmp/commit_$F.json" -w "%{http_code}" -X POST "$BASE/$F/commit" -H "$AUTH")
    log "COMMIT http=$ccode"
    if [ "$ccode" = "200" ] || [ "$ccode" = "201" ]; then log "FILE_COMPLETED"; break; fi
  fi
  log "attempt $attempt failed; sleep 15s"
  sleep 15
done
curl -s -H "$AUTH" "$BASE/$F" | python3 -c "
import json,sys
e=json.load(sys.stdin)
print('VERIFY', e.get('key'), '|', e.get('status'), '|', e.get('size'), '|', e.get('checksum'))" >> "$LOG" 2>&1
log "DONE"
