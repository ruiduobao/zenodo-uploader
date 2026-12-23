#!/bin/bash
# zenodo_feeder.sh — keep up to N concurrent uploads running until every
# queued file is 'completed' in the Zenodo draft.
#
# A file is launched only when:
#   (a) it exists locally and (optionally) the FTP server log shows its
#       upload to this machine finished (set FTP_LOG to enable the check),
#   (b) its MD5 matches MD5SUMS (when an entry exists there),
#   (c) it is not already completed in the draft.
#
# Usage: zenodo_feeder.sh <QUEUE_FILE>   (one filename per line)
# Env:   ZENODO_TOKEN / ZENODO_TOKEN_FILE, ZENODO_RECORD_ID (required)
#        UPLOAD_DIR (default ./uploads), MD5SUMS (default $UPLOAD_DIR/MD5SUMS)
#        MAX_PARALLEL (default 6), FTP_LOG (optional), STATE_FILE, LOG_FILE
set -u
TOKEN="${ZENODO_TOKEN:-$(cat "${ZENODO_TOKEN_FILE:-$HOME/.zenodo_token}")}"
BASE="https://zenodo.org/api/records/${ZENODO_RECORD_ID:?set ZENODO_RECORD_ID}/draft/files"
AUTH="Authorization: Bearer $TOKEN"
UPLOAD_DIR="${UPLOAD_DIR:-./uploads}"
MD5FILE="${MD5SUMS:-$UPLOAD_DIR/MD5SUMS}"
LOG="${LOG_FILE:-./zenodo_feeder.log}"
STATE="${STATE_FILE:-./zenodo_feeder_state.txt}"
MAX_PARALLEL="${MAX_PARALLEL:-6}"
touch "$STATE"
log(){ echo "[$(date -u +%H:%M:%S)] $*" >> "$LOG"; }
QUEUE=$(cat "$1")
log "=== feeder started ==="
for cycle in $(seq 1 360); do
  curl -s -H "$AUTH" "$BASE" -o /tmp/feeder_files.json 2>/dev/null
  python3 - <<'PYEOF' > /tmp/feeder_completed.txt 2>/dev/null
import json
try:
    d = json.load(open('/tmp/feeder_files.json'))
    for e in d.get('entries', []):
        if e.get('status') == 'completed':
            print(e['key'])
except Exception:
    pass
PYEOF
  running=$(pgrep -fc "zenodo_one[.]sh" || true); running=${running:-0}
  slots=$((MAX_PARALLEL - running))
  for F in $QUEUE; do
    [ "$slots" -le 0 ] && break
    grep -qx "$F" /tmp/feeder_completed.txt && continue
    grep -qx "LAUNCHED $F" "$STATE" && continue
    grep -qx "BADSUM $F" "$STATE" && continue
    P="$UPLOAD_DIR/$F"
    [ -f "$P" ] || continue
    if [ -n "${FTP_LOG:-}" ]; then
      grep -q "OK UPLOAD: .*\"$P\"" "$FTP_LOG" || continue
    fi
    EXPECT=$(awk -v f="$F" '$2==f {print $1}' "$MD5FILE" 2>/dev/null)
    if [ -n "$EXPECT" ]; then
      LOCAL=$(md5sum "$P" | awk '{print $1}')
      if [ "$LOCAL" != "$EXPECT" ]; then
        log "MD5_MISMATCH $F local=$LOCAL expect=$EXPECT -- will not upload"
        echo "BADSUM $F" >> "$STATE"
        continue
      fi
      log "MD5_OK $F"
    fi
    nohup "$(dirname "$0")/zenodo_one.sh" "$F" "$P" >/dev/null 2>&1 &
    echo "LAUNCHED $F" >> "$STATE"
    log "LAUNCHED $F (slots were $slots)"
    slots=$((slots - 1))
  done
  alldone=1
  for F in $QUEUE; do grep -qx "$F" /tmp/feeder_completed.txt || alldone=0; done
  [ "$alldone" = "1" ] && { log "ALL QUEUE COMPLETED"; break; }
  sleep 60
done
log "=== feeder finished ==="
