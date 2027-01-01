#!/bin/sh
# Native Toon RRD provisioner. No sample writes or service restarts.
set -eu
umask 077
export LC_ALL=C
ROOT=${TOON_DATA_ROOT:-/mnt/data}
RRD=$ROOT/qmf/var/hcb_rrd
DISK=$ROOT/qmf/config/config_hcb_rrd.xml
BASE=$ROOT/tsc/toon-tibber
URL=http://127.0.0.1/hcb_config
MODE=dry
MODE_SET=no
YEARS=5
PROFILE=energy
BACKUP=
fail() { echo "ERROR: $*" >&2; exit 1; }
usage() {
    echo 'Usage: sh rrd-install.sh [--dry-run | --apply] [--years 1..10]'
    echo '       sh rrd-install.sh [--dry-run | --apply] --native-probe'
    echo '       sh rrd-install.sh [--dry-run | --apply] --native-counters [--years 1..10]'
    echo '       sh rrd-install.sh --rollback BACKUP_DIR --confirm-rollback'
}
CONFIRM=no
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE_SET=yes;;
        --apply) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE=apply; MODE_SET=yes;;
        --native-probe) [ "$PROFILE" = energy ] || fail 'Conflicting profiles'; PROFILE=native-probe;;
        --native-counters) [ "$PROFILE" = energy ] || fail 'Conflicting profiles'; PROFILE=native-counters;;
        --years) [ "$#" -ge 2 ] || fail 'Missing years'; YEARS=$2; shift;;
        --rollback) [ "$MODE_SET" = no ] && [ "$#" -ge 2 ] || fail 'Invalid rollback'; MODE=rollback; MODE_SET=yes; BACKUP=$2; shift;;
        --confirm-rollback) CONFIRM=yes;;
        --help|-h) usage; exit 0;;
        *) usage; fail "Unknown option: $1";;
    esac
    shift
done
case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Years must be 1..10';; esac
[ "$MODE" != rollback ] || [ "$PROFILE" = energy ] || fail 'Rollback profile is derived from backup'
[ "$MODE" != rollback ] || [ "$CONFIRM" = yes ] || fail 'Rollback requires --confirm-rollback'
[ "$MODE" = rollback ] || [ "$CONFIRM" = no ] || fail 'Unexpected rollback confirmation'
[ -d "$RRD" ] && [ -f "$DISK" ] || fail 'Native RRD paths not found'
TMP=$(mktemp -d /tmp/toon-tibber.XXXXXX) || fail 'Cannot create temporary directory'
LOCK=
cleanup() { rm -rf "$TMP"; if [ -n "$LOCK" ]; then rmdir "$LOCK" || :; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$MODE" != dry ]; then
    # Global cooperative lock shared by apply and rollback.
    mkdir -p "$BASE" || fail 'Cannot create state directory'
    mkdir "$BASE/rrd-install.lock" || fail 'Installer locked; investigate before removing stale lock'
    LOCK=$BASE/rrd-install.lock
fi

# Restricted native XML format: no declaration, comments, CDATA or DTD.
# Validate balanced tags and root, normalize only inter-tag formatting.
normalize() {
    awk '
      { s=s $0 "\n" }
      END {
        sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s)
        if (s !~ /^<Config packageRevision="[0-9]+">/ || s !~ /<\/Config>$/ || s ~ /<!|<\?/) exit 1
        gsub(/>[[:space:]]+</, "><", s)
        rest=s; depth=0
        while (length(rest)) {
          if (match(rest, /^<[^<>]+>/)) {
            tag=substr(rest,1,RLENGTH); rest=substr(rest,RLENGTH+1)
            if (tag ~ /^<\//) {
              name=substr(tag,3,length(tag)-3)
              if (depth<1 || stack[depth]!=name) exit 1
              depth--; if (depth==0 && length(rest)) exit 1
            } else {
              name=substr(tag,2); sub(/[[:space:]\/>].*$/, "", name)
              if (name !~ /^[A-Za-z_][A-Za-z0-9_.:-]*$/) exit 1
              if (depth==0 && name!="Config") exit 1
              if (tag !~ /\/>$/) stack[++depth]=name
            }
          } else if (match(rest,/^[^<]+/)) {
            if (depth<1) exit 1
            rest=substr(rest,RLENGTH+1)
          } else exit 1
        }
        if (depth!=0) exit 1
        print s
      }' "$1" > "$2" || fail "Unsupported or invalid configuration: $1"
}
get_config() {
    curl -q -fsS --noproxy '*' -m 15 "$URL?action=getPackageConfig.xml&package=hcb_rrd" > "$1" || fail 'Cannot read live RRD config'
}
read_live() {
    get_config "$TMP/live.xml"
    normalize "$TMP/live.xml" "$TMP/live.norm"
    normalize "$DISK" "$TMP/disk.norm"
    cmp -s "$TMP/live.norm" "$TMP/disk.norm" || fail 'Live and persistent RRD configurations differ'
}
# Deterministic UUIDv5, project URL namespace; each virtual device is unbound.
definitions() {
    cat <<'EOF'
import_energy 37990087-3dbc-57a9-832f-5a594cfedc2f dcf23b5f-a825-51b9-8f3a-3e23628af35d 0
export_energy c96097e5-ef1e-51cb-aea3-bd7972dc1fc9 f0945406-731c-5b73-ba6a-1dd410988567 0
import_price 00a5b9fe-079c-5122-b4e9-a946618cc189 3c00f0d9-2111-572a-ba2e-791fdbb1bbce 200
export_price 90902c63-16e5-5869-aa9e-9be961073971 ea163dc4-fcbf-564b-82ee-50222f2ac75b 200
import_cost 74a895ac-a966-5431-8625-bb21bb26c7cd 894f6c14-11fa-514b-9b69-6b38c0aee20d 0
export_revenue f7e1a5a8-b8ec-5d1a-9d93-8cc3e7e8226b 5af6ee1e-392c-5899-9bad-e345bbe0888b 0
EOF
}
# Extract only the two known native aggregate meter subscriptions.
# The binding is discovered on-device, never hard-coded to one household.
native_device() {
    awk -v name="$2" '
      {
        n=split($0, blocks, "</rrdLogger>")
        for (i=1; i<=n; i++) {
          b=blocks[i]
          if (!index(b,"<name>" name "</name>")) continue
          p=index(b,"<rrdLogger>")
          if (!p) exit 1
          b=substr(b,p)
          count++
          if (!index(b,"<package>hcb_rrd</package>") ||
              !index(b,"<internalAddress>" name "</internalAddress>") ||
              !index(b,"<deviceVar>CurrentElectricityQuantity</deviceVar>") ||
              !index(b,"<deviceSvc>ElectricityQuantityMeter</deviceSvc>") ||
              !index(b,"<sampleType>integer</sampleType>") ||
              !index(b,"<binLength>300</binLength>") ||
              !index(b,"<consolidator>last</consolidator>") ||
              !index(b,"<name>5minweek</name>")) exit 1
          if (!match(b,/<deviceUuid>[^<]+<\/deviceUuid>/)) exit 1
          value=substr(b,RSTART,RLENGTH)
          sub(/^<deviceUuid>/,"",value); sub(/<\/deviceUuid>$/,"",value)
        }
      }
      END { if (count!=1 || !length(value)) exit 1; print value }
    ' "$1"
}
native_definitions() {
    import_device=$(native_device "$1" elec_delivered_) || fail 'Cannot validate native import subscription'
    export_device=$(native_device "$1" elec_received_) || fail 'Cannot validate native export subscription'
    for device in "$import_device" "$export_device"; do
        printf '%s\n' "$device" | grep -Eq '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' || fail 'Invalid native device UUID'
        [ "$device" != 00000000-0000-0000-0000-000000000000 ] || fail 'Unbound native device'
    done
    [ "$(printf '%s' "$import_device" | tr A-F a-f)" != "$(printf '%s' "$export_device" | tr A-F a-f)" ] ||
        fail 'Import and export share the same device UUID'
    if [ "$PROFILE" = native-probe ]; then
        printf 'native_probe_import bf4eb7ef-41a8-5f27-abf6-f261079d2c34 %s 0\n' "$import_device"
        printf 'native_probe_export c95100aa-b331-52a3-9cb1-03a2baa45fae %s 0\n' "$export_device"
    else
        printf 'import_counter cb2a7015-cddf-5b65-a0dc-0547e16b5ca6 %s 0\n' "$import_device"
        printf 'export_counter fc114d61-258d-5d05-9921-a439dd96c0c4 %s 0\n' "$export_device"
    fi
}
# Plan against normalized input; exact existing definition is required.
plan() {
    input=$1
    : > "$TMP/append"; : > "$TMP/added"; : > "$TMP/all"
    if [ "$PROFILE" != energy ]; then
        native_definitions "$input" > "$TMP/definitions"
    else
        definitions > "$TMP/definitions"
    fi
    while read -r suffix uuid device future; do
        name=tibber_$suffix
        if [ "$PROFILE" = native-probe ]; then
            bins=60; bin_length=60; rra=1minprobe; min_samples=0
        else
            bins=$((YEARS * 366 * 96 + future)); bin_length=900; rra=15min; min_samples=1
        fi
        block="<rrdLogger><package>hcb_rrd</package><uuid>$uuid</uuid><name>$name</name><internalAddress>$name</internalAddress><visibility>0</visibility><deviceUuid>$device</deviceUuid><deviceVar>CurrentElectricityQuantity</deviceVar><deviceSvc>ElectricityQuantityMeter</deviceSvc><sampleType>integer</sampleType><rra><binLength>$bin_length</binLength><bins>$bins</bins><futureBins>$future</futureBins><consolidator>last</consolidator><name>$rra</name><minSamplesPerBin>$min_samples</minSamplesPerBin><saveInterval>1</saveInterval></rra></rrdLogger>"
        # Remove one exact stanza, then detect any duplicate/collision elsewhere.
        awk -v b="$block" '{ p=index($0,b); if(p) print substr($0,1,p-1) substr($0,p+length(b)); else print }' "$input" > "$TMP/remainder"
        if grep -Fiq "$uuid" "$TMP/remainder" ||
           { [ "$PROFILE" = energy ] && grep -Fiq "$device" "$TMP/remainder"; } ||
           grep -Fq ">$name<" "$TMP/remainder"; then
            fail "Conflicting logger/UUID: $name (no migration or resize)"
        fi
        printf '%s %s %s %s\n' "$name" "$uuid" "$bins" "$rra" >> "$TMP/all"
        if ! grep -Fq "$block" "$input"; then
            printf '%s\n' "$block" >> "$TMP/append"
            printf '%s %s %s %s\n' "$name" "$uuid" "$bins" "$rra" >> "$TMP/added"
        fi
    done < "$TMP/definitions"
    awk -v add="$TMP/append" '{ sub(/<\/Config>$/, ""); printf "%s", $0; while ((getline line < add)>0) printf "%s",line; print "</Config>" }' "$input" > "$TMP/candidate.xml"
    normalize "$TMP/candidate.xml" "$TMP/candidate.norm"
}
# Existing archive files must remain present with identical sizes (contents
# may legitimately advance while hcb_rrd runs).
archive_manifest() {
    : > "$1"
    for f in "$RRD"/*.rra; do
        [ -f "$f" ] || continue
        printf '%s %s\n' "${f##*/}" "$(wc -c < "$f" | tr -d '[:space:]')" >> "$1"
    done
}
check_manifest() {
    archive_dir=${2:-$RRD}
    while read -r file size; do
        [ -f "$archive_dir/$file" ] || fail "Existing archive missing: $file"
        [ "$(wc -c < "$archive_dir/$file" | tr -d '[:space:]')" = "$size" ] || fail "Existing archive resized: $file"
    done < "$1"
}
check_project() {
    while read -r name uuid bins rra; do
        f=$RRD/$uuid-$rra.rra
        [ -f "$RRD/$uuid.dat" ] && [ -f "$f" ] || fail "Archive files missing: $name"
        [ "$(wc -c < "$f" | tr -d '[:space:]')" = "$((bins * 4))" ] || fail "Archive size mismatch: $name"
    done < "$1"
}
# Space estimate on both archive and backup volumes, even if they coincide.
free_check() {
    path=$1; need=$2
    avail=$(df -k "$path" | awk 'END {print $(NF-2)}')
    case "$avail" in ''|*[!0-9]*) fail "Cannot determine free space: $path";; esac
    [ "$avail" -ge "$need" ] || fail "Insufficient flash at $path: need ${need} KiB, available ${avail} KiB"
}
post_config() {
    # Never automatically retry a mutation: timeout can mean it applied.
    echo "Submitting configuration; recovery backup: $BACKUP"
    if ! curl -q -fsS --noproxy '*' -m 30 -H 'Expect:' --data-urlencode 'action=setPackageConfig' --data-urlencode 'package=hcb_rrd' --data-urlencode "config@$1" "$URL" > "$TMP/response"; then
        fail "POST outcome uncertain; inspect live config and backup $BACKUP; no automatic retry"
    fi
    response=$(tr -d '[:space:]' < "$TMP/response")
    [ "$response" = '{"result":"ok"}' ] || fail "Unexpected POST result; inspect live config and backup $BACKUP"
}
verify_live() {
    expected=$1
    # Give the native daemon time to persist the config and create files.
    i=0
    while [ "$i" -lt 10 ]; do
        get_config "$TMP/check.xml"
        normalize "$TMP/check.xml" "$TMP/check.norm"
        normalize "$DISK" "$TMP/check-disk.norm"
        if cmp -s "$expected" "$TMP/check.norm" && cmp -s "$expected" "$TMP/check-disk.norm"; then return; fi
        i=$((i+1)); sleep 1
    done
    fail "Live/persistent config verification failed; backup: $BACKUP"
}
check_unchanged() {
    get_config "$TMP/latest.xml"
    normalize "$TMP/latest.xml" "$TMP/latest.norm"
    normalize "$DISK" "$TMP/latest-disk.norm"
    cmp -s "$1" "$TMP/latest.norm" && cmp -s "$1" "$TMP/latest-disk.norm" || fail 'Config changed during preparation; no POST made'
}
snapshot() {
    # Best-effort live recovery copy, not a transactional daemon snapshot.
    dest=$1
    mkdir "$dest"
    for f in "$RRD"/*.rra "$RRD"/*.dat; do
        [ -f "$f" ] || continue
        cp -p "$f" "$dest/" || fail "Archive backup failed: ${f##*/}"
    done
}
backup_kib() {
    # Use logical file sizes, rounded up conservatively for flash allocation;
    # du alone can undercount sparse archives.
    total=0
    for f in "$RRD"/*.rra "$RRD"/*.dat; do
        [ -f "$f" ] || continue
        size=$(wc -c < "$f" | tr -d '[:space:]')
        total=$((total + (size + 4095) / 4096 * 4 + 4))
    done
    echo "$total"
}

read_live
if [ "$MODE" = rollback ]; then
    [ -d "$BACKUP" ] && [ -f "$BACKUP/original.xml" ] && [ -f "$BACKUP/candidate.xml" ] && [ -f "$BACKUP/years" ] || fail 'Not an installer backup'
    if [ -f "$BACKUP/profile" ]; then PROFILE=$(cat "$BACKUP/profile"); fi
    case "$PROFILE" in energy|native-probe|native-counters) ;; *) fail 'Invalid backup profile';; esac
    YEARS=$(cat "$BACKUP/years")
    case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Invalid backup retention';; esac
    normalize "$BACKUP/original.xml" "$TMP/original.norm"
    normalize "$BACKUP/candidate.xml" "$TMP/saved.norm"
    plan "$TMP/original.norm"
    [ -s "$TMP/added" ] && cmp -s "$TMP/candidate.norm" "$TMP/saved.norm" || fail 'Backup is not an additive installer transaction'
    if cmp -s "$TMP/original.norm" "$TMP/live.norm"; then echo 'Already rolled back; no changes'; exit 0; fi
    cmp -s "$TMP/saved.norm" "$TMP/live.norm" || fail 'Live config differs from transaction candidate; refusing rollback'
    # Snapshot all current archives, including any collected Tibber data.
    needed=$((8192 + $(backup_kib) + 256))
    free_check "$BASE" "$needed"
    RECOVERY=$(mktemp -d "$BASE/rollback.XXXXXX") || fail 'Cannot create rollback recovery directory'
    cp "$TMP/live.xml" "$RECOVERY/live.xml"
    archive_manifest "$TMP/pre-all"
    snapshot "$RECOVERY/archives"
    check_manifest "$TMP/pre-all" "$RECOVERY/archives"
    # Only newly added archives may disappear. Preserve every other archive.
    awk 'NR==FNR { excluded[$2 "-" $4 ".rra"]=1; next } !($1 in excluded)' "$TMP/added" "$TMP/pre-all" > "$TMP/preserve"
    sync
    check_unchanged "$TMP/saved.norm"
    echo "Pre-rollback archive copy: $RECOVERY"
    post_config "$BACKUP/original.xml"
    verify_live "$TMP/original.norm"
    check_manifest "$TMP/preserve"
    echo 'Rollback verified. No archive files were manually deleted.'
    exit 0
fi

# Permanent counter coverage is separate from calculated Wh; require the
# existing production schema at exactly the same retention before adding it.
if [ "$PROFILE" = native-counters ]; then
    PROFILE=energy
    plan "$TMP/live.norm"
    [ ! -s "$TMP/added" ] || fail 'Install all six production loggers at the requested retention first'
    check_project "$TMP/all"
    PROFILE=native-counters
fi
plan "$TMP/live.norm"
new_bytes=0
while read -r name uuid bins rra; do
    # Refuse stale files even if native registration is missing.
    for f in "$RRD/$uuid.dat" "$RRD/$uuid"-*.rra; do
        [ ! -e "$f" ] || fail "Unregistered archive exists: $f"
    done
    new_bytes=$((new_bytes + bins * 4))
    echo "ADD $name: $bins bins ($rra)"
done < "$TMP/added"
# Check exact existing entries too, without writing any sample.
# Empty first input makes NR==FNR unsuitable; handle no-op explicitly.
if [ ! -s "$TMP/added" ]; then
    check_project "$TMP/all"
    if [ "$PROFILE" = native-probe ]; then
        echo 'Both native probe loggers already installed and verified; no changes.'
    elif [ "$PROFILE" = native-counters ]; then
        echo 'Both native counter loggers already installed and verified; no changes.'
    else
        echo 'All six loggers already installed and verified; no changes.'
    fi
    exit 0
fi
awk 'NR==FNR { new[$1]=1; next } !($1 in new)' "$TMP/added" "$TMP/all" > "$TMP/existing"
check_project "$TMP/existing"
bytes_kib=$(((new_bytes + 1023) / 1024))
backup_size=$(backup_kib)
needed=$((8192 + bytes_kib + backup_size + 256))
if [ "$PROFILE" != energy ]; then
    # Reserve room for an additional full snapshot if the probe must be
    # rolled back immediately. Existing off-device backup still required.
    needed=$((needed + backup_size + bytes_kib + 256))
fi
# Conservative combined budget covers same-volume install and live backup.
free_check "$RRD" "$needed"
free_check "$ROOT" "$needed"
if [ -d "$BASE" ]; then free_check "$BASE" "$needed"; fi
echo "New archive payload: $new_bytes bytes; required free space: $needed KiB (includes backup and 8 MiB reserve)"
if [ "$PROFILE" != energy ]; then echo 'Native subscription budget also reserves room for a rollback snapshot.'; fi
if [ "$MODE" = dry ]; then echo 'Dry run: no persistent changes and no POST.'; exit 0; fi
BACKUP=$(mktemp -d "$BASE/install.XXXXXX") || fail 'Cannot create install backup'
cp "$TMP/live.xml" "$BACKUP/original.xml"
cp "$DISK" "$BACKUP/disk.xml"
cp "$TMP/candidate.xml" "$BACKUP/candidate.xml"
printf '%s\n' "$YEARS" > "$BACKUP/years"
printf '%s\n' "$PROFILE" > "$BACKUP/profile"
cp "$TMP/added" "$BACKUP/added"
archive_manifest "$BACKUP/archive-manifest"
snapshot "$BACKUP/archives"
check_manifest "$BACKUP/archive-manifest" "$BACKUP/archives"
sync
check_unchanged "$TMP/live.norm"
post_config "$BACKUP/candidate.xml"
verify_live "$TMP/candidate.norm"
check_manifest "$BACKUP/archive-manifest"
check_project "$TMP/all"
echo "Installation verified. Backup: $BACKUP"
