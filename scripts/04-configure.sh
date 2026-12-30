#!/bin/bash
# Configure kernel — DETERMINISTIC approach (matches running kernel byte-for-byte).
set -e
export MSYS_NO_PATHCONV=1
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CONTAINER=spacewar-build

USE_DETERMINISTIC=1
if [ ! -f "$REPO_ROOT/running-config.gz" ]; then
  echo "[!] running-config.gz NOT found in build-repo."
  echo "    Pull it from your phone first:"
  echo "      adb pull /proc/config.gz running-config.gz"
  echo "    Falling back to defconfig+merge approach (config drift risk)."
  USE_DETERMINISTIC=0
else
  echo "[+] Using deterministic running-config.gz from build-repo (fetched via curl inside container)"
fi

docker exec -i \
  -e NH_FEATURES="${NH_FEATURES:-1}" \
  -e NH_FEATURES_NET="${NH_FEATURES_NET:-1}" \
  -e NH_FEATURES_USB="${NH_FEATURES_USB:-1}" \
  -e NH_FEATURES_GADGET="${NH_FEATURES_GADGET:-1}" \
  -e NH_FEATURES_GADGET_NET="${NH_FEATURES_GADGET_NET:-1}" \
  -e NH_FEATURES_DETECTORS="${NH_FEATURES_DETECTORS:-1}" \
  -e DEBUG_KERNEL="${DEBUG_KERNEL:-0}" \
  $CONTAINER bash <<EOF
set -e
export MSYS_NO_PATHCONV=1
cd /work/kernel-los

export ARCH=arm64 SUBARCH=arm64 LLVM=1 LLVM_IAS=1 CC=clang \
       CLANG_TRIPLE=clang \
       CROSS_COMPILE=aarch64-linux-gnu- \
       CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
       PATH=/work/aosp-clang/clang-r547379/bin:\$PATH
unset LOCALVERSION

mkdir -p out

if [ "$USE_DETERMINISTIC" = "1" ]; then
  curl -sSLf "https://raw.githubusercontent.com/Helpmemake1/nothing-phone-1-nethunter-kernel/master/running-config.gz" \
    -o /tmp/running-config.gz
  gunzip -c /tmp/running-config.gz > out/.config
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
else
  make O=out vendor/lahaina-qgki_defconfig | tail -3
  ./scripts/kconfig/merge_config.sh -m -O out out/.config arch/arm64/configs/vendor/debugfs.config | tail -3
  ./scripts/config --file out/.config \
    -d ATH9K_HTC \
    -d LOCALVERSION_AUTO \
    -e LTO_CLANG \
    -e CFI_CLANG -e CFI_CLANG_SHADOW \
    -e BPF_JIT_DEFAULT_ON -e ARCH_WANT_DEFAULT_BPF_JIT \
    -e NFS_FS -e NFS_V3 -e NFS_V4 -e NFSD -e NFSD_V3 -e NFSD_V4 \
    -e USBIP_CORE -e USBIP_VHCI_HCD \
    -e PACKET_DIAG \
    --set-str LOCALVERSION ""
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
fi

if [ "\${NH_FEATURES:-1}" = "1" ]; then
  echo "[*] NH_FEATURES=1 — enabling verified NetHunter feature flags"
  ./scripts/config --file out/.config \
    -m USBIP_CORE -m USBIP_VHCI_HCD -m USBIP_HOST -m USBIP_VUDC \
    --set-val USBIP_VHCI_HC_PORTS 8 --set-val USBIP_VHCI_NR_HCS 1 \
    -m BT_HCIBTUSB -e BT_HCIBTUSB_AUTOSUSPEND \
    -e BT_HCIBTUSB_BCM -e BT_HCIBTUSB_MTK -e BT_HCIBTUSB_RTL \
    -m BT_HCIVHCI \
    -e WLAN_VENDOR_RALINK -e WLAN_VENDOR_MEDIATEK \
    -e WLAN_VENDOR_ATH -e WLAN_VENDOR_BROADCOM \
    -e WLAN_VENDOR_INTERSIL -e WLAN_VENDOR_ZYDAS \
    -m MT76_CORE -m MT76_USB -m MT76x0U -m MT76x2U -m MT7601U \
    -m RT2X00 -m RT2X00_LIB_USB -m RT2800USB \
    -e RT2800USB_RT33XX -e RT2800USB_RT3573 -e RT2800USB_RT35XX \
    -e RT2800USB_RT53XX -e RT2800USB_RT55XX -e RT2800USB_UNKNOWN \
    -m ATH9K -m ATH9K_HTC -m ATH10K -m ATH10K_USB \
    -m PRISM2_USB -m RSI_91X -m RSI_USB \
    -e HID_PID \
    -m MAC80211_HWSIM \
    -m LIB80211 -m LIB80211_CRYPT_WEP -m LIB80211_CRYPT_CCMP -m LIB80211_CRYPT_TKIP \
    -m NFS_FS -m NFS_V3 -m NFS_V4 -m NFSD -e NFSD_V3 -e NFSD_V4 \
    -m PACKET_DIAG -m UNIX_DIAG -m INET_DIAG \
    -e NETFILTER_XT_MATCH_MULTIPORT \
    -d CFG80211_WEXT -d MAC80211_MESH
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
fi

if [ "\${NH_FEATURES_NET:-1}" = "1" ]; then
  echo "[*] NH_FEATURES_NET=1 — Batch 5 (verified safe set, NO downgrades, NO CAN)"
  ./scripts/config --file out/.config \
    -m WIREGUARD \
    -m USB_NET_CDC_NCM -m USB_NET_CDC_EEM -m USB_NET_CDC_MBIM -m USB_WDM \
    -m PPP_ASYNC -m PPP_SYNC_TTY -e PPP_FILTER -e PPP_MULTILINK \
    -e L2TP_V3 -m L2TP_IP -m L2TP_ETH -m L2TP_DEBUGFS \
    -m NET_ACT_BPF -m NET_ACT_MIRRED -m NET_ACT_NAT -m NET_ACT_PEDIT \
    -m NTFS_FS -e NTFS_RW \
    -m CIFS -e CIFS_UPCALL -e CIFS_XATTR -e CIFS_POSIX -e CIFS_DFS_UPCALL \
    -m MEDIA_SUPPORT -e MEDIA_DIGITAL_TV_SUPPORT -e MEDIA_USB_SUPPORT \
    -m I2C_MUX -m DVB_CORE -e DVB_USB_V2 -e DVB_USB_RTL28XXU
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
fi

if [ "\${NH_FEATURES_USB:-1}" = "1" ]; then
  echo "[*] NH_FEATURES_USB=1 — Batch 6: USB Serial + ACM + cellular + audio/printer host"
  ./scripts/config --file out/.config \
    -m USB_SERIAL -e USB_SERIAL_GENERIC \
    -m USB_SERIAL_FTDI_SIO -m USB_SERIAL_CH341 -m USB_SERIAL_PL2303 \
    -m USB_SERIAL_CP210X -m USB_SERIAL_OPTION -m USB_SERIAL_QUALCOMM \
    -m USB_SERIAL_WWAN \
    -m USB_SERIAL_SIERRAWIRELESS -m USB_SERIAL_KEYSPAN -m USB_SERIAL_NAVMAN \
    -m USB_ACM \
    -m USB_NET_HUAWEI_CDC_NCM -m USB_NET_QMI_WWAN \
    -m USB_AUDIO \
    -m USB_PRINTER
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
fi

if [ "\${NH_FEATURES_GADGET:-1}" = "1" ]; then
  echo "[*] NH_FEATURES_GADGET=1 — Batch 7: USB gadget MTP/PTP/UVC/PRINTER"
  ./scripts/config --file out/.config \
    -e USB_CONFIGFS_F_MTP -e USB_CONFIGFS_F_PTP \
    -e USB_CONFIGFS_F_UVC \
    -e USB_CONFIGFS_F_PRINTER
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
fi

if [ "\${NH_FEATURES_GADGET_NET:-1}" = "1" ]; then
  echo "[*] NH_FEATURES_GADGET_NET=1 — Batch 8 (RISKY): USB gadget RNDIS + ECM + EEM"
  ./scripts/config --file out/.config \
    -e USB_CONFIGFS_RNDIS \
    -e USB_CONFIGFS_ECM \
    -e USB_CONFIGFS_EEM
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
fi

if [ "\${NH_FEATURES_DETECTORS:-1}" = "1" ]; then
  echo "[*] NH_FEATURES_DETECTORS=1 — Batch 9: 512KB log_buf + timestamps + extended ramoops"
  ./scripts/config --file out/.config \
    -e PRINTK_TIME \
    --set-val LOG_BUF_SHIFT 19 \
    -e CMDLINE_EXTEND
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
  ./scripts/config --file out/.config --set-str CMDLINE \
    "cgroup_disable=pressure ramoops.record_size=2097152 ramoops.console_size=524288 ramoops.ftrace_size=1048576 ramoops.pmsg_size=524288 panic_print=15 log_buf_len=524288"
fi

if [ "\${DEBUG_KERNEL:-0}" = "1" ] && [ "\${NH_FEATURES_DETECTORS:-1}" = "0" ]; then
  echo "[*] DEBUG_KERNEL=1 (NH_FEATURES_DETECTORS=0 fallback) — minimal debug"
  ./scripts/config --file out/.config -e PRINTK_TIME -e CMDLINE_EXTEND
  ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
  ./scripts/config --file out/.config --set-str CMDLINE \
    "cgroup_disable=pressure ramoops.record_size=1048576 ramoops.ftrace_size=524288 panic_print=15"
fi

echo
echo "=== Sanity check (target running kernel: 5.4.302-qgki-gf431f6e13653) ==="
for f in ARM64 ARCH_LAHAINA COMPAT EXFAT_FS CFI_CLANG CFI_CLANG_SHADOW LTO_CLANG \
         WLAN_VENDOR_REALTEK ATH9K_HTC \
         HID USB_F_HID USB_F_MASS_STORAGE USB_F_GSI \
         NFS_FS NFSD USBIP_CORE USBIP_VHCI_HCD PACKET_DIAG \
         WIREGUARD USB_RTL8152 USB_NET_AX88179_178A \
         USB_NET_CDC_NCM USB_NET_CDC_MBIM USB_WDM \
         NETFILTER_NETLINK_QUEUE NETFILTER_NETLINK_ACCT \
         NTFS_FS CIFS PPTP L2TP L2TP_V3 PPP_MULTILINK NET_CLS_BPF \
         BPF_JIT_DEFAULT_ON LOCALVERSION; do
  v=\$(grep "^CONFIG_\${f}=" out/.config | head -1)
  [ -z "\$v" ] && v=\$(grep "^# CONFIG_\${f} is not set" out/.config | head -1)
  echo "  \${v:-CONFIG_\${f}: NOT_SET}"
done
EOF
