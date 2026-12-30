#!/bin/bash
# Build the kernel Image, dtbs, and modules using AOSP Clang r547379.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash on Windows: stop /work being rewritten to C:/Program Files/Git/work

CONTAINER="${CONTAINER:-spacewar-build}"

docker exec -i "$CONTAINER" bash <<'EOF'
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash on Windows: stop /work being rewritten to C:/Program Files/Git/work
cd /work/kernel-los

export PATH="/work/aosp-clang/clang-r547379/bin:${PATH}"
export ARCH=arm64 SUBARCH=arm64 LLVM=1 LLVM_IAS=1 CC=clang
export CLANG_TRIPLE=aarch64-linux-gnu-
export CROSS_COMPILE=aarch64-linux-gnu-
export CROSS_COMPILE_ARM32=arm-linux-gnueabi-
unset LOCALVERSION   # CONFIG_LOCALVERSION="-qgki" is set in running config; LOCALVERSION env stacks

# Pin exact LineageOS 24.0 vermagic suffix (no -dirty)
rm -f .scmversion
printf '%s\n' '-gf431f6e13653' > .scmversion

J="$(nproc)"
echo "[*] Building with AOSP Clang r547379 on $J threads..."
clang --version | head -1
time make O=out -j"$J" Image dtbs modules modules.builtin

echo
echo "[*] Installing modules to out/modules_install/ (preserving symbols for depmod)..."
rm -rf /work/kernel-los/out/modules_install
INSTALL_MOD_PATH=/work/kernel-los/out/modules_install \
  make O=out -j"$J" modules_install

test -s out/Module.symvers || { echo "[!] out/Module.symvers missing or empty"; exit 1; }

echo
echo "[+] Image: $(ls -lh out/arch/arm64/boot/Image)"
echo "[+] Kernel version: $(cat out/include/config/kernel.release)"
echo "[+] Module count built: $(find out/modules_install -name '*.ko' 2>/dev/null | wc -l)"
echo "[+] Wireless drivers built-in: $(grep -c wireless out/modules.builtin || true)"
EOF
