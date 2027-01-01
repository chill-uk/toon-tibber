#!/bin/sh
# Native Toon RRD provisioner. No sample writes or service restarts.
set -eu
umask 077
export LC_ALL=C
ROOT=${TOON_DATA_ROOT:-/mnt/data}
RRD=$ROOT/qmf/var/hcb_rrd
DISK=$ROOT/qmf/config/config_hcb_rrd.xml
BASE=$ROOT/tsc/toon-tibber
RAM=${TOON_RAM_ROOT:-/var/volatile}
URL=http://127.0.0.1/hcb_config
MODE=dry
MODE_SET=no
YEARS=5
PROFILE=energy
BACKUP=
OFF_DEVICE=no
RECEIPT=
CONFIRM_OFF_DEVICE=no
fail() { echo "ERROR: $*" >&2; exit 1; }
usage() {
    echo 'Usage: sh rrd-install.sh [--dry-run | --apply] [--years 1..10]'
    echo '       sh rrd-install.sh [--dry-run | --apply] --native-probe'
    echo '       sh rrd-install.sh [--dry-run | --apply] --native-counters [--years 1..10]'
    echo '       sh rrd-install.sh --dry-run --off-device [--native-counters] [--years 1..10]'
    echo '       sh rrd-install.sh --prepare-off-device [--native-counters] [--years 1..10]'
    echo '       sh rrd-install.sh --apply-prepared RAM_BACKUP --verified-manifest MAC_MANIFEST --confirm-off-device-backup'
    echo '       sh rrd-install.sh --rollback BACKUP_DIR --confirm-rollback'
}
CONFIRM=no
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE_SET=yes;;
        --apply) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE=apply; MODE_SET=yes;;
        --off-device) OFF_DEVICE=yes;;
        --prepare-off-device) [ "$MODE_SET" = no ] || fail 'Conflicting modes'; MODE=prepare; MODE_SET=yes; OFF_DEVICE=yes;;
        --apply-prepared) [ "$MODE_SET" = no ] && [ "$#" -ge 2 ] || fail 'Invalid prepared apply'; MODE=prepared; MODE_SET=yes; OFF_DEVICE=yes; BACKUP=$2; shift;;
        --verified-manifest) [ "$#" -ge 2 ] || fail 'Missing verified manifest'; RECEIPT=$2; shift;;
        --confirm-off-device-backup) CONFIRM_OFF_DEVICE=yes;;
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
if [ "$MODE" = prepared ]; then
    [ "$PROFILE" = energy ] || fail 'Prepared profile is derived from backup'
    [ "$CONFIRM_OFF_DEVICE" = yes ] && [ -n "$RECEIPT" ] || fail 'Prepared apply requires verified off-device manifest and confirmation'
else
    [ "$CONFIRM_OFF_DEVICE" = no ] && [ -z "$RECEIPT" ] || fail 'Unexpected off-device confirmation or manifest'
fi
if [ "$OFF_DEVICE" = yes ]; then
    case "$MODE" in dry|prepare|prepared) ;; *) fail 'Use --prepare-off-device for off-device backup';; esac
fi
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

# This route stages the complete backup on actual tmpfs, not just a
# directory named "volatile". The override is for isolated fixtures.
ram_check() {
    [ -d "$RAM" ] && [ "$(cd "$RAM" && pwd -P)" = "$RAM" ] || fail 'RAM staging directory must be an absolute real path'
    ram_available=$(df -k "$RAM" | awk 'END {if ($1!="tmpfs") exit 1; print $(NF-2)}') ||
        fail 'RAM staging directory is not on tmpfs'
    case "$ram_available" in ''|*[!0-9]*) fail 'Cannot determine RAM staging space';; esac
    [ "$ram_available" -ge "$1" ] || fail "Insufficient RAM staging space: need $1 KiB, available $ram_available KiB"
}
# Deterministic integrity manifest. Only the files required for this
# transaction, including all archive copies, are accepted for hashing.
# MD5 is used for accidental corruption detection, not authentication.
snapshot_checksums() {
    checksum_dir=$1; checksum_dest=$2
    (
        cd "$checksum_dir" || exit 1
        [ -d archives ] && [ ! -L archives ] || exit 1
        for file in original.xml disk.xml candidate.xml years profile added archive-manifest prepared-epoch; do
            [ -f "$file" ] && [ ! -L "$file" ] || exit 1
            md5sum "$file" || exit 1
        done
        for file in archives/*.rra archives/*.dat; do
            [ -e "$file" ] || continue
            [ -f "$file" ] && [ ! -L "$file" ] || exit 1
            case "$file" in *[!A-Za-z0-9_./-]*) exit 1;; esac
            md5sum "$file" || exit 1
        done
    ) > "$TMP/hash-raw" || fail 'Cannot hash recovery snapshot'
    awk '{if (NF!=2 || length($1)!=32 || $1 !~ /^[0-9a-f]+$/) exit 1; print $1,$2}' "$TMP/hash-raw" > "$TMP/hash-normal" ||
        fail 'Unexpected checksum output'
    sort "$TMP/hash-normal" > "$checksum_dest"
}
verify_snapshot() {
    [ -f "$BACKUP/checksums.md5" ] && [ ! -L "$BACKUP/checksums.md5" ] || fail 'Missing prepared backup checksum manifest'
    snapshot_checksums "$BACKUP" "$TMP/actual-checksums"
    cmp -s "$BACKUP/checksums.md5" "$TMP/actual-checksums" || fail 'Prepared backup checksum mismatch'
}
load_prepared() {
    ram_check 0
    case "$BACKUP" in "$RAM"/toon-tibber-install.*) ;; *) fail 'Prepared backup must be in the RAM staging directory';; esac
    [ -d "$BACKUP" ] && [ ! -L "$BACKUP" ] &&
        [ "$(cd "$BACKUP" && pwd -P)" = "$BACKUP" ] &&
        [ "${BACKUP%/*}" = "$RAM" ] || fail 'Invalid prepared backup path'
    verify_snapshot
    [ -f "$RECEIPT" ] && [ ! -L "$RECEIPT" ] &&
        [ "$RECEIPT" != "$BACKUP/checksums.md5" ] &&
        cmp -s "$RECEIPT" "$BACKUP/checksums.md5" ||
        fail 'Off-device checksum receipt does not match prepared snapshot'
    PROFILE=$(cat "$BACKUP/profile")
    YEARS=$(cat "$BACKUP/years")
    case "$PROFILE" in energy|native-probe|native-counters) ;; *) fail 'Invalid prepared profile';; esac
    case "$YEARS" in 1|2|3|4|5|6|7|8|9|10) ;; *) fail 'Invalid prepared retention';; esac
    prepared_epoch=$(cat "$BACKUP/prepared-epoch")
    current_epoch=$(date +%s)
    for epoch in "$prepared_epoch" "$current_epoch"; do
        case "$epoch" in ''|0*|*[!0-9]*) fail 'Invalid preparation clock';; esac
        [ "${#epoch}" -le 10 ] && [ "$epoch" -ge 1577836800 ] && [ "$epoch" -lt 2147483647 ] || fail 'Invalid preparation clock'
    done
    [ "$current_epoch" -ge "$prepared_epoch" ] &&
        [ "$((current_epoch - prepared_epoch))" -le 1800 ] ||
        fail 'Prepared backup expired or clock moved backwards; prepare a fresh snapshot'
    normalize "$BACKUP/original.xml" "$TMP/original.norm"
    normalize "$BACKUP/disk.xml" "$TMP/saved-disk.norm"
    normalize "$BACKUP/candidate.xml" "$TMP/saved.norm"
    cmp -s "$TMP/original.norm" "$TMP/saved-disk.norm" || fail 'Prepared live and disk configurations differ'
    plan "$TMP/original.norm"
    [ -s "$TMP/added" ] && cmp -s "$TMP/candidate.norm" "$TMP/saved.norm" &&
        cmp -s "$TMP/added" "$BACKUP/added" || fail 'Prepared backup is not an additive installer transaction'
    check_manifest "$BACKUP/archive-manifest" "$BACKUP/archives"
    if cmp -s "$TMP/live.norm" "$TMP/saved.norm"; then
        check_manifest "$BACKUP/archive-manifest"
        check_project "$TMP/all"
        echo 'Prepared installation already verified; no changes.'
        exit 0
    fi
    cmp -s "$TMP/live.norm" "$TMP/original.norm" || fail 'Live configuration changed since preparation; no POST made'
    archive_manifest "$TMP/current-manifest"
    cmp -s "$BACKUP/archive-manifest" "$TMP/current-manifest" ||
        fail 'Live archive inventory changed since preparation; no POST made'
    # Metadata sizes may change with normal updates, but files must remain.
    for file in "$BACKUP"/archives/*.dat; do
        [ -f "$file" ] || continue
        [ -f "$RRD/${file##*/}" ] || fail 'Native metadata missing since preparation'
    done
}

read_live
if [ "$MODE" = prepared ]; then load_prepared; fi
if [ "$MODE" = rollback ]; then
    [ -d "$BACKUP" ] && [ -f "$BACKUP/original.xml" ] && [ -f "$BACKUP/candidate.xml" ] && [ -f "$BACKUP/years" ] || fail 'Not an installer backup'
    if [ -f "$BACKUP/checksums.md5" ]; then verify_snapshot; fi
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
if [ "$OFF_DEVICE" = yes ]; then
    # Stage installation snapshot in RAM; still budget flash for the
    # additional archive bytes AND a complete future rollback snapshot.
    # Preserve the same 8 MiB reserve rather than trusting compression.
    needed=$((8192 + 2 * bytes_kib + backup_size + 512))
    ram_needed=$((8192 + backup_size + 256))
    if [ "$MODE" = prepared ]; then ram_check 8192; else ram_check "$ram_needed"; fi
else
    needed=$((8192 + bytes_kib + backup_size + 256))
    if [ "$PROFILE" != energy ]; then
        # Reserve room for an additional full snapshot if the native
        # subscription must be rolled back immediately.
        needed=$((needed + backup_size + bytes_kib + 256))
    fi
fi
# Conservative combined budget covers same-volume install and live backup.
free_check "$RRD" "$needed"
free_check "$ROOT" "$needed"
if [ -d "$BASE" ]; then free_check "$BASE" "$needed"; fi
if [ "$OFF_DEVICE" = yes ]; then
    echo "New archive payload: $new_bytes bytes; required free flash: $needed KiB (includes rollback snapshot and 8 MiB reserve)"
    echo "RAM staging budget: $ram_needed KiB (includes 8 MiB RAM reserve)"
else
    echo "New archive payload: $new_bytes bytes; required free space: $needed KiB (includes backup and 8 MiB reserve)"
    if [ "$PROFILE" != energy ]; then echo 'Native subscription budget also reserves room for a rollback snapshot.'; fi
fi
if [ "$MODE" = dry ]; then echo 'Dry run: no persistent changes and no POST.'; exit 0; fi
if [ "$MODE" = prepared ]; then
    # Replan from the current live config below the lock and compare to
    # the already verified copy; never create a second flash snapshot.
    cmp -s "$TMP/candidate.norm" "$TMP/saved.norm" && cmp -s "$TMP/added" "$BACKUP/added" ||
        fail 'Prepared candidate changed; no POST made'
    check_unchanged "$TMP/live.norm"
    post_config "$TMP/candidate.xml"
    verify_live "$TMP/candidate.norm"
    check_manifest "$BACKUP/archive-manifest"
    check_project "$TMP/all"
    echo "Installation verified. Off-device backup receipt accepted; RAM staging retained: $BACKUP"
    exit 0
fi
if [ "$MODE" = prepare ]; then
    BACKUP=$(mktemp -d "$RAM/toon-tibber-install.XXXXXX") || fail 'Cannot create RAM staging directory'
    date +%s > "$BACKUP/prepared-epoch"
else
    BACKUP=$(mktemp -d "$BASE/install.XXXXXX") || fail 'Cannot create install backup'
fi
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
if [ "$MODE" = prepare ]; then
    archive_manifest "$TMP/current-manifest"
    cmp -s "$BACKUP/archive-manifest" "$TMP/current-manifest" || fail 'Archive inventory changed during preparation'
    snapshot_checksums "$BACKUP" "$BACKUP/checksums.md5"
    echo "Prepared RAM backup: $BACKUP"
    echo 'No POST made. Transfer entire directory off-device, independently verify all checksums and return the manifest within 30 minutes.'
    exit 0
fi
post_config "$BACKUP/candidate.xml"
verify_live "$TMP/candidate.norm"
check_manifest "$BACKUP/archive-manifest"
check_project "$TMP/all"
echo "Installation verified. Backup: $BACKUP"
