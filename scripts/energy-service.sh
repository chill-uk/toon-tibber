#!/bin/sh
# Foreground scheduler + persistent checkpoint. No init changes by itself.
set -eu
umask 077
export LC_ALL=C
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BASE=${TOON_DATA_ROOT:-/mnt/data}/tsc/toon-tibber
STATE=$BASE/energy.checkpoint
LOCK=
MODE=dry
RUN=once
YEARS=5
fail() { echo "ERROR: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --once) RUN=once;;
        --run) RUN=loop;;
        --apply) MODE=apply;;
        --years) [ "$#" -ge 2 ] || fail 'Missing years'; YEARS=$2; shift;;
        *) fail "Unknown option: $1";;
    esac
    shift
done
case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Years must be 1..10';; esac
[ "$RUN" = once ] || [ "$MODE" = apply ] || fail 'Continuous mode requires --apply'
valid_epoch() {
    case "$1" in ''|0*|*[!0-9]*) return 1;; esac
    [ "${#1}" -le 10 ] && [ "$1" -ge 1577836800 ] && [ "$1" -lt 2147483647 ]
}
if [ "$MODE" = apply ]; then
    # This separate volatile lock protects checkpoint updates. The collector
    # also acquires the native installer lock for each actual write.
    [ -d "$BASE" ] || fail 'Installer state directory not found'
    mkdir /tmp/toon-tibber-energy-service.lock || fail 'Service already running or stale service lock'
    LOCK=/tmp/toon-tibber-energy-service.lock
fi
cleanup() { if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run_once() {
    now=$(date +%s)
    valid_epoch "$now" || { echo 'Clock not ready; collection skipped' >&2; return 1; }
    end=$(((now - 120) / 900 * 900))
    set -- --days 7 --years "$YEARS"
    if [ -f "$STATE" ]; then
        last=$(cat "$STATE")
        valid_epoch "$last" && [ "$((last % 900))" -eq 0 ] || {
            echo 'Invalid checkpoint; investigate before continuing' >&2; return 1;
        }
        if [ "$last" -gt "$end" ]; then
            echo 'Clock moved backwards; collection deferred' >&2; return 1
        fi
        if [ "$last" -eq "$end" ]; then
            [ "$RUN" = loop ] || echo 'Already verified current completed interval.'
            return 0
        fi
        # Revisit the previous four quarters to pick up late meter readings.
        # The collector clips this to its native seven-day source window.
        since=$((last - 3600))
        if [ "$((end - last))" -gt 604800 ]; then
            echo 'WARNING: downtime exceeds native archive retention; older gaps cannot be recovered' >&2
        fi
        set -- "$@" --since "$since"
    fi
    if [ "$MODE" = dry ]; then
        sh "$HERE/collect-energy.sh" --dry-run "$@"
        return $?
    fi
    # No checkpoint advance on uncertain writes, invalid input, or failed readback.
    # A subsequent pass reads current stored values first, then writes only changes.
    output=$(sh "$HERE/collect-energy.sh" --apply "$@") || {
        printf '%s\n' "$output" >&2
        return 1
    }
    printf '%s\n' "$output"
    verified=$(printf '%s\n' "$output" | awk '/^Verified through epoch [0-9]+$/ { print $4 }')
    valid_epoch "$verified" && [ "$((verified % 900))" -eq 0 ] &&
        [ "$verified" -ge "$end" ] || { echo 'Invalid verification checkpoint' >&2; return 1; }
    tmp=$(mktemp "$BASE/energy.checkpoint.XXXXXX") || return 1
    if ! printf '%s\n' "$verified" > "$tmp" || ! mv -f "$tmp" "$STATE"; then
        rm -f "$tmp"
        return 1
    fi
    echo "Checkpoint: $verified"
}
if [ "$RUN" = once ]; then
    run_once
    exit $?
fi
while :; do
    if ! run_once; then
        echo 'Collection failed; checkpoint unchanged; retrying after 60 seconds' >&2
    fi
    sleep 60
done
