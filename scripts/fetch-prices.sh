#!/bin/sh
# Tibber price acquisition; no writes unless --apply.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BIN=${TIBBER_PRICING_BIN:-$HERE/toon-tibber-pricing}
MODE=dry
MODE_SET=no
YEARS=5
TOKEN_FILE=${TOON_DATA_ROOT:-/mnt/data}/tsc/toon-tibber/token
JSON=
HISTORY=
ADJUSTMENT=
. "$HERE/pricing-common.sh"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run|--apply) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE_SET=yes; [ "$1" = --dry-run ] || MODE=apply;;
        --years) [ "$#" -ge 2 ] || fail 'Missing years'; YEARS=$2; shift;;
        --token-file) [ "$#" -ge 2 ] || fail 'Missing token file'; TOKEN_FILE=$2; shift;;
        --json) [ "$#" -ge 2 ] || fail 'Missing response file'; JSON=$2; shift;;
        --history-days) [ "$#" -ge 2 ] || fail 'Missing history days'; HISTORY=$2; shift;;
        --export-adjustment) [ "$#" -ge 2 ] || fail 'Missing adjustment'; ADJUSTMENT=$2; shift;;
        *) fail "Unknown option: $1";;
    esac
    shift
done
case "$HISTORY" in ''|1|2|3|4|5|6|7) ;; *) fail 'History days must be 1..7';; esac
price_init
if [ -z "$HISTORY" ]; then
    QUERY='{"query":"{viewer{homes{currentSubscription{priceInfo(resolution:QUARTER_HOURLY){today{startsAt total energy tax currency} tomorrow{startsAt total energy tax currency}}}}}}"}'
    PARSE=--prices
else
    QUERY='{"query":"{viewer{homes{currentSubscription{priceInfoRange(resolution:QUARTER_HOURLY,last:'"$((HISTORY*96))"'){nodes{startsAt total energy tax currency}}}}}}"}'
    PARSE=--history
fi
if [ -n "$JSON" ]; then
    [ -f "$JSON" ] || fail 'Response file not found'
else
    [ -f "$TOKEN_FILE" ] && [ ! -L "$TOKEN_FILE" ] || fail 'Missing or symlinked token file'
    # Toon 1 BusyBox has ls but may not have the stat applet. Use numeric
    # owner and strict regular-file permissions; reject ambiguous listings.
    owner=$(id -u) || fail 'Cannot determine current user'
    case "$owner" in ''|*[!0-9]*) fail 'Invalid user ID';; esac
    metadata=$(ls -ldn -- "$TOKEN_FILE") || fail 'Cannot inspect token file'
    printf '%s\n' "$metadata" | awk -v owner="$owner" '
        NR==1 && ($1=="-rw-------" || $1=="-r--------") &&
            ("x" $3)==("x" owner) {valid=1}
        END {if (NR!=1 || !valid) exit 1}
    ' || fail 'Token file must be owned by current user with mode 600 or 400'
    [ "$(wc -c < "$TOKEN_FILE")" -le 16384 ] || fail 'Token file too large'
    unset TOKEN
    TOKEN=$(cat "$TOKEN_FILE")
    case "$TOKEN" in ''|*[!a-zA-Z0-9._~-]*) fail 'Invalid token characters';; esac
    # Header travels through stdin, not process argv or logs. No TLS bypass,
    # redirect, proxy, curlrc or verbose flags. Never persist raw responses.
    printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" |
        (ulimit -f 512 && curl -q -fsS --noproxy '*' --config - -m 30 --max-filesize 262144 \
        -H 'Content-Type: application/json' --data "$QUERY" https://api.tibber.com/v1-beta/gql) > "$TMP/api.json" ||
        fail 'Tibber HTTPS request failed; existing prices unchanged'
    unset TOKEN
    JSON=$TMP/api.json
fi
if [ -n "$ADJUSTMENT" ]; then
    "$BIN" "$PARSE" "$JSON" "$ADJUSTMENT" > "$TMP/plan.csv" || fail 'Price response rejected'
else
    "$BIN" "$PARSE" "$JSON" > "$TMP/plan.csv" || fail 'Price response rejected'
fi
# Allow about seven days of historical data plus DST safety, but no
# arbitrary external response can write outside the bounded RRD window.
MAX=$((NOW / 900 * 900 + 199 * 900))
MIN=$((NOW / 900 * 900 - 8 * 86400))
awk -F, -v lo="$MIN" -v hi="$MAX" 'NR>1 && ($1<lo || $1>hi) {bad=1} END{exit bad}' "$TMP/plan.csv" ||
    fail 'Price timestamps outside safe request window'
START=$(awk -F, 'NR==2 {print $1; exit}' "$TMP/plan.csv")
if [ -z "$START" ]; then echo 'No prices available; existing RRD prices unchanged.' >&2; exit 0; fi
END=$(awk -F, 'END{print $1}' "$TMP/plan.csv")
if [ "$MODE" = dry ]; then
    cat "$TMP/plan.csv"
    echo 'Dry run: no RRD samples written.' >&2
    exit 0
fi
price_lock
read_rrd tibber_import_price
plan_rrd tibber_import_price 2
if [ -n "$ADJUSTMENT" ]; then
    read_rrd tibber_export_price
    plan_rrd tibber_export_price 5
fi
write_rrd tibber_import_price 2
if [ -n "$ADJUSTMENT" ]; then write_rrd tibber_export_price 5; fi
echo 'Price reconciliation complete; physical persistence still requires hardware validation.' >&2
