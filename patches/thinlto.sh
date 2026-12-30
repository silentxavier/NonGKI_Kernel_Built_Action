#!/bin/bash
set -e
# ThinLTO (clang, kernel 4.14, merlin): one config line each.
# Audit: arch/Kconfig LTO_CLANG + THINLTO, arm64 selects ARCH_SUPPORTS_LTO_CLANG/THINLTO,
# merlin_defconfig had no LTO lines; DISABLE_LTO empty, USE_CLANG=true, LD=ld.lld in config-xxksu.env.
./scripts/config --file arch/arm64/configs/merlin_defconfig --enable LTO_CLANG
./scripts/config --file arch/arm64/configs/merlin_defconfig --enable THINLTO
grep -E '^CONFIG_(LTO_CLANG|THINLTO)=y$' arch/arm64/configs/merlin_defconfig
