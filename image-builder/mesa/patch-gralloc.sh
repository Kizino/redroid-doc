#!/bin/bash
# Patch redroid 14's gralloc.gbm.so (64-bit and 32-bit): in gralloc_gbm_bo_create, formats
# missing from its bytes-per-pixel table give bpp=0 -> "stride / bpp" = SIGFPE (allocator
# crash) once a newer Mesa GBM can actually create those buffers (e.g. RGBA_1010102).
# Fix: make the fallback bpp 4 by jumping to the existing "bpp = 4" branch.
#   64-bit: 0x67d2 (file 0x57d2) "xor ecx,ecx" 31 c9 -> "jmp 0x6778" eb a4
#   32-bit: 0x6b47 (file 0x5b47) "xor edi,edi" 31 ff -> "jmp 0x6af3" eb aa
# Refuses to touch a file whose bytes don't match (different gralloc build).
# usage: patch-gralloc.sh <in gralloc.gbm.so> <out>
set -euo pipefail
in=$1 out=$2
bytes() { od -An -t x1 -j $(($2)) -N "$3" "$1" | tr -d ' \n'; }
if [ "$(bytes "$in" 0x57d2 4)" = "31c9eb05" ] && [ "$(bytes "$in" 0x5778 7)" = "b904000000eb5c" ]; then
  off=0x57d2 new='\xeb\xa4' kind=64-bit
elif [ "$(bytes "$in" 0x5b47 4)" = "31ffeb05" ] && [ "$(bytes "$in" 0x5af3 7)" = "bf04000000eb56" ]; then
  off=0x5b47 new='\xeb\xaa' kind=32-bit
else
  echo "unexpected bytes: not the known redroid 14 gralloc.gbm.so" >&2; exit 1
fi
cp "$in" "$out"
printf "$new" | dd of="$out" bs=1 seek=$((off)) conv=notrunc status=none
echo "patched $kind: $(bytes "$out" $off 4)"
