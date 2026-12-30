#!/bin/bash
# Repack a LineageOS 24.0 stock boot.img with the freshly built kernel Image
# using magiskboot inside the Docker build container.
#
# Usage:
#   scripts/08-pack-boot-img.sh [TAG] [PATH_TO_24.0_BOOT_IMG] [SERIAL]
#   STOCK_BOOT=/path/to/boot-24.0.img scripts/08-pack-boot-img.sh v1.1.2-los24
#
# Output:
#   output/nethunter-24.0-${TAG}-boot.img
set -euo pipefail
export MSYS_NO_PATHCONV=1

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CONTAINER="${CONTAINER:-spacewar-build}"
TAG="${1:-latest}"
SERIAL="${3:-}"
STOCK_BOOT="${2:-${STOCK_BOOT:-}}"

if [ -z "$STOCK_BOOT" ]; then
  echo "[!] Missing LineageOS 24.0 stock boot.img path."
  echo "    Pass it as argument 2 or set STOCK_BOOT:"
  echo "      scripts/08-pack-boot-img.sh $TAG /path/to/lineage-24.0-boot.img"
  exit 1
fi

if [ ! -f "$STOCK_BOOT" ]; then
  echo "[!] Stock boot.img not found at: $STOCK_BOOT"
  exit 1
fi

OUT="$REPO_ROOT/output/nethunter-24.0-${TAG}-boot.img"
mkdir -p "$REPO_ROOT/output"

# Stream stock boot.img into container via stdin (avoids Windows docker-cp path bugs).
cat "$STOCK_BOOT" | docker exec -i "$CONTAINER" bash -c 'cat > /work/stock-boot-24.0.img'

docker exec -i "$CONTAINER" bash <<'EOF'
set -euo pipefail
export MSYS_NO_PATHCONV=1

WORK=/tmp/repack-boot-24
rm -rf "$WORK" && mkdir -p "$WORK" && cd "$WORK"

cp /work/stock-boot-24.0.img boot.img
/work/ak3-spacewar/tools/magiskboot unpack boot.img >/dev/null

test -s /work/kernel-los/out/arch/arm64/boot/Image || {
  echo "[!] Built kernel Image missing — run scripts/05-build-kernel.sh first."
  exit 1
}

cp /work/kernel-los/out/arch/arm64/boot/Image kernel
/work/ak3-spacewar/tools/magiskboot repack boot.img new-boot.img >/dev/null
ls -lh new-boot.img
cp new-boot.img /work/repacked-boot-24.0.img
EOF

# Stream repacked image out via stdout.
docker exec "$CONTAINER" cat /work/repacked-boot-24.0.img > "$OUT"
echo "[+] Built: $(ls -lh "$OUT")"
echo
echo "[!] WARNING: This repacked boot.img is NOT Magisk-patched."
echo "    1. Copy $(basename "$OUT") to your phone and patch it in Magisk (Select and Patch a File)."
echo "    2. Verify your active slot first: fastboot getvar current-slot"
echo "    3. Flash the Magisk-patched image to your active boot slot (boot_a or boot_b):"
if [ -n "$SERIAL" ]; then
  echo "         adb -s $SERIAL reboot bootloader"
  echo "         fastboot -s $SERIAL flash boot_<slot> <magisk_patched_img>"
  echo "         fastboot -s $SERIAL reboot"
else
  echo "         adb reboot bootloader"
  echo "         fastboot flash boot_<slot> <magisk_patched_img>"
  echo "         fastboot reboot"
fi
