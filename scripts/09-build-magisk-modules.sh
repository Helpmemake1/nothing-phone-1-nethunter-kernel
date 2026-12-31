#!/bin/bash
# Pack each magisk-modules/<module>/ source tree into a flashable .zip.
# Outputs land in magisk-modules/build/.
set -euo pipefail
export MSYS_NO_PATHCONV=1

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$REPO_ROOT/magisk-modules"
BUILD_DIR="$SRC_DIR/build"
CONTAINER="${CONTAINER:-spacewar-build}"
SKIP_EMPTY_BATCH5="${SKIP_EMPTY_BATCH5:-1}"

mkdir -p "$BUILD_DIR"
rm -f "$BUILD_DIR"/*.zip

# Ensure zip is available in the container
docker exec "$CONTAINER" bash -c 'command -v zip >/dev/null || (apt-get update -qq && apt-get install -y --no-install-recommends zip >/dev/null)'

for module_dir in "$SRC_DIR"/*/; do
  [ -d "$module_dir" ] || continue
  module=$(basename "$module_dir")
  case "$module" in
    build|external) continue ;;
  esac
  [ -f "$module_dir/module.prop" ] || { echo "[skip] $module — no module.prop"; continue; }

  if [ "$SKIP_EMPTY_BATCH5" = "1" ]; then
    case "$module" in
      nh-batch5-vpn|nh-batch5-storage)
        if ! find "$module_dir" -name '*.ko' | grep -q .; then
          echo "[skip] $module — no .ko artifacts staged"
          continue
        fi
        ;;
    esac
  fi

  out_zip="$BUILD_DIR/$module.zip"
  echo "[*] packing $module -> $(basename "$out_zip")"

  tar c -C "$module_dir" --owner=0 --group=0 . | \
    docker exec -i "$CONTAINER" bash -c '
      set -euo pipefail
      rm -rf /tmp/zipsrc /tmp/out.zip
      mkdir -p /tmp/zipsrc && cd /tmp/zipsrc && tar xf -
      find . -type f \( -name "*.sh" -o -name "module.prop" \) -exec sed -i "s/\r$//" {} +
      [ -f post-fs-data.sh ]   && chmod 755 post-fs-data.sh
      [ -f service.sh ]        && chmod 755 service.sh
      [ -f customize.sh ]      && chmod 755 customize.sh
      [ -d system/bin ]        && find system/bin -type f -name "*.sh" -exec chmod 755 {} +
      [ -d system/addon.d ]    && find system/addon.d -type f -name "*.sh" -exec chmod 755 {} +
      [ -f META-INF/com/google/android/update-binary ] && chmod 755 META-INF/com/google/android/update-binary
      zip -qr9 /tmp/out.zip .
      cat /tmp/out.zip
      rm -rf /tmp/zipsrc /tmp/out.zip
    ' > "$out_zip"

  size=$(stat -c%s "$out_zip" 2>/dev/null || wc -c < "$out_zip")
  [ "$size" -gt 0 ] || { echo "[!] $module: empty zip"; exit 1; }
  echo "    [+] $size bytes"
done

count=$(find "$BUILD_DIR" -maxdepth 1 -name '*.zip' | wc -l)
echo
echo "[+] Built $count module zips in $BUILD_DIR"
[ "$count" -gt 0 ] && ls -lh "$BUILD_DIR"/*.zip || true
