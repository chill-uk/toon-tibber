#!/bin/sh
# Use actual BusyBox ash and applets, with host Python for fixture mocks.
set -eu
BUSYBOX=$(which busybox) || { echo 'BusyBox is required' >&2; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for applet in awk cat cmp cp df grep id mkdir mktemp mv rm rmdir sleep stat sync tr wc; do
    ln -s "$BUSYBOX" "$TMP/$applet"
done
PATH="$TMP:$PATH" TEST_SHELL="$BUSYBOX ash" python3 -m unittest discover -s tests -v
