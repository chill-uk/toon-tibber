#!/bin/sh
# Preliminary ABI gate; a real-device smoke test is still required.
set -eu
binary=${1:?usage: sh scripts/check-arm.sh BINARY [READELF]}
reader=${2:-readelf}
"$reader" -h "$binary" | grep -Eq 'Machine:.*ARM'
"$reader" -h "$binary" | grep -Eq 'Class:.*ELF32'
"$reader" -h "$binary" | grep -Eq 'Data:.*little endian'
"$reader" -l "$binary" | grep -Fq 'Requesting program interpreter: /lib/ld-linux.so.3]'
"$reader" -A "$binary" | grep -Eq 'Tag_CPU_arch: v5TE(J)?$'
if "$reader" -A "$binary" | grep -q 'Tag_ABI_VFP_args: VFP registers'; then
    echo 'Hard-float executable rejected' >&2; exit 1
fi
versions=$("$reader" -V "$binary")
if printf '%s\n' "$versions" | grep -q GLIBC_PRIVATE; then
    echo 'Private glibc dependency rejected' >&2; exit 1
fi
if printf '%s\n' "$versions" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | awk -F '[_.]' '$2>2 || ($2==2 && $3>21) {bad=1} END{exit !bad}'; then
    echo 'glibc newer than 2.21 required' >&2; exit 1
fi
notes=$("$reader" -n "$binary")
abi=$(printf '%s\n' "$notes" | sed -n 's/.*OS: Linux, ABI: \([0-9.]*\).*/\1/p')
if [ -z "$abi" ]; then
    echo 'Missing Linux ABI note: validate toolchain kernel baseline; refusing' >&2; exit 1
fi
if ! printf '%s\n' "$abi" | awk -F . '$1>2 || ($1==2 && ($2>6 || ($2==6 && $3>36))) {bad=1} END{exit bad}'; then
    echo 'Kernel newer than 2.6.36 required' >&2; exit 1
fi
echo 'Preliminary Toon 1 ABI checks passed; verify all imported symbols and test on device.'
