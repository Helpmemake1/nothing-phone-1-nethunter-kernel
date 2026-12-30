#!/bin/bash
# Configure kernel — DETERMINISTIC approach (uses local running-config.gz).
set -e
export MSYS_NO_PATHCONV=1
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CONTAINER=spacewar-build
ENABLE_ATH9K_HTC="${ENABLE_ATH9K_HTC:-0}"
ENABLE_WIREGUARD="${ENABLE_WIREGUARD:-0}"
ENABLE_CIFS="${ENABLE_CIFS:-0}"

USE_DETERMINISTIC=1
if [ ! -f "$REPO_ROOT/running-config.gz" ]; then
  echo "[!] running-config.gz NOT found in $REPO_ROOT"
  exit 1
fi

echo "[+] Using local $REPO_ROOT/running-config.gz"
docker cp "$REPO_ROOT/running-config.gz" "$CONTAINER:/tmp/running-config.gz"

docker exec -i \
  -e NH_FEATURES="${NH_FEATURES:-1}" \
  -e NH_FEATURES_NET="${NH_FEATURES_NET:-1}" \
  -e NH_FEATURES_USB="${NH_FEATURES_USB:-1}" \
  -e NH_FEATURES_GADGET="${NH_FEATURES_GADGET:-1}" \
  -e NH_FEATURES_GADGET_NET="${NH_FEATURES_GADGET_NET:-1}" \
  -e NH_FEATURES_DETECTORS="${NH_FEATURES_DETECTORS:-1}" \
  -e DEBUG_KERNEL="${DEBUG_KERNEL:-0}" \
  -e ENABLE_ATH9K_HTC="$ENABLE_ATH9K_HTC" \
  -e ENABLE_WIREGUARD="$ENABLE_WIREGUARD" \
  -e ENABLE_CIFS="$ENABLE_CIFS" \
  "$CONTAINER" bash <<'EOF'
set -e
export MSYS_NO_PATHCONV=1
cd /work/kernel-los

export ARCH=arm64 SUBARCH=arm64 LLVM=1 LLVM_IAS=1 CC=clang \
       CLANG_TRIPLE=clang \
       CROSS_COMPILE=aarch64-linux-gnu- \
       CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
       PATH=/work/aosp-clang/clang-r547379/bin:$PATH
unset LOCALVERSION

mkdir -p out
gunzip -c /tmp/running-config.gz > out/.config
make O=out olddefconfig | tail -3

if [ "${NH_FEATURES:-1}" = "1" ]; then
  echo "[*] NH_FEATURES=1 — enabling ath9k + USB/Wi-Fi flags"
  ./scripts/config --file out/.config \
    -m USBIP_CORE -m USBIP_VHCI_HCD -m USBIP_HOST -m USBIP_VUDC \
    --set-val USBIP_VHCI_HC_PORTS 8 --set-val USBIP_VHCI_NR_HCS 1 \
    -e WLAN_VENDOR_ATH -e WLAN_VENDOR_RALINK -e WLAN_VENDOR_MEDIATEK -e WLAN_VENDOR_BROADCOM \
    -m ATH -m ATH9K_COMMON -m ATH9K_HW -m ATH9K \
    -m ATH10K -m ATH10K_CORE -m ATH10K_USB \
    -m RT2X00 -m RT2X00_LIB_USB -m RT2800USB \
    -m MT76_CORE -m MT76_USB -m MT7601U \
    -m MAC80211_HWSIM \
    -m PACKET_DIAG -m UNIX_DIAG -m INET_DIAG
  if [ "$ENABLE_ATH9K_HTC" = "1" ]; then
    ./scripts/config --file out/.config -m ATH9K_HTC
  else
    ./scripts/config --file out/.config -d ATH9K_HTC
  fi
  make O=out olddefconfig | tail -3
fi

if [ "${NH_FEATURES_NET:-1}" = "1" ]; then
  [ "$ENABLE_WIREGUARD" = "1" ] && ./scripts/config --file out/.config -m WIREGUARD || ./scripts/config --file out/.config -d WIREGUARD
  [ "$ENABLE_CIFS" = "1" ] && ./scripts/config --file out/.config -m CIFS || ./scripts/config --file out/.config -d CIFS
  ./scripts/config --file out/.config -m NTFS_FS -e NTFS_RW
  make O=out olddefconfig | tail -3
fi

if [ "${NH_FEATURES_USB:-1}" = "1" ]; then
  ./scripts/config --file out/.config \
    -m USB_SERIAL -e USB_SERIAL_GENERIC \
    -m USB_SERIAL_FTDI_SIO -m USB_SERIAL_CH341 -m USB_SERIAL_PL2303 \
    -m USB_SERIAL_CP210X -m USB_SERIAL_OPTION -m USB_SERIAL_QUALCOMM \
    -m USB_SERIAL_WWAN -m USB_SERIAL_SIERRAWIRELESS -m USB_ACM
  make O=out olddefconfig | tail -3
fi

if [ "${NH_FEATURES_DETECTORS:-1}" = "1" ]; then
  ./scripts/config --file out/.config -e PRINTK_TIME --set-val LOG_BUF_SHIFT 19 -e CMDLINE_EXTEND
  make O=out olddefconfig | tail -3
  ./scripts/config --file out/.config --set-str CMDLINE \
    "cgroup_disable=pressure ramoops.record_size=2097152 ramoops.console_size=524288 ramoops.ftrace_size=1048576 ramoops.pmsg_size=524288 panic_print=15 log_buf_len=524288"
fi

grep -E "^(# )?CONFIG_(ATH|ATH9K|ATH9K_COMMON|ATH9K_HW|ATH9K_HTC|WIREGUARD|CIFS)[ =]" out/.config
EOF
