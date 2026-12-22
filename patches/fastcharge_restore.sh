#!/bin/bash
# Restore July Shockwave fast-charging drivers on top of kernel-tree-6.
# Charging config and merlin DTS are identical; charger/battery driver
# code differs (mtk_charger.c, smb1351-charger.c, Makefile obj-y, ...).
set -e
echo 'fastcharge: restoring Shockwave charger/battery drivers'
rm -rf /tmp/shockwave-kernel
git clone --depth=1 -b shockwave https://github.com/MrShockWAVEog/android_kernel_xiaomi_mt6768-s.git /tmp/shockwave-kernel
for d in drivers/power/supply/mediatek/charger drivers/power/supply/mediatek/battery drivers/misc/mediatek/typec/fusb302b; do
  echo "fastcharge: diff $d (tree-6 vs shockwave)"
  diff -qr "$d" "/tmp/shockwave-kernel/$d" || true
  cp -a "/tmp/shockwave-kernel/$d/." "$d/"
done
cp -a /tmp/shockwave-kernel/drivers/power/supply/mediatek/Makefile drivers/power/supply/mediatek/Makefile
grep -n smb1351 drivers/power/supply/mediatek/charger/Makefile || true
echo 'fastcharge: done'
