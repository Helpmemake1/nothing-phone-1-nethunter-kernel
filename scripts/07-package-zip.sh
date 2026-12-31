#!/bin/bash
# Stage AnyKernel3 payload, run depmod with Kbuild manifests, and pack output/spacewar-nethunter-FINAL.zip.
set -euo pipefail
export MSYS_NO_PATHCONV=1

CONTAINER="${CONTAINER:-spacewar-build}"
STRICT_DEPMOD="${STRICT_DEPMOD:-1}"

docker exec -i -e STRICT_DEPMOD="$STRICT_DEPMOD" "$CONTAINER" bash -s <<'EOF'
set -euo pipefail
export MSYS_NO_PATHCONV=1

AK3="/work/ak3-spacewar"
KOUT="/work/kernel-los/out"
MOD_FINAL="/work/modules-FINAL"
OUT_DIR="/work/output"
OUT_ZIP="${OUT_DIR}/spacewar-nethunter-FINAL.zip"

test -d "$AK3" || { echo "::error::Missing AnyKernel3 dir: $AK3"; exit 1; }
test -f "${KOUT}/arch/arm64/boot/Image" || { echo "::error::Missing kernel Image"; exit 1; }
test -f "${KOUT}/include/config/kernel.release" || { echo "::error::Missing kernel.release"; exit 1; }

KREL="$(cat "${KOUT}/include/config/kernel.release")"
MOD_ROOT="${AK3}/modules/vendor/lib/modules"
MOD_VER_DIR="${MOD_ROOT}/${KREL}"
KMOD_OUT_DIR="${KOUT}/lib/modules/${KREL}"

rm -rf "$MOD_ROOT" "$OUT_DIR"
mkdir -p "$MOD_VER_DIR" "$OUT_DIR"

# Copy kernel & dtb/dtbo payload into AnyKernel3 root
cp "${KOUT}/arch/arm64/boot/Image" "${AK3}/Image"
if [ -f "${KOUT}/arch/arm64/boot/dtbo.img" ]; then
  cp "${KOUT}/arch/arm64/boot/dtbo.img" "${AK3}/dtbo.img"
fi
DTB_SRC="$(find "${KOUT}/arch/arm64/boot/dts" -name '*.dtb' | head -n 1 || true)"
if [ -n "$DTB_SRC" ]; then
  cp "$DTB_SRC" "${AK3}/dtb"
fi

# Stage in-tree .ko files (with fallback search if lib/modules/$KREL is empty)
INTREE_COUNT=0
if [ -d "$KMOD_OUT_DIR" ]; then
  while IFS= read -r ko; do
    cp -f "$ko" "$MOD_VER_DIR/"
    INTREE_COUNT=$((INTREE_COUNT + 1))
  done < <(find "$KMOD_OUT_DIR" -name '*.ko')
fi
if [ "$INTREE_COUNT" -eq 0 ]; then
  echo "[!] No in-tree .ko in $KMOD_OUT_DIR; falling back to scan under $KOUT"
  while IFS= read -r ko; do
    case "$ko" in
      */scripts/*|*/tools/*|*/Documentation/*) continue ;;
    esac
    cp -f "$ko" "$MOD_VER_DIR/"
  done < <(find "$KOUT" -name '*.ko')
fi

# Stage Realtek out-of-tree .ko files
if [ -d "$MOD_FINAL" ]; then
  for ko in "$MOD_FINAL"/*.ko; do
    [ -f "$ko" ] && cp -f "$ko" "$MOD_VER_DIR/"
  done
fi

# Stage Kbuild manifests before depmod to avoid missing-file warnings
for m in modules.order modules.builtin modules.builtin.modinfo; do
  if [ -f "${KMOD_OUT_DIR}/${m}" ]; then
    cp -f "${KMOD_OUT_DIR}/${m}" "${MOD_VER_DIR}/${m}"
  elif [ -f "${KOUT}/${m}" ]; then
    cp -f "${KOUT}/${m}" "${MOD_VER_DIR}/${m}"
  fi
done

depmod -b "${AK3}/modules/vendor" -E "${KOUT}/Module.symvers" "$KREL" 2>&1 | tee /tmp/depmod.log || true
if grep -qE "needs unknown symbol|disagrees about version" /tmp/depmod.log; then
  echo "::error::depmod symbol mismatch detected"
  [ "$STRICT_DEPMOD" = "1" ] && exit 1
fi

# Flatten module tree for AnyKernel3 while keeping generated depmod metadata
if [ -d "$MOD_VER_DIR" ]; then
  for f in "${MOD_VER_DIR}"/*; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    case "$base" in
      modules.order|modules.builtin|modules.builtin.modinfo)
        rm -f "$f"
        ;;
      *)
        mv -f "$f" "${MOD_ROOT}/${base}"
        ;;
    esac
  done
  rmdir "$MOD_VER_DIR" 2>/dev/null || true
fi

# Pack AnyKernel3 zip with META-INF and anykernel.sh at archive root
(
  cd "$AK3"
  rm -f "$OUT_ZIP"
  zip -qr9 "$OUT_ZIP" . -x '*.git*'
)

echo "[+] Total .ko files: $(find "$MOD_ROOT" -maxdepth 1 -name '*.ko' | wc -l)"
ls -lh "$OUT_ZIP"
EOF
