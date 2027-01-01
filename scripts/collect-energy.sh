#!/bin/sh
# One-shot collection and backfill; dry-run unless explicitly applying.
set -eu
umask 077
export LC_ALL=C
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BIN=${TIBBER_QUARTER_BIN:-$HERE/toon-tibber-quarter}
URL=http://127.0.0.1/hcb_rrd
MODE=dry
DAYS=7
YEARS=5
fail() { echo "ERROR: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) [ "$MODE" = dry ] || fail 'Conflicting modes';;
        --apply) MODE=apply;;
        --days) [ "$#" -ge 2 ] || fail 'Missing days'; DAYS=$2; shift;;
        --years) [ "$#" -ge 2 ] || fail 'Missing years'; YEARS=$2; shift;;
        *) fail "Unknown option: $1";;
    esac
    shift
done
case "$DAYS" in 1|2|3|4|5|6|7) ;; *) fail 'Days must be 1..7';; esac
case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Years must be 1..10';; esac
[ -x "$BIN" ] || fail "Missing executable: $BIN"
TMP=$(mktemp -d /tmp/tibber-energy.XXXXXX) || fail 'Cannot create work directory'
LOCK=
cleanup() { rm -rf "$TMP"; if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$MODE" = apply ]; then
    # Coordinate with installer/rollback so a running collector cannot race them.
    BASE=${TOON_DATA_ROOT:-/mnt/data}/tsc/toon-tibber
    mkdir "$BASE/rrd-install.lock" || fail 'Installer/collector lock unavailable'
    LOCK=$BASE/rrd-install.lock
    sh "$HERE/rrd-install.sh" --dry-run --years "$YEARS" > "$TMP/preflight" ||
        fail 'RRD installer preflight failed'
    grep -Fxq 'All six loggers already installed and verified; no changes.' "$TMP/preflight" ||
        fail 'All six exact project archives must exist before writes'
fi
# Snapshot UTC clock BEFORE the fetches; don't accidentally include a newly
# closed bin if the two streams were fetched across a boundary.
NOW=$(date +%s)
for logger in elec_delivered_ elec_received_; do
    curl -q -fsS --noproxy '*' -m 15 "$URL?action=getRrdData&loggerName=$logger&rra=5minweek&nullForNaN=1" > "$TMP/$logger.json" ||
        fail "Cannot read native logger: $logger"
    [ "$(wc -c < "$TMP/$logger.json" | tr -d '[:space:]')" -le 262144 ] ||
        fail "Unexpectedly large native response: $logger"
done
"$BIN" "$TMP/elec_delivered_.json" "$TMP/elec_received_.json" "$NOW" "$DAYS" > "$TMP/quarters.csv" ||
    fail 'Invalid native readings; no writes'
# The CSV START epoch is also the Tibber startsAt key, not the native end label.
# Small GET batches avoid large request targets on the embedded HTTP server.
# All planning completes before the first write.
for column in 3 4; do
    awk -F, -v c="$column" '
      NR>1 && $c!="" {
        if (n==0) printf "{";
        else printf ",";
        printf "\"%s\":%s",$1,$c;
        if (++n==12) { print "}"; n=0 }
      }
      END { if (n) print "}" }
    ' "$TMP/quarters.csv" > "$TMP/batch.$column"
done
awk -F, 'NR>1 { slots++; if ($3!="") { a++; ai+=$3 }; if ($4!="") { b++; bi+=$4 } }
 END { printf "Slots checked: %d; import: %d valid, %.0f Wh; export: %d valid, %.0f Wh\n",slots,a,ai,b,bi;
 printf "Missing slots: import %d, export %d\n",slots-a,slots-b }' "$TMP/quarters.csv" >&2
if [ "$MODE" = dry ]; then
    cat "$TMP/quarters.csv"
    echo 'Dry run: no RRD samples written.' >&2
    exit 0
fi
for column in 3 4; do
    case "$column" in 3) logger=tibber_import_energy;; 4) logger=tibber_export_energy;; esac
    while IFS= read -r samples; do
        # A failed/uncertain response is not retried automatically.
        curl -q -fsS --noproxy '*' -m 15 --get --data-urlencode action=setRrdData \
            --data-urlencode "loggerName=$logger" --data-urlencode rra=15min \
            --data-urlencode "samples=$samples" "$URL" > "$TMP/result" ||
            fail "Write outcome uncertain for $logger; inspect before retrying"
        [ "$(tr -d '[:space:]' < "$TMP/result")" = '{"result":"ok"}' ] ||
            fail "RRD write rejected for $logger; previous batches may have succeeded"
    done < "$TMP/batch.$column"
done
echo 'Energy writes acknowledged. Readback and full persistence validation are still required.'
