#!/bin/sh
# One-shot collection and backfill; dry-run unless explicitly applying.
set -eu
umask 077
export LC_ALL=C
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BIN=${TIBBER_QUARTER_BIN:-$HERE/toon-tibber-quarter}
URL=http://127.0.0.1/hcb_rrd
MODE=dry
MODE_SET=no
DAYS=7
YEARS=5
SINCE=
SOURCE=native
FROM=
TO=
fail() { echo "ERROR: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE_SET=yes;;
        --apply) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE=apply; MODE_SET=yes;;
        --days) [ "$#" -ge 2 ] || fail 'Missing days'; DAYS=$2; shift;;
        --years) [ "$#" -ge 2 ] || fail 'Missing years'; YEARS=$2; shift;;
        --since) [ "$#" -ge 2 ] || fail 'Missing since epoch'; SINCE=$2; shift;;
        --source) [ "$#" -ge 2 ] || fail 'Missing source'; SOURCE=$2; shift;;
        --from) [ "$#" -ge 2 ] || fail 'Missing from epoch'; FROM=$2; shift;;
        --to) [ "$#" -ge 2 ] || fail 'Missing to epoch'; TO=$2; shift;;
        *) fail "Unknown option: $1";;
    esac
    shift
done
case "$DAYS" in 1|2|3|4|5|6|7) ;; *) fail 'Days must be 1..7';; esac
case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Years must be 1..10';; esac
case "$SOURCE" in native|counters) ;; *) fail 'Source must be native or counters';; esac
[ -x "$BIN" ] || fail "Missing executable: $BIN"
# Snapshot UTC clock BEFORE the fetches. Stay within signed 32-bit ash time.
NOW=$(date +%s)
case "$NOW" in ''|*[!0-9]*) fail 'Invalid clock';; esac
[ "$NOW" -ge 1577836800 ] && [ "$NOW" -lt 2147483647 ] || fail 'Clock outside supported range'
END=$(((NOW - 120) / 900 * 900))
START=$(((NOW - DAYS * 86400 + 899) / 900 * 900))
if [ -n "$FROM" ] || [ -n "$TO" ]; then
    [ "$SOURCE" = counters ] && [ -z "$SINCE" ] || fail 'Explicit ranges require counter source without --since'
    for boundary in "$FROM" "$TO"; do
        case "$boundary" in ''|0*|*[!0-9]*) fail 'Invalid explicit boundary';; esac
        [ "${#boundary}" -le 10 ] && [ "$boundary" -ge 1577836800 ] && [ "$boundary" -le "$END" ] &&
            [ "$((boundary % 900))" -eq 0 ] || fail 'Invalid or future explicit boundary'
    done
    [ "$FROM" -lt "$TO" ] && [ "$((TO - FROM))" -le 604800 ] || fail 'Explicit range must be positive and at most seven days'
    START=$FROM; END=$TO
fi
if [ "$SOURCE" = counters ]; then
    # Keep one conservative boundary inside the oldest retained bin;
    # the native archive's latest bin may be future-labelled/in progress.
    oldest=$((NOW / 900 * 900 - (YEARS * 366 * 96 - 2) * 900))
    [ "$START" -ge "$oldest" ] && [ "$START" -ge 1577836800 ] || fail 'Requested counter range exceeds retention'
fi
if [ -n "$SINCE" ]; then
    case "$SINCE" in 0*|*[!0-9]*) fail 'Invalid since epoch';; esac
    [ "${#SINCE}" -le 10 ] && [ "$SINCE" -le "$END" ] && [ "$((SINCE % 900))" -eq 0 ] || fail 'Invalid since boundary'
    if [ "$SINCE" -gt "$START" ]; then START=$SINCE; fi
fi
[ "$START" -lt "$END" ] || fail 'No completed slots in requested range'
TMP=$(mktemp -d /tmp/tibber-energy.XXXXXX) || fail 'Cannot create work directory'
LOCK=
cleanup() { rm -rf "$TMP"; if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$MODE" = apply ]; then
    BASE=${TOON_DATA_ROOT:-/mnt/data}/tsc/toon-tibber
    mkdir "$BASE/rrd-install.lock" || fail 'Installer/collector lock unavailable'
    LOCK=$BASE/rrd-install.lock
    sh "$HERE/rrd-install.sh" --dry-run --years "$YEARS" > "$TMP/preflight" ||
        fail 'RRD installer preflight failed'
    grep -Fxq 'All six loggers already installed and verified; no changes.' "$TMP/preflight" ||
        fail 'All six exact project archives must exist before writes'
fi
if [ "$SOURCE" = counters ]; then
    sh "$HERE/rrd-install.sh" --native-counters --dry-run --years "$YEARS" > "$TMP/counter-preflight" ||
        fail 'Native counter preflight failed'
    grep -Fxq 'Both native counter loggers already installed and verified; no changes.' "$TMP/counter-preflight" ||
        fail 'Both exact native counter archives must exist'
fi
get_rrd() {
    # Native API returns (from,to]; subtract one bin to include the first key.
    logger=$1; rra=$2; from=$3; to=$4; dest=$5
    curl -q -fsS --noproxy '*' -m 15 "$URL?action=getRrdData&loggerName=$logger&rra=$rra&from=$from&to=$to&nullForNaN=1" > "$dest" ||
        fail "Cannot read logger: $logger"
    [ "$(wc -c < "$dest" | tr -d '[:space:]')" -le 262144 ] ||
        fail "Unexpectedly large response: $logger"
}
if [ "$SOURCE" = counters ]; then
    for logger in tibber_import_counter tibber_export_counter; do
        get_rrd "$logger" 15min "$((START - 900))" "$END" "$TMP/$logger.json"
    done
    "$BIN" --counters "$TMP/tibber_import_counter.json" "$TMP/tibber_export_counter.json" "$NOW" "$START" "$END" > "$TMP/quarters.csv" ||
        fail 'Invalid native counter readings; no writes'
else
    for logger in elec_delivered_ elec_received_; do
        get_rrd "$logger" 5minweek "$((START - 300))" "$END" "$TMP/$logger.json"
    done
    "$BIN" "$TMP/elec_delivered_.json" "$TMP/elec_received_.json" "$NOW" "$DAYS" "$START" > "$TMP/quarters.csv" ||
        fail 'Invalid native readings; no writes'
fi
awk -F, 'NR>1 { slots++; if ($3!="") { a++; ai+=$3 }; if ($4!="") { b++; bi+=$4 } }
 END { printf "Slots checked: %d; import: %d valid, %.0f Wh; export: %d valid, %.0f Wh\n",slots,a,ai,b,bi;
 printf "Missing slots: import %d, export %d\n",slots-a,slots-b }' "$TMP/quarters.csv" >&2
# Read exact production range before any writes. Refuse responses that don't
# contain precisely every requested quarter start (including nulls).
read_stored() {
    col=$1
    case "$col" in 3) target=tibber_import_energy;; 4) target=tibber_export_energy;; esac
    get_rrd "$target" 15min "$((START - 900))" "$((END - 900))" "$TMP/stored.$col.json"
    "$BIN" --dump "$TMP/stored.$col.json" > "$TMP/stored.$col.csv" ||
        fail "Invalid stored RRD response: $target"
    awk -F, -v start="$START" -v end="$END" '
      $1 != start + (NR-1)*900 { bad=1 }
      END { if (bad || NR!=(end-start)/900) exit 1 }
    ' "$TMP/stored.$col.csv" || fail "Unexpected stored RRD range: $target"
}
# Missing source data never erases an existing stored value.
make_batches() {
    col=$1
    awk -F, -v c="$col" '
      NR==FNR { old[$1]=$2; next }
      FNR>1 && $c!="" && (old[$1]=="" || old[$1]+0!=$c+0) {
        if (n==0) printf "{"; else printf ",";
        printf "\"%s\":%s",$1,$c;
        if (++n==12) { print "}"; n=0 }
      }
      END { if (n) print "}" }
    ' "$TMP/stored.$col.csv" "$TMP/quarters.csv" > "$TMP/batch.$col"
}
# The new source is fill-only: reject any disagreement with previously
# calculated Wh rather than overwriting old history or producing a mixed
# transaction. Compare both directions before any writes.
if [ "$SOURCE" = counters ]; then
    conflicts=0
    for column in 3 4; do
        read_stored "$column"
        if ! awk -F, -v c="$column" '
          NR==FNR {old[$1]=$2; next}
          FNR>1 && $c!="" && old[$1]!="" && old[$1]+0!=$c+0 {
            printf "Existing energy conflict at %s column %d: stored %s, counter delta %s\n",$1,c,old[$1],$c
            bad=1
          }
          END {exit bad}
        ' "$TMP/stored.$column.csv" "$TMP/quarters.csv" >&2; then conflicts=1; fi
    done
    if [ "$conflicts" -ne 0 ]; then
        [ "$MODE" != dry ] || cat "$TMP/quarters.csv"
        fail 'Counter source disagrees with existing energy; no writes'
    fi
fi
if [ "$MODE" = dry ]; then
    cat "$TMP/quarters.csv"
    echo 'Dry run: no RRD samples written.' >&2
    exit 0
fi
for column in 3 4; do
    if [ "$SOURCE" != counters ]; then read_stored "$column"; fi
    make_batches "$column"
done
for column in 3 4; do
    case "$column" in 3) logger=tibber_import_energy;; 4) logger=tibber_export_energy;; esac
    if [ ! -s "$TMP/batch.$column" ]; then
        echo "$logger: no changed valid samples"
        continue
    fi
    while IFS= read -r samples; do
        curl -q -fsS --noproxy '*' -m 15 --get --data-urlencode action=setRrdData \
            --data-urlencode "loggerName=$logger" --data-urlencode rra=15min \
            --data-urlencode "samples=$samples" "$URL" > "$TMP/result" ||
            fail "Write outcome uncertain for $logger; inspect before retrying"
        [ "$(tr -d '[:space:]' < "$TMP/result")" = '{"result":"ok"}' ] ||
            fail "RRD write rejected for $logger; previous batches may have succeeded"
    done < "$TMP/batch.$column"
    read_stored "$column"
    make_batches "$column"
    [ ! -s "$TMP/batch.$column" ] || fail "Readback mismatch for $logger"
    echo "$logger: changed samples written and read back"
done
echo "Verified through epoch $END"
