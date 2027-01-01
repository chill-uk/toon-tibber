#!/bin/sh
# Use actual BusyBox ash and applets, with host Python for fixture mocks.
set -eu
BUSYBOX=$(which busybox) || { echo 'BusyBox is required' >&2; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for applet in awk cat cmp cp date df dirname grep id ls md5sum mkdir mktemp mv rm rmdir sh sleep sort sync tr wc; do
    ln -s "$BUSYBOX" "$TMP/$applet"
done
echo "Running fixture suite with $BUSYBOX ash"
PATH="$TMP:$PATH" TEST_SHELL="$BUSYBOX ash" python3 -m unittest discover -s tests -v
