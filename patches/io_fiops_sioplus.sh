#!/bin/bash
# FIOPS + SIOPlus IO schedulers only. Default stays Maple.
# Shockwave personal has no FIOPS/SIOPlus (searched 2026-12-29), so use
# standard 4.14 sources pinned from AkameKernel-begonia (4.14) commit
# 934f89f831f092eaff948bba64eca3f3b0208a25.
set -euox pipefail
SRC="https://raw.githubusercontent.com/Anonym3310/AkameKernel-begonia/934f89f831f092eaff948bba64eca3f3b0208a25/block"
curl -fsSL "$SRC/fiops-iosched.c" -o block/fiops-iosched.c
curl -fsSL "$SRC/sioplus-iosched.c" -o block/sioplus-iosched.c
grep -Eq 'elevator_name[[:space:]]*=[[:space:]]*"fiops"' block/fiops-iosched.c
grep -Eq 'elevator_name[[:space:]]*=[[:space:]]*"sioplus"' block/sioplus-iosched.c
python3 - <<'PY'
import re, collections, pathlib
# block/Makefile
p = pathlib.Path("block/Makefile"); s = p.read_text()
for cfg, obj in [("IOSCHED_FIOPS", "fiops-iosched.o"), ("IOSCHED_SIOPLUS", "sioplus-iosched.o")]:
    line = "obj-$(CONFIG_%s) += %s\n" % (cfg, obj)
    if obj not in s:
        anchor = re.search(r"^obj-\$\(CONFIG_IOSCHED_MAPLE\).*\n", s, re.M)
        assert anchor, "maple Makefile anchor missing"
        s = s[:anchor.end()] + line + s[anchor.end():]
    assert s.count(obj) == 1, obj
p.write_text(s)
# block/Kconfig.iosched
p = pathlib.Path("block/Kconfig.iosched"); s = p.read_text()
if "config IOSCHED_FIOPS" not in s:
    add = (
        "config IOSCHED_FIOPS\n"
        "\ttristate \"FIOPS I/O scheduler\"\n"
        "\tdefault y\n"
        "\t---help---\n"
        "\t  Fair IOPS based IO scheduler. Selectable at runtime; not default.\n\n"
        "config IOSCHED_SIOPLUS\n"
        "\ttristate \"SIOPlus I/O scheduler\"\n"
        "\tdefault y\n"
        "\t---help---\n"
        "\t  Simple IO scheduler plus. Selectable at runtime; not default.\n\n"
    )
    anchor = "\nchoice\n"
    assert s.count(anchor) == 1, "choice anchor"
    s = s.replace(anchor, "\n" + add + "choice\n", 1)
if "config DEFAULT_MAPLE" not in s:
    add = (
        "config DEFAULT_MAPLE\n"
        "\tbool \"Maple\" if IOSCHED_MAPLE=y\n\n"
        "config DEFAULT_FIOPS\n"
        "\tbool \"FIOPS\" if IOSCHED_FIOPS=y\n\n"
        "config DEFAULT_SIOPLUS\n"
        "\tbool \"SIOPlus\" if IOSCHED_SIOPLUS=y\n\n"
    )
    anchor = "config DEFAULT_DEADLINE\n"
    assert s.count(anchor) == 1, "DEFAULT_DEADLINE anchor"
    s = s.replace(anchor, add + anchor, 1)
if 'default "maple" if DEFAULT_MAPLE' not in s:
    add = (
        "\tdefault \"maple\" if DEFAULT_MAPLE\n"
        "\tdefault \"fiops\" if DEFAULT_FIOPS\n"
        "\tdefault \"sioplus\" if DEFAULT_SIOPLUS\n"
    )
    anchor = '\tdefault "deadline" if DEFAULT_DEADLINE\n'
    assert s.count(anchor) == 1, "DEFAULT_IOSCHED anchor"
    s = s.replace(anchor, add + anchor, 1)
for name in ["IOSCHED_FIOPS", "IOSCHED_SIOPLUS", "DEFAULT_MAPLE", "DEFAULT_FIOPS", "DEFAULT_SIOPLUS"]:
    assert s.count("config " + name + "\n") == 1, name
p.write_text(s)
# merlin defconfig audit: one line per config, no duplicates.
# Dedupe whole file keeping last occurrence (Kconfig last-wins), then
# set the IO scheduler configs exactly once. Default stays Maple.
p = pathlib.Path("arch/arm64/configs/merlin_defconfig")
lines = p.read_text().splitlines()
def key(line):
    m = re.match(r"^(CONFIG_[A-Za-z0-9_]+)=", line) or re.match(r"^# (CONFIG_[A-Za-z0-9_]+) is not set$", line)
    return m.group(1) if m else None
last = {}
for i, line in enumerate(lines):
    k = key(line)
    if k:
        last[k] = i
dupes = [k for k, c in collections.Counter(filter(None, map(key, lines))).items() if c > 1]
print("defconfig duplicate configs removed (kept last):", sorted(dupes))
lines = [line for i, line in enumerate(lines) if not key(line) or last[key(line)] == i]
desired = [
    "CONFIG_IOSCHED_MAPLE=y",
    "CONFIG_IOSCHED_FIOPS=y",
    "CONFIG_IOSCHED_SIOPLUS=y",
    "CONFIG_DEFAULT_MAPLE=y",
    "# CONFIG_DEFAULT_FIOPS is not set",
    "# CONFIG_DEFAULT_SIOPLUS is not set",
    "# CONFIG_DEFAULT_CFQ is not set",
    "# CONFIG_DEFAULT_DEADLINE is not set",
    "# CONFIG_DEFAULT_NOOP is not set",
    'CONFIG_DEFAULT_IOSCHED="maple"',
]
want = {key(line) for line in desired}
lines = [line for line in lines if key(line) not in want] + desired
counts = collections.Counter(filter(None, map(key, lines)))
assert all(c == 1 for c in counts.values()), [k for k, c in counts.items() if c != 1]
for line in desired:
    assert lines.count(line) == 1, line
p.write_text("\n".join(lines) + "\n")
print("IO schedulers: fiops + sioplus built-in, default maple; defconfig audit clean")
PY
grep -E 'IOSCHED_(MAPLE|FIOPS|SIOPLUS)|DEFAULT_(MAPLE|FIOPS|SIOPLUS|IOSCHED)' arch/arm64/configs/merlin_defconfig
