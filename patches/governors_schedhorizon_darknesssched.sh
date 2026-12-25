#!/usr/bin/env bash
# Add schedhorizon + darknesssched as selectable-only governors.
# Default remains schedutil: no CPU_FREQ_DEFAULT_GOV_* entry is added
# for either new governor, and merlin_defconfig is forced to
# CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y.
# Sources: cbendot/android_kernel_xiaomi_sm6125 (4.14, same
# schedutil/boosted_cpu_util lineage as this tree), pinned commit.
set -euo pipefail
SRC="https://raw.githubusercontent.com/cbendot/android_kernel_xiaomi_sm6125/e758fbe71ad3e36ebbd8d092ef44135f46c1df46/kernel/sched"
curl -fsSL "$SRC/cpufreq_schedhorizon.c" -o kernel/sched/cpufreq_schedhorizon.c
curl -fsSL "$SRC/cpufreq_darknesssched.c" -o kernel/sched/cpufreq_darknesssched.c
# mt6768 tree has no <linux/display_state.h>; treat display as always on
# (darknesssched then simply never takes its screen-off frequency path).
sed -i '/#include <linux\/display_state.h>/d' kernel/sched/cpufreq_darknesssched.c
sed -i 's/is_display_on()/true/g' kernel/sched/cpufreq_darknesssched.c
grep -q '"schedhorizon"' kernel/sched/cpufreq_schedhorizon.c
grep -q '"darknesssched"' kernel/sched/cpufreq_darknesssched.c
! grep -q 'display_state' kernel/sched/cpufreq_darknesssched.c
python3 - <<'PY'
import re, sys
# --- drivers/cpufreq/Kconfig: selectable-only GOV entries ---
p = 'drivers/cpufreq/Kconfig'
s = open(p).read()
if 'config CPU_FREQ_GOV_SCHEDHORIZON' not in s:
    block = '''config CPU_FREQ_GOV_SCHEDHORIZON
\tbool "schedhorizon"
\tdepends on CPU_FREQ
\tselect CPU_FREQ_GOV_COMMON
\thelp
\t  Schedhorizon governor (selectable only, not default).

config CPU_FREQ_GOV_DARKNESSSCHED
\tbool "darknesssched"
\tdepends on CPU_FREQ
\tselect CPU_FREQ_GOV_COMMON
\thelp
\t  DarknessSched governor (selectable only, not default).

'''
    for anchor in ('config CPU_FREQ_GOV_BLU_SCHEDUTIL',
                   'config CPU_FREQ_GOV_PWRUTILX',
                   'config CPU_FREQ_GOV_SCHEDUTIL'):
        if anchor in s:
            s = s.replace(anchor, block + anchor, 1)
            break
    else:
        sys.exit('Kconfig anchor not found')
    open(p, 'w').write(s)
# --- kernel/sched/Makefile ---
p = 'kernel/sched/Makefile'
s = open(p).read()
if 'cpufreq_schedhorizon.o' not in s:
    lines = ('obj-$(CONFIG_CPU_FREQ_GOV_SCHEDHORIZON) += cpufreq_schedhorizon.o\n'
             'obj-$(CONFIG_CPU_FREQ_GOV_DARKNESSSCHED) += cpufreq_darknesssched.o\n')
    m = re.search(r'^.*cpufreq_(blu_schedutil|pwrutilx|schedutil)\.o.*$', s, re.M)
    if not m:
        sys.exit('Makefile anchor not found')
    s = s[:m.end()] + '\n' + lines.rstrip('\n') + s[m.end():]
    open(p, 'w').write(s)
# --- merlin_defconfig: enable both, default stays schedutil ---
p = 'arch/arm64/configs/merlin_defconfig'
ls = open(p).read().splitlines()
out = []
for l in ls:
    if re.match(r'CONFIG_CPU_FREQ_GOV_(SCHEDHORIZON|DARKNESSSCHED)=', l):
        continue
    if re.match(r'# CONFIG_CPU_FREQ_GOV_(SCHEDHORIZON|DARKNESSSCHED) is not set', l):
        continue
    m = re.match(r'CONFIG_CPU_FREQ_DEFAULT_GOV_(\w+)=y', l)
    if m and m.group(1) != 'SCHEDUTIL':
        out.append('# CONFIG_CPU_FREQ_DEFAULT_GOV_%s is not set' % m.group(1))
        continue
    out.append(l)
if 'CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y' not in out:
    out.append('CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y')
if 'CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y' not in out:
    out.append('CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y')
out.append('CONFIG_CPU_FREQ_GOV_SCHEDHORIZON=y')
out.append('CONFIG_CPU_FREQ_GOV_DARKNESSSCHED=y')
open(p, 'w').write('\n'.join(out) + '\n')
print('schedhorizon+darknesssched wired, default=schedutil')
PY
grep -q '^CONFIG_CPU_FREQ_GOV_SCHEDHORIZON=y' arch/arm64/configs/merlin_defconfig
grep -q '^CONFIG_CPU_FREQ_GOV_DARKNESSSCHED=y' arch/arm64/configs/merlin_defconfig
grep -q '^CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y' arch/arm64/configs/merlin_defconfig
! grep -Eq '^CONFIG_CPU_FREQ_DEFAULT_GOV_(SCHEDHORIZON|DARKNESSSCHED)=y' arch/arm64/configs/merlin_defconfig
grep -E 'CPU_FREQ_(DEFAULT_)?GOV_(SCHEDUTIL|SCHEDHORIZON|DARKNESSSCHED)' arch/arm64/configs/merlin_defconfig
