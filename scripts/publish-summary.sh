#!/bin/sh
# Manual year-to-date rollup; no database or config writes.
set -eu
export LC_ALL=C
umask 077
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BIN=${TIBBER_PRICING_BIN:-$HERE/toon-tibber-pricing}
RAM=${TOON_SNAPSHOT_RAM:-/tmp}
URL=http://127.0.0.1/hcb_rrd
MODE=preview
TMP=
LOCK=
fail() { echo "ERROR: $*" >&2; exit 1; }
case "${1:-}" in
    ''|--dry-run) ;;
    --publish) MODE=publish;;
    *) fail 'Usage: sh publish-summary.sh [--dry-run | --publish]';;
esac
[ "$#" -le 1 ] || fail 'Unexpected arguments'
[ -x "$BIN" ] || fail "Missing updated executable: $BIN"
NOW=$(date +%s)
case "$NOW" in ''|*[!0-9]*) fail 'Invalid clock';; esac
[ "${#NOW}" -eq 10 ] || fail 'Invalid clock'
[ -d "$RAM" ] || fail 'Summary RAM directory not found'
available=$(df -k "$RAM" | awk 'END {if ($1!="tmpfs") exit 1; print $(NF-2)}') ||
    fail 'Summary directory is not on tmpfs'
case "$available" in ''|*[!0-9]*) fail 'Cannot determine available RAM space';; esac
[ "$available" -ge 4096 ] || fail 'Need at least 4 MiB free in summary tmpfs'
TARGET=$RAM/toon-tibber-summary.json
cleanup() {
    if [ -n "$TMP" ]; then rm -rf "$TMP"; fi
    if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$RAM/toon-tibber-summary.lock" || fail 'Summary already running or stale lock'
LOCK=$RAM/toon-tibber-summary.lock
if [ "$MODE" = publish ]; then
    [ ! -L "$TARGET" ] && { [ ! -e "$TARGET" ] || [ -f "$TARGET" ]; } ||
        fail 'Summary target is not a regular file'
fi
TMP=$(mktemp -d "$RAM/toon-tibber-summary.XXXXXX") || fail 'Cannot stage summary'
"$BIN" --summary-plan "$NOW" > "$TMP/plan" || fail 'Cannot determine summary range'
: > "$TMP/rows"
clock_check() {
    finished=$(date +%s)
    case "$finished" in ''|*[!0-9]*) fail 'Invalid clock';; esac
    [ "${#finished}" -eq 10 ] && [ "$finished" -ge "$NOW" ] && [ "$((finished-NOW))" -le 900 ] ||
        fail 'Clock changed or summary collection expired; previous summary unchanged'
}
while IFS=' ' read -r START END; do
    for epoch in "$START" "$END"; do
        case "$epoch" in ''|*[!0-9]*) fail 'Invalid summary range';; esac
        [ "${#epoch}" -eq 10 ] || fail 'Invalid summary range length'
    done
    clock_check
    set --
    for logger in import_energy export_energy import_price export_price import_cost export_revenue; do
        file=$TMP/$logger.json
        (ulimit -f 512 && curl -q -fsS --noproxy '*' -m 15 --max-filesize 262144 \
           "$URL?action=getRrdData&loggerName=tibber_$logger&rra=15min&from=$((START-900))&to=$END&nullForNaN=1") > "$file" ||
            fail "Cannot read tibber_$logger; previous summary unchanged"
        set -- "$@" "$file"
    done
    "$BIN" --summary-chunk "$START" "$END" "$@" >> "$TMP/rows" || fail 'Summary chunk rejected'
    # Deliberately pace long scans; no automatic hourly/yearly polling.
    sleep 1
done < "$TMP/plan"
"$BIN" --summary-json "$NOW" "$TMP/rows" > "$TMP/summary.json" || fail 'Summary coverage rejected'
clock_check
size=$(wc -c < "$TMP/summary.json")
[ "$size" -gt 0 ] && [ "$size" -le 8192 ] || fail 'Unexpected summary size'
if [ "$MODE" = publish ]; then
    [ ! -L "$TARGET" ] && { [ ! -e "$TARGET" ] || [ -f "$TARGET" ]; } ||
        fail 'Summary target changed'
    mv -f "$TMP/summary.json" "$TARGET" || fail 'Atomic summary publication failed'
    echo "Summary published: $TARGET (read-only RRD queries)"
else
    cat "$TMP/summary.json"
    echo 'Dry run: no summary published; no RRD writes.' >&2
fi
