#!/bin/bash
# Package kernel + dtb + dtbo + modules into AnyKernel3 zip.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash on Windows: stop /work being rewritten to C:/Program Files/Git/work

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONTAINER="${CONTAINER:-spacewar-build}"

docker exec -i "$CONTAINER" bash <<'EOF'
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash on Windows: stop /work being rewritten to C:/Program Files/Git/work

AK=/work/ak3-spacewar
KOUT=/work/kernel-los/out
DTS_DIR="$KOUT/arch/arm64/boot/dts/vendor/qcom"

# Sanity check
if [ ! -d "$AK" ] || [ ! -f "$AK/anykernel.sh" ]; then
  echo "[!] AnyKernel3 missing at $AK — run 02-clone-sources.sh"
  exit 1
fi

# Pull latest in case there were upstream tweaks
cd "$AK" && git fetch --depth=1 origin spacewar 2>/dev/null && git reset --hard origin/spacewar 2>/dev/null || true

# Clean old artefacts
rm -f "$AK/Image" "$AK/dtb" "$AK/dtbo.img"
rm -rf "$AK/modules/vendor/lib/modules"/*

# Image
cp "$KOUT/arch/arm64/boot/Image" "$AK/Image"

# Concatenate all DTBs into one + build dtbo from .dtbo overlays
cat "$DTS_DIR"/*.dtb > "$AK/dtb"
python3 /work/kernel-los/scripts/mkdtboimg.py create "$AK/dtbo.img" --page_size=4096 "$DTS_DIR"/*.dtbo

# Flat /vendor/lib/modules layout
KVER="$(cat "$KOUT/include/config/kernel.release")"
FLAT="$AK/modules/vendor/lib/modules"
mkdir -p "$FLAT"

# Copy freshly-built in-tree kernel modules (flat)
find "$KOUT/modules_install/lib/modules" -name '*.ko' -exec cp {} "$FLAT/" \; 2>/dev/null || true
echo "[+] Copied $(find "$FLAT" -maxdepth 1 -name '*.ko' 2>/dev/null | wc -l) kernel modules into flat /vendor/lib/modules/"

# Copy out-of-tree Realtek drivers if present
for ko in 8188eu.ko 88x2bu.ko 8821cu.ko; do
  if [ -f "/work/modules-FINAL/$ko" ]; then
    cp "/work/modules-FINAL/$ko" "$FLAT/"
  else
    echo "[warn] missing /work/modules-FINAL/$ko — skipping"
  fi
done

# Seed metadata before flat depmod
cp "$KOUT/modules.builtin" "$FLAT/" 2>/dev/null || true
cp "$KOUT/modules.builtin.modinfo" "$FLAT/" 2>/dev/null || true

# Re-run depmod against Module.symvers & System.map and fail on unresolved symbols
mkdir -p "$AK/modules/vendor/lib/modules/$KVER"
cp "$FLAT"/*.ko "$AK/modules/vendor/lib/modules/$KVER/"
depmod -b "$AK/modules/vendor" -E "$KOUT/Module.symvers" -F "$KOUT/System.map" -e "$KVER" \
  2>&1 | tee /tmp/depmod.log || true

if grep -qiE "needs unknown symbol|disagrees about version" /tmp/depmod.log; then
  echo "[!] depmod symbol mismatch detected:"
  grep -iE "needs unknown symbol|disagrees about version" /tmp/depmod.log || true
  exit 1
fi

mv "$AK/modules/vendor/lib/modules/$KVER"/modules.* "$FLAT/" 2>/dev/null || true
rm -rf "$AK/modules/vendor/lib/modules/$KVER"

echo "[+] Modules + metadata in $FLAT:"
ls "$FLAT" | head -20
echo "..."
echo "[+] Total .ko files: $(find "$FLAT" -maxdepth 1 -name '*.ko' 2>/dev/null | wc -l)"

# Pack
cd "$AK"
ZIP=/work/spacewar-nethunter-FINAL.zip
rm -f "$ZIP"
zip -qr9 "$ZIP" . -x "*.git*" "*README.md*" "*placeholder*"
echo "[+] Built: $(ls -lh "$ZIP")"
echo "[+] Kernel version inside: $KVER"
EOF

# Pull the zip into repo root output/
mkdir -p "$REPO_ROOT/output"
docker cp "$CONTAINER:/work/spacewar-nethunter-FINAL.zip" "$REPO_ROOT/output/"
ls -lh "$REPO_ROOT/output/"
