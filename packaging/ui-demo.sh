#!/bin/sh
# QML-only native demo. No RRD, service, network or reboot commands.
set -eu
umask 077
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
APPS=${TOON_DEMO_APPS:-/qmf/qml/apps}
TARGET=$APPS/tibber-demo-0.1.2
LINK=$APPS/tibber
MARK=tibber-demo-0.1.2
TMP=
fail() { echo "Demo: $*" >&2; exit 1; }
exists() { [ -e "$1" ] || [ -L "$1" ]; }
if [ "$(id -u)" != 0 ]; then fail 'Run as root on Toon'; fi
case "$(uname -m)" in armv5*) ;; *) fail 'Toon 1 ARMv5 only';; esac
[ -d "$APPS" ] && [ ! -L "$APPS" ] || fail 'Expected native app directory not found'
mode=${1:---dry-run}
[ "$#" -le 1 ] || fail 'Unexpected arguments'
case "$mode" in --dry-run|--apply|--remove) ;; *) fail 'Usage: sh ui-demo.sh [--dry-run | --apply | --remove]';; esac
[ -f "$HERE/SHA256SUMS" ] && [ -d "$HERE/tibber" ] || fail 'Incomplete demo package'
(cd "$HERE" && sha256sum -c SHA256SUMS) || fail 'Demo checksum failed'
[ "$(cat "$HERE/tibber/DEMO")" = "$MARK" ] || fail 'Wrong demo package'
# Do not follow any package file symlinks or copy unexpected non-regular files.
for f in "$HERE"/tibber/*; do [ -f "$f" ] && [ ! -L "$f" ] || fail 'Invalid package file'; done
if [ "$mode" = --remove ]; then
    [ -L "$LINK" ] && [ "$(readlink "$LINK")" = "$TARGET" ] ||
        fail 'Refusing to remove an unrelated app or missing link'
    [ -d "$TARGET" ] && [ ! -L "$TARGET" ] && [ -f "$TARGET/DEMO" ] &&
        [ "$(cat "$TARGET/DEMO")" = "$MARK" ] || fail 'Unexpected target'
    # Verify all original files before allowing deletion of paired native
    # compiler caches. Unknown files, symlinks, and directories still fail.
    for f in "$HERE"/tibber/*; do
        original=$TARGET/${f##*/}
        [ -f "$original" ] && [ ! -L "$original" ] &&
            cmp -s "$f" "$original" || fail "Target differs from package: ${f##*/}"
    done
    is_cache() {
        case "$1" in *.qmlc|*.jsc) ;; *) return 1;; esac
        [ -f "$HERE/tibber/${1%c}" ] && [ ! -L "$HERE/tibber/${1%c}" ]
    }
    # Include hidden entries in the preflight; never silently ignore them.
    for f in "$TARGET"/* "$TARGET"/.[!.]* "$TARGET"/..?*; do
        exists "$f" || continue
        [ -f "$f" ] && [ ! -L "$f" ] || fail "Unexpected target entry: ${f##*/}"
        if [ -f "$HERE/tibber/${f##*/}" ]; then
            cmp -s "$f" "$HERE/tibber/${f##*/}" || fail "Target differs from package: ${f##*/}"
        elif ! is_cache "${f##*/}"; then
            fail "Unexpected target entry: ${f##*/}"
        fi
    done
    rm "$LINK"
    for f in "$TARGET"/*.qmlc "$TARGET"/*.jsc; do
        exists "$f" || continue
        [ -f "$f" ] && [ ! -L "$f" ] && is_cache "${f##*/}" ||
            fail "Unexpected cache: ${f##*/}"
        rm "$f"
    done
    for f in "$HERE"/tibber/*; do rm "$TARGET/${f##*/}"; done
    rmdir "$TARGET"
    sync
    echo 'Demo removed. Reboot manually when ready. RRD/configuration untouched.'
    exit 0
fi
! exists "$LINK" && ! exists "$TARGET" || fail 'Tibber already exists; no files changed'
free=$(df -k "$APPS" | awk 'END {print $(NF-2)}')
case "$free" in ''|*[!0-9]*) fail 'Unknown free flash';; esac
[ "$free" -ge 8192 ] || fail 'Need 8 MiB free flash'
echo "Demo only: $TARGET; alias: $LINK"
if [ "$mode" = --dry-run ]; then
    echo 'Dry run: no files copied, no reboot'
    exit 0
fi
cleanup() {
    if [ -n "$TMP" ]; then
        for f in "$HERE"/tibber/*; do rm -f "$TMP/${f##*/}"; done
        rmdir "$TMP" || :
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# Stage outside launcher discovery (same filesystem) and rename only after
# all copied bytes are checked. Do not overwrite any existing app.
TMP=$(mktemp -d "$APPS/../.tibber-demo.XXXXXX") || fail 'Cannot stage demo'
chmod 755 "$TMP"
for f in "$HERE"/tibber/*; do
    cp "$f" "$TMP/${f##*/}"
    chmod 644 "$TMP/${f##*/}"
    cmp -s "$f" "$TMP/${f##*/}" || fail 'Copy mismatch'
done
! exists "$LINK" && ! exists "$TARGET" || fail 'Tibber appeared during stage; aborting'
mv "$TMP" "$TARGET"
TMP=
ln -s "$TARGET" "$LINK" || fail "Could not create alias; inspect $TARGET before retrying"
sync
echo 'Demo files installed; no reboot or service changes performed.'
echo 'Reboot manually only when ready.'
