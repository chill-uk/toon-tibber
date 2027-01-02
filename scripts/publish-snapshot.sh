#!/bin/sh
# Bounded, read-only view of the existing Tibber RRDs. No installer or writes.
set -eu
export LC_ALL=C
umask 077
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BIN=${TIBBER_PRICING_BIN:-$HERE/toon-tibber-pricing}
RAM=${TOON_SNAPSHOT_RAM:-/tmp}
URL=http://127.0.0.1/hcb_rrd
HISTORY=7
MODE=preview
MODE_SET=no
TMP=
LOCK=
fail() { echo "ERROR: $*" >&2; exit 1; }
usage() { echo 'Usage: sh publish-snapshot.sh [--dry-run | --publish] [--history-days 0..7]'; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run|--publish)
            [ "$MODE_SET" = no ] || fail 'Conflicting modes'
            MODE_SET=yes
            [ "$1" = --dry-run ] || MODE=publish;;
        --history-days) [ "$#" -ge 2 ] || fail 'Missing history days'; HISTORY=$2; shift;;
        --help) usage; exit 0;;
        *) fail "Unknown option: $1";;
    esac
    shift
done
case "$HISTORY" in 0|1|2|3|4|5|6|7) ;; *) fail 'History days must be 0..7';; esac
[ -x "$BIN" ] || fail "Missing updated executable: $BIN"
NOW=$(date +%s)
range=$("$BIN" --snapshot-range "$NOW" "$HISTORY") || fail 'Cannot determine snapshot range'
# Only numeric epoch values produced by our parser; no eval.
IFS=' ' read -r START COMPLETED PRICE_END <<EOF_RANGE
$range
EOF_RANGE
for epoch in "$START" "$COMPLETED" "$PRICE_END"; do
    case "$epoch" in ''|*[!0-9]*) fail 'Invalid snapshot range';; esac
    [ "${#epoch}" -eq 10 ] || fail 'Invalid snapshot range length'
done
# Refuse to stage even a preview on flash. Same tmpfs as final destination.
[ -d "$RAM" ] || fail 'Snapshot RAM directory not found'
available=$(df -k "$RAM" | awk 'END {if ($1!="tmpfs") exit 1; print $(NF-2)}') ||
    fail 'Snapshot directory is not on tmpfs'
case "$available" in ''|*[!0-9]*) fail 'Cannot determine available RAM space';; esac
[ "$available" -ge 4096 ] || fail 'Need at least 4 MiB free in snapshot tmpfs'
TARGET=$RAM/toon-tibber-live.json
cleanup() {
    if [ -n "$TMP" ]; then rm -rf "$TMP"; fi
    if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$MODE" = publish ]; then
    [ ! -L "$TARGET" ] && { [ ! -e "$TARGET" ] || [ -f "$TARGET" ]; } ||
        fail 'Snapshot target is not a regular file'
    mkdir "$RAM/toon-tibber-snapshot.lock" || fail 'Snapshot publisher already running or stale lock'
    LOCK=$RAM/toon-tibber-snapshot.lock
fi
TMP=$(mktemp -d "$RAM/toon-tibber-snapshot.XXXXXX") || fail 'Cannot stage snapshot'
set --
for logger in import_energy export_energy import_price export_price import_cost export_revenue; do
    case "$logger" in
        import_price|export_price) END=$PRICE_END;;
        *) END=$COMPLETED;;
    esac
    if [ "$END" -lt "$START" ]; then
        set -- "$@" -
        continue
    fi
    file=$TMP/$logger.json
    # Native API's from is exclusive, to inclusive. Never request open/future
    # energy or settlement bins. All six responses validated before output.
    (ulimit -f 512 && curl -q -fsS --noproxy '*' -m 15 --max-filesize 262144 \
        "$URL?action=getRrdData&loggerName=tibber_$logger&rra=15min&from=$((START-900))&to=$END&nullForNaN=1") > "$file" ||
        fail "Cannot read tibber_$logger; previous snapshot unchanged"
    set -- "$@" "$file"
done
"$BIN" --snapshot "$NOW" "$HISTORY" "$@" > "$TMP/snapshot.json" ||
    fail 'RRD data rejected; previous snapshot unchanged'
size=$(wc -c < "$TMP/snapshot.json")
[ "$size" -gt 0 ] && [ "$size" -le 200000 ] || fail 'Unexpected snapshot size'
finished=$(date +%s)
case "$finished" in ''|*[!0-9]*) fail 'Invalid clock';; esac
[ "${#finished}" -eq 10 ] && [ "$finished" -ge "$NOW" ] && [ "$((finished-NOW))" -le 120 ] ||
    fail 'Clock changed or snapshot collection expired'
if [ "$MODE" = preview ]; then
    cat "$TMP/snapshot.json"
    echo 'Dry run: no snapshot published; no RRD writes.' >&2
else
    # Same-filesystem rename, no partial reader-visible output.
    [ ! -L "$TARGET" ] && { [ ! -e "$TARGET" ] || [ -f "$TARGET" ]; } ||
        fail 'Snapshot target changed'
    mv -f "$TMP/snapshot.json" "$TARGET" || fail 'Atomic snapshot publication failed'
    echo "Snapshot published: $TARGET (read-only RRD queries)"
fi
