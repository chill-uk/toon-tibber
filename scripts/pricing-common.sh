#!/bin/sh
# Shared guarded bounded RRD transactions; sourced by pricing wrappers.
# Caller sets HERE, MODE, YEARS, BIN. Never register or resize archives.
export LC_ALL=C
umask 077
URL=http://127.0.0.1/hcb_rrd
BASE=${TOON_DATA_ROOT:-/mnt/data}/tsc/toon-tibber
fail() { echo "ERROR: $*" >&2; exit 1; }
price_init() {
    case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Years must be 1..10';; esac
    [ -x "$BIN" ] || fail "Missing executable: $BIN"
    NOW=$(date +%s)
    case "$NOW" in ''|*[!0-9]*) fail 'Invalid clock';; esac
    [ "$NOW" -ge 1577836800 ] && [ "$NOW" -lt 2147300000 ] || fail 'Clock outside supported range'
    TMP=$(mktemp -d /tmp/tibber-pricing.XXXXXX) || fail 'Cannot create work directory'
    LOCK=
    trap 'rm -rf "$TMP"; if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi' EXIT
    trap 'exit 1' HUP INT TERM
}
price_lock() {
    mkdir "$BASE/rrd-install.lock" || fail 'Installer/collector lock unavailable'
    LOCK=$BASE/rrd-install.lock
    sh "$HERE/rrd-install.sh" --dry-run --years "$YEARS" > "$TMP/preflight" ||
        fail 'RRD installer preflight failed'
    grep -Fxq 'All six loggers already installed and verified; no changes.' "$TMP/preflight" ||
        fail 'All six exact project archives must exist before writes'
}
read_rrd() {
    logger=$1
    (ulimit -f 512 && curl -q -fsS --noproxy '*' -m 15 "$URL?action=getRrdData&loggerName=$logger&rra=15min&from=$((START-900))&to=$END&nullForNaN=1") > "$TMP/$logger.json" ||
        fail "Cannot read $logger"
    "$BIN" --dump "$TMP/$logger.json" > "$TMP/$logger.csv" || fail "Invalid RRD response: $logger"
    awk -F, -v start="$START" -v end="$END" '
      $1 != start + (NR-1)*900 { bad=1 }
      END { if (bad || NR!=(end-start)/900+1) exit 1 }
    ' "$TMP/$logger.csv" || fail "Unexpected RRD range: $logger"
}
plan_rrd() {
    target=$1; column=$2
    awk -F, -v c="$column" '
      NR==FNR { old[$1]=$2; next }
      FNR>1 && $c!="" && (old[$1]=="" || old[$1]+0!=$c+0) {
        if (n==0) printf "{"; else printf ",";
        printf "\"%s\":%s",$1,$c;
        if (++n==12) { print "}"; n=0 }
      }
      END { if (n) print "}" }
    ' "$TMP/$target.csv" "$TMP/plan.csv" > "$TMP/$target.batch"
}
write_rrd() {
    target=$1; column=$2
    # read_rrd/plan_rrd also use shell variables; names deliberately distinct.
    if [ ! -s "$TMP/$target.batch" ]; then
        echo "$target: no changed valid samples" >&2
        return
    fi
    while IFS= read -r samples; do
        curl -q -fsS --noproxy '*' -m 15 --get --data-urlencode action=setRrdData \
            --data-urlencode "loggerName=$target" --data-urlencode rra=15min \
            --data-urlencode "samples=$samples" "$URL" > "$TMP/result" ||
            fail "Write outcome uncertain for $target; inspect before retrying"
        [ "$(tr -d '[:space:]' < "$TMP/result")" = '{"result":"ok"}' ] ||
            fail "RRD write rejected for $target; previous batches may have succeeded"
    done < "$TMP/$target.batch"
    read_rrd "$target"
    plan_rrd "$target" "$column"
    [ ! -s "$TMP/$target.batch" ] || fail "Readback mismatch for $target"
    echo "$target: changed samples written and read back" >&2
}
