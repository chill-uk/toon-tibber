#!/bin/sh
# Recalculate variable quarter-hour energy costs from stored Wh and tariffs.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BIN=${TIBBER_PRICING_BIN:-$HERE/toon-tibber-pricing}
MODE=dry
MODE_SET=no
DAYS=7
YEARS=5
FROM=
TO=
. "$HERE/pricing-common.sh"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run|--apply) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE_SET=yes; [ "$1" = --dry-run ] || MODE=apply;;
        --years) [ "$#" -ge 2 ] || fail 'Missing years'; YEARS=$2; shift;;
        --days) [ "$#" -ge 2 ] || fail 'Missing days'; DAYS=$2; shift;;
        --from) [ "$#" -ge 2 ] || fail 'Missing from epoch'; FROM=$2; shift;;
        --to) [ "$#" -ge 2 ] || fail 'Missing to epoch'; TO=$2; shift;;
        *) fail "Unknown option: $1";;
    esac
    shift
done
case "$DAYS" in 1|2|3|4|5|6|7) ;; *) fail 'Days must be 1..7';; esac
price_init
# Quarter start keys; only slots ending at least 120 seconds ago.
END=$(((NOW-120)/900*900-900))
START=$((END-(DAYS*96-1)*900))
# Explicit [from,to) replay for older, retained energy and tariff history.
if [ -n "$FROM" ] || [ -n "$TO" ]; then
    for boundary in "$FROM" "$TO"; do
        case "$boundary" in ''|0*|*[!0-9]*) fail 'Invalid explicit boundary';; esac
        [ "${#boundary}" -le 10 ] && [ "$boundary" -ge 1577836800 ] &&
            [ "$boundary" -le "$((END+900))" ] && [ "$((boundary%900))" -eq 0 ] ||
            fail 'Invalid or future explicit boundary'
    done
    [ "$FROM" -lt "$TO" ] && [ "$((TO-FROM))" -le 604800 ] || fail 'Explicit range must be positive and at most seven days'
    START=$FROM; END=$((TO-900))
fi
oldest=$((NOW / 900 * 900 - (YEARS * 366 * 96 - 2) * 900))
[ "$START" -ge "$oldest" ] && [ "$START" -ge 1577836800 ] || fail 'Requested settlement range exceeds retention'
if [ "$MODE" = apply ]; then price_lock; fi
for source in import_energy export_energy import_price export_price; do
    read_rrd "tibber_$source"
done
"$BIN" --settle "$TMP/tibber_import_energy.json" "$TMP/tibber_export_energy.json" \
    "$TMP/tibber_import_price.json" "$TMP/tibber_export_price.json" > "$TMP/plan.csv" ||
    fail 'Invalid settlement inputs'
if [ "$MODE" = dry ]; then
    cat "$TMP/plan.csv"
    echo 'Dry run: no RRD samples written.' >&2
    exit 0
fi
read_rrd tibber_import_cost
plan_rrd tibber_import_cost 2
read_rrd tibber_export_revenue
plan_rrd tibber_export_revenue 3
write_rrd tibber_import_cost 2
write_rrd tibber_export_revenue 3
echo 'Settlement reconciliation complete.' >&2
