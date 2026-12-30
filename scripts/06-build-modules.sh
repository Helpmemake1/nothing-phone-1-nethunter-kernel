#!/bin/bash
# Build Realtek out-of-tree .ko modules and validate symbols via depmod.
set -euo pipefail
export MSYS_NO_PATHCONV=1

CONTAINER="${CONTAINER:-spacewar-build}"
STRICT_DEPMOD="${STRICT_DEPMOD:-1}"

docker exec -i -e STRICT_DEPMOD="$STRICT_DEPMOD" "$CONTAINER" bash -s <<'EOF'
set -euo pipefail
export MSYS_NO_PATHCONV=1

KOUT="/work/kernel-los/out"
MOD_FINAL="/work/modules-FINAL"
MOD_STAGE="/work/modules-STAGE"
TOOLCHAIN_BIN="/work/aosp-clang/clang-r547379/bin"

export PATH="${TOOLCHAIN_BIN}:${PATH}"
J="$(nproc)"

STRIP_BIN="${TOOLCHAIN_BIN}/llvm-strip"
if [ ! -x "$STRIP_BIN" ]; then
  STRIP_BIN="$(command -v llvm-strip || command -v aarch64-linux-gnu-strip || command -v strip)"
fi

MAKE_ARGS=(
  ARCH=arm64
  CROSS_COMPILE=aarch64-linux-gnu-
  CC=clang
  LLVM=1
  LLVM_IAS=1
  CLANG_TRIPLE=aarch64-linux-gnu-
  "KSRC=${KOUT}"
  "KBUILD_OUTPUT=${KOUT}"
  CONFIG_PLATFORM_I386_PC=n
  CONFIG_PLATFORM_ANDROID_ARM64=y
  "KCFLAGS=-fno-stack-protector"
)

rm -rf "$MOD_FINAL" "$MOD_STAGE"
mkdir -p "$MOD_FINAL" "$MOD_STAGE"

for d in /work/rtl8188eus /work/88x2bu-20210702 /work/8821cu-20210916; do
  [ -d "$d" ] || { echo "[skip] $d missing"; continue; }
  echo "[*] Building $(basename "$d")..."
  make -C "$d" "${MAKE_ARGS[@]}" clean >/dev/null 2>&1 || true
  make -C "$d" "${MAKE_ARGS[@]}" -j"$J"

  mapfile -t kos < <(find "$d" -maxdepth 2 -name '*.ko' | sort)
  [ "${#kos[@]}" -gt 0 ] || { echo "[!] $(basename "$d"): no .ko produced"; exit 1; }

  for ko in "${kos[@]}"; do
    base="$(basename "$ko")"
    cp "$ko" "$MOD_FINAL/$base"
    "$STRIP_BIN" --strip-debug "$MOD_FINAL/$base"
    echo "[+] $(basename "$d"): $base ($(du -h "$MOD_FINAL/$base" | awk '{print $1}') stripped)"
  done
done

if [ -f "${KOUT}/include/config/kernel.release" ]; then
  KREL="$(cat "${KOUT}/include/config/kernel.release")"
  LIB_DIR="${MOD_STAGE}/lib/modules/${KREL}"
  mkdir -p "$LIB_DIR"
  cp "$MOD_FINAL"/*.ko "$LIB_DIR/"
  if command -v depmod >/dev/null 2>&1 && [ -f "${KOUT}/Module.symvers" ]; then
    depmod -b "$MOD_STAGE" -E "${KOUT}/Module.symvers" "$KREL" 2>&1 | tee "${MOD_FINAL}/depmod.log" || true
    if grep -qE "needs unknown symbol|disagrees about version" "${MOD_FINAL}/depmod.log"; then
      echo "[!] Unresolved module symbols detected in depmod.log"
      [ "$STRICT_DEPMOD" = "1" ] && exit 1
    fi
  fi
fi

echo
echo "[+] Vermagic check:"
for f in "$MOD_FINAL"/*.ko; do
  printf "  %-18s %s\n" "$(basename "$f")" "$(strings "$f" | grep -m1 '^vermagic=' || true)"
done
EOF
