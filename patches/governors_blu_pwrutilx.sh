#!/bin/bash
set -euo pipefail

echo "=== Add blu_schedutil + pwrutilx governors (selectable only) ==="

KERNEL_DIR="$PWD"; test -f "${KERNEL_DIR}/kernel/sched/cpufreq_schedutil.c"
DEFCONFIG="${KERNEL_DIR}/arch/arm64/configs/merlin_defconfig"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

# mt6768 (begonia) 4.14 tree carrying both governors; WALT use is
# guarded by CONFIG_SCHED_WALT there, so it builds on this tree too.
git clone --depth=1 --branch Q-OSS-SLMK --filter=blob:none --sparse \
  https://github.com/Anonym3310/AkameKernel-begonia.git "${TMP_DIR}/src"
git -C "${TMP_DIR}/src" sparse-checkout set kernel/sched

cp "${TMP_DIR}/src/kernel/sched/cpufreq_blu_schedutil.c" \
   "${KERNEL_DIR}/kernel/sched/cpufreq_blu_schedutil.c"
cp "${TMP_DIR}/src/kernel/sched/cpufreq_pwrutilx.c" \
   "${KERNEL_DIR}/kernel/sched/cpufreq_pwrutilx.c"

grep -q '.name = "blu_schedutil"' "${KERNEL_DIR}/kernel/sched/cpufreq_blu_schedutil.c"
grep -q '.name = "pwrutilx"' "${KERNEL_DIR}/kernel/sched/cpufreq_pwrutilx.c"

python3 - "${KERNEL_DIR}" <<'PY'
import sys
from pathlib import Path

kernel = Path(sys.argv[1])

# Kconfig: selectable governors only. No CPU_FREQ_DEFAULT_GOV_* entry
# is added, so the default governor cannot change to either of these.
kconfig = kernel / "drivers/cpufreq/Kconfig"
text = kconfig.read_text()
if "config CPU_FREQ_GOV_BLU_SCHEDUTIL" not in text:
    anchor = "config CPU_FREQ_GOV_SCHEDUTIL\n"
    assert anchor in text, "schedutil Kconfig anchor not found"
    block = (
        "config CPU_FREQ_GOV_BLU_SCHEDUTIL\n"
        "\tbool \"'blu_schedutil' cpufreq policy governor\"\n"
        "\tdepends on CPU_FREQ && SMP\n"
        "\tselect CPU_FREQ_GOV_ATTR_SET\n"
        "\tselect IRQ_WORK\n"
        "\thelp\n"
        "\t  'blu_schedutil' - a schedutil derivative with modified\n"
        "\t  iowait boost and rate limits. Selectable at runtime only;\n"
        "\t  it is not offered as the default governor.\n"
        "\n"
        "config CPU_FREQ_GOV_PWRUTILX\n"
        "\tbool \"'pwrutilx' cpufreq policy governor\"\n"
        "\tdepends on CPU_FREQ && SMP\n"
        "\tselect CPU_FREQ_GOV_ATTR_SET\n"
        "\tselect IRQ_WORK\n"
        "\thelp\n"
        "\t  'pwrutilx' - a schedutil derivative tuned for lower\n"
        "\t  power. Selectable at runtime only; it is not offered\n"
        "\t  as the default governor.\n"
        "\n"
    )
    text = text.replace(anchor, block + anchor, 1)
    kconfig.write_text(text)
assert "CPU_FREQ_DEFAULT_GOV_BLU_SCHEDUTIL" not in kconfig.read_text()
assert "CPU_FREQ_DEFAULT_GOV_PWRUTILX" not in kconfig.read_text()

# Makefile: build both alongside schedutil.
makefile = kernel / "kernel/sched/Makefile"
text = makefile.read_text()
if "cpufreq_blu_schedutil.o" not in text:
    anchor = "obj-$(CONFIG_CPU_FREQ_GOV_SCHEDUTIL) += cpufreq_schedutil.o\n"
    assert anchor in text, "schedutil Makefile anchor not found"
    text = text.replace(
        anchor,
        anchor
        + "obj-$(CONFIG_CPU_FREQ_GOV_BLU_SCHEDUTIL) += cpufreq_blu_schedutil.o\n"
        + "obj-$(CONFIG_CPU_FREQ_GOV_PWRUTILX) += cpufreq_pwrutilx.o\n",
        1,
    )
    makefile.write_text(text)

# Defconfig: exactly one line per new config, default untouched.
defconfig = kernel / "arch/arm64/configs/merlin_defconfig"
lines = defconfig.read_text().splitlines()
assert lines.count("CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y") == 1, \
    "default governor is not schedutil; refusing to change it"
for cfg in ("CONFIG_CPU_FREQ_GOV_BLU_SCHEDUTIL",
            "CONFIG_CPU_FREQ_GOV_PWRUTILX"):
    lines = [line for line in lines
             if not line.startswith(cfg + "=")
             and line != "# " + cfg + " is not set"]
    lines.append(cfg + "=y")
defconfig.write_text("\n".join(lines) + "\n")
PY

# Verify: one line per config, default still schedutil.
test "$(grep -c '^CONFIG_CPU_FREQ_GOV_BLU_SCHEDUTIL=y$' "${DEFCONFIG}")" = "1"
test "$(grep -c '^CONFIG_CPU_FREQ_GOV_PWRUTILX=y$' "${DEFCONFIG}")" = "1"
grep -qx 'CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y' "${DEFCONFIG}"
! grep -q 'CONFIG_CPU_FREQ_DEFAULT_GOV_BLU_SCHEDUTIL\|CONFIG_CPU_FREQ_DEFAULT_GOV_PWRUTILX' "${DEFCONFIG}"
grep -E 'CONFIG_CPU_FREQ_(DEFAULT_GOV_SCHEDUTIL|GOV_BLU_SCHEDUTIL|GOV_PWRUTILX)' "${DEFCONFIG}"

echo "=== blu_schedutil + pwrutilx added; default remains schedutil ==="
