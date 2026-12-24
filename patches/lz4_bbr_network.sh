#!/bin/bash
# canisMajor-perf package: LZ4 1.10 + arm64 asm (ZRAM), BBR+fq,
# fq_codel default qdisc, Westwood+ default CC, Hybla,
# tcp_slow_start_after_idle=0, tcp_mtu_probing=1 (baked defaults).
# HMP/EAS: audit only here; no change without proven mismatch.
set -euo pipefail
DEVICE="${1:-merlin}"
DEFCONFIG="arch/arm64/configs/${DEVICE}_defconfig"
echo "== patch package for ${DEVICE} =="
test -f "$DEFCONFIG"
for f in net/ipv4/tcp_bbr.c net/ipv4/tcp_hybla.c net/ipv4/tcp_westwood.c net/sched/sch_fq.c net/sched/sch_fq_codel.c; do test -f "$f" || { echo "MISSING $f"; exit 1; }; done
echo 'network sources present: bbr hybla westwood fq fq_codel'
rm -rf /tmp/kj-lz4
set -x; git clone --depth=1 -b lineage-18.1 --filter=blob:none --sparse https://github.com/KopsourcesORG/KosminorKernel-M1721.git /tmp/kj-lz4
(cd /tmp/kj-lz4 && git sparse-checkout set lib/lz4 include/linux crypto)
ls -R /tmp/kj-lz4/lib/lz4; test -f /tmp/kj-lz4/lib/lz4/lz4armv8/lz4armv8.S
test -f /tmp/kj-lz4/lib/lz4/lz4armv8/lz4accel.c
grep -RInE 'LZ4_VERSION|1\.10' /tmp/kj-lz4/lib/lz4/lz4.h | head -n 20 || true
rm -rf lib/lz4
cp -r /tmp/kj-lz4/lib/lz4 lib/lz4
cp /tmp/kj-lz4/include/linux/lz4.h include/linux/lz4.h
if [ -f /tmp/kj-lz4/crypto/lz4.c ]; then cp /tmp/kj-lz4/crypto/lz4.c crypto/lz4.c; fi
echo 'lib/lz4 now:'; ls lib/lz4
sed -i 's/default_compressor = "lzo"/default_compressor = "lz4"/' drivers/block/zram/zram_drv.c
grep -n 'default_compressor' drivers/block/zram/zram_drv.c | head
for f in $(grep -rlE 'sysctl_tcp_slow_start_after_idle[[:space:]]*=' net/ipv4/ || true); do sed -i -E 's/(sysctl_tcp_slow_start_after_idle[[:space:]]*=[[:space:]]*)[0-9]+/\10/' "$f"; echo "slow_start_after_idle patched: $f"; done
for f in $(grep -rlE 'sysctl_tcp_mtu_probing[[:space:]]*=' net/ipv4/ || true); do sed -i -E 's/(sysctl_tcp_mtu_probing[[:space:]]*=[[:space:]]*)[0-9]+/\11/' "$f"; echo "mtu_probing patched: $f"; done
grep -RnE 'sysctl_tcp_(slow_start_after_idle|mtu_probing)[[:space:]]*=' net/ipv4/ || echo 'WARN sysctl defaults not found; apply via Kucing Perf module'
echo '== HMP/EAS audit =='
grep -nE 'SCHED_HMP|SCHED_EAS|ENERGY|EAS' "$DEFCONFIG" || true
ls kernel/sched/ | grep -iE 'hmp|eas|energy' || true
set_cfg() {
  local line="$1" key="${1%%=*}"
  sed -i "/^${key}=/d; /^# ${key} is not set/d" "$DEFCONFIG"
  echo "$line" >> "$DEFCONFIG"
}
set_cfg 'CONFIG_CRYPTO_LZ4=y'
set_cfg 'CONFIG_LZ4_COMPRESS=y'
set_cfg 'CONFIG_LZ4_DECOMPRESS=y'
set_cfg 'CONFIG_ZRAM=y'
set_cfg 'CONFIG_NET_SCH_FQ=y'
set_cfg 'CONFIG_NET_SCH_FQ_CODEL=y'
set_cfg 'CONFIG_DEFAULT_FQ_CODEL=y'
set_cfg 'CONFIG_DEFAULT_NET_SCH="fq_codel"'
set_cfg 'CONFIG_TCP_CONG_CUBIC=y'
set_cfg 'CONFIG_TCP_CONG_BBR=y'
set_cfg 'CONFIG_TCP_CONG_WESTWOOD=y'
set_cfg 'CONFIG_TCP_CONG_HYBLA=y'
set_cfg 'CONFIG_DEFAULT_WESTWOOD=y'
set_cfg 'CONFIG_DEFAULT_TCP_CONG="westwood"'
echo '== defconfig package lines =='
grep -nE 'CONFIG_(CRYPTO_LZ4|LZ4_|ZRAM=|NET_SCH_FQ|DEFAULT_FQ|DEFAULT_NET_SCH|TCP_CONG_|DEFAULT_WESTWOOD|DEFAULT_TCP_CONG)' "$DEFCONFIG"
for k in CONFIG_CRYPTO_LZ4 CONFIG_NET_SCH_FQ CONFIG_NET_SCH_FQ_CODEL CONFIG_TCP_CONG_BBR CONFIG_TCP_CONG_HYBLA CONFIG_DEFAULT_TCP_CONG CONFIG_DEFAULT_NET_SCH; do c=$(grep -c "^${k}=" "$DEFCONFIG"); echo "$k count=$c"; test "$c" = 1; done
echo '== patch package done =='
