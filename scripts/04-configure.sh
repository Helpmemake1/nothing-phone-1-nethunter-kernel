--- a/scripts/04-configure.sh
+++ b/scripts/04-configure.sh
@@ -9,14 +9,10 @@
 
 USE_DETERMINISTIC=1
 if [ ! -f "$REPO_ROOT/running-config.gz" ]; then
-  echo "[!] running-config.gz NOT found in build-repo."
-  echo "    Pull it from your phone first:"
-  echo "      adb pull /proc/config.gz running-config.gz"
-  echo "    Falling back to defconfig+merge approach (config drift risk)."
-  USE_DETERMINISTIC=0
+  echo "[!] running-config.gz NOT found at $REPO_ROOT/running-config.gz"
+  exit 1
 else
-  echo "[+] Using deterministic running-config.gz from build-repo (fetched via curl inside container)"
+  echo "[+] Using local $REPO_ROOT/running-config.gz"
+  docker cp "$REPO_ROOT/running-config.gz" "$CONTAINER:/tmp/running-config.gz"
 fi
 
 docker exec -i \
@@ -39,8 +35,7 @@
 mkdir -p out
 
 if [ "$USE_DETERMINISTIC" = "1" ]; then
-  curl -sSLf "https://raw.githubusercontent.com/Helpmemake1/nothing-phone-1-nethunter-kernel/master/running-config.gz" \
-    -o /tmp/running-config.gz
   gunzip -c /tmp/running-config.gz > out/.config
   ARCH=arm64 PATH=\$PATH make O=out olddefconfig | tail -3
 else
