#!/bin/sh
# Same pinned legacy ARMv5TE builder used by the Toon EcoFlow project.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
out="$root/dist/toon1"
mkdir -p "$out"
rm -f "$out/toon-tibber-quarter" "$out/toon-tibber-pricing" "$out/abi.txt" "$out/pricing-abi.txt"
image='php@sha256:a089cca89fc945c4a3fcbf425484985e1f121b06473bb1ae1f1e3afa3671f346'
docker pull --platform linux/arm/v5 "$image"
test "$(docker image inspect "$image" --format '{{.Os}}/{{.Architecture}}')" = linux/arm
docker run --rm --pull never --network none --read-only \
    --cap-drop ALL --security-opt no-new-privileges \
    --user "$(id -u):$(id -g)" --tmpfs /tmp:rw,exec,nosuid,size=64m \
    -v "$root:/src:ro" -v "$out:/out:rw" --entrypoint /bin/sh "$image" -ec '
    test "$(dpkg --print-architecture)" = armel
    test "$(getconf GNU_LIBC_VERSION)" = "glibc 2.19"
    gcc -Os -Wall -Wextra -Werror -std=c99 -march=armv5te -marm -mfloat-abi=soft -static-libgcc -Wl,--hash-style=both -o /tmp/toon-tibber-quarter /src/src/quarter.c
    strip --strip-unneeded /tmp/toon-tibber-quarter
    sh /src/scripts/check-arm.sh /tmp/toon-tibber-quarter
    rc=0; /tmp/toon-tibber-quarter || rc=$?
    test "$rc" = 2
    { gcc --version; getconf GNU_LIBC_VERSION; readelf -h -A -l -n -V -d /tmp/toon-tibber-quarter; } > /out/abi.txt
    gcc -Os -Wall -Wextra -Werror -std=c99 -march=armv5te -marm -mfloat-abi=soft -static-libgcc -Wl,--hash-style=both -o /tmp/toon-tibber-pricing /src/src/pricing.c
    strip --strip-unneeded /tmp/toon-tibber-pricing
    sh /src/scripts/check-arm.sh /tmp/toon-tibber-pricing
    rc=0; /tmp/toon-tibber-pricing || rc=$?
    test "$rc" = 2
    { gcc --version; getconf GNU_LIBC_VERSION; readelf -h -A -l -n -V -d /tmp/toon-tibber-pricing; } > /out/pricing-abi.txt
    cp /tmp/toon-tibber-quarter /out/toon-tibber-quarter
    cp /tmp/toon-tibber-pricing /out/toon-tibber-pricing
'
