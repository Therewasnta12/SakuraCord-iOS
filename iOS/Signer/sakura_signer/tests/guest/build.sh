#!/bin/bash
# Builds the guest programs for Android and the host into $1.
set -euo pipefail
cd "$(dirname "$0")"
OUT=$1; mkdir -p "$OUT"
SYSROOT="$(rustc --print sysroot)"
LLD="$SYSROOT/lib/rustlib/$(rustc -vV | sed -n 's/host: //p')/bin/rust-lld"
# rust-lld links against the toolchain's own libLLVM.
export DYLD_LIBRARY_PATH="$SYSROOT/lib"
for level in 0 2 3; do
  mkdir -p "$OUT/O$level"
  for name in selftest selftest2; do
    clang -target aarch64-linux-android21 -O$level -fPIC -ffreestanding -fstack-protector-strong -mno-outline-atomics -c $name.c -o "$OUT/$name.o"
    "$LLD" -flavor gnu -shared --hash-style=both -o "$OUT/O$level/lib$name.so" "$OUT/$name.o"
  done
done
# A stand-in anisette library, laid out as the real pair is.
mkdir -p "$OUT/fake"
clang -target aarch64-linux-android21 -O2 -fPIC -ffreestanding -c fakeadi.c -o "$OUT/fakeadi.o"
"$LLD" -flavor gnu -shared --hash-style=both -o "$OUT/fake/libstoreservicescore.so" "$OUT/fakeadi.o"
cp "$OUT/O2/libselftest2.so" "$OUT/fake/libCoreADI.so"
clang -O2 -dynamiclib selftest.c -o "$OUT/libselftest_host.dylib"
