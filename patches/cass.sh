#!/bin/bash
# CASS (Capacity Aware Superset Scheduler) for 4.14 MT6768 merlin.
# One variable vs canismajor-bundle caeca01 (build120): fair wakeup placement
# only. RT class, governors, EAS/WALT/uclamp settings unchanged.
# Audit (cass-audit #2/#4): 4.14.357-openela, no existing CASS,
# arch_scale_cpu_capacity(sd,cpu), capacity_orig_of, WALT cpu_util/task_util,
# uclamp + schedtune present, SCHED_HMP off, NR_CPUS=8.
# Source: Sultan Alsawaf CASS as adapted for 4.14 in
# xellDart/android_kernel_xiaomi_sm6150 @29bc543 (GPL-2.0, header retained).
set -e
test -f kernel/sched/fair.c
! grep -q cass_select_task_rq_fair kernel/sched/fair.c
curl -fsSL https://raw.githubusercontent.com/xellDart/android_kernel_xiaomi_sm6150/29bc5431fadda8b9455ca3483e1ca4196aaeca52/kernel/sched/cass.c -o kernel/sched/cass.c
grep -q cass_select_task_rq_fair kernel/sched/cass.c
grep -q 'Sultan Alsawaf' kernel/sched/cass.c
python3 - <<'PY'
import pathlib, re, sys
cass = pathlib.Path('kernel/sched/cass.c'); s = cass.read_text()
fair_p = pathlib.Path('kernel/sched/fair.c'); fair = fair_p.read_text()
sched = pathlib.Path('kernel/sched/sched.h').read_text()
walt_h = pathlib.Path('kernel/sched/walt.h').read_text() if pathlib.Path('kernel/sched/walt.h').exists() else ''
cpuidle = pathlib.Path('include/linux/cpuidle.h').read_text()
# MT6768 fair.c cpu_util() is already WALT-aware (sysctl_sched_use_walt_cpu_util);
# QCOM cpu_util_cum() helper may not exist here.
if 'cpu_util_cum' not in fair + sched + walt_h:
    s2 = re.sub(r'cpu_util_cum\(([^,()]+),\s*0\)', r'cpu_util(\1)', s)
    print('cass: cpu_util_cum -> cpu_util', s != s2); s = s2
# Optional rq fields: neutralise only if absent on this tree.
for field in ('rt_avg', 'avg_irqload'):
    if field not in sched:
        s = s.replace('rq->' + field, '0'); print('cass: no rq->' + field)
if 'running_bw' not in sched:
    s = s.replace('rq->dl.running_bw', '0'); print('cass: no dl.running_bw')
for sym, where in [('arch_scale_cpu_capacity', fair+sched), ('capacity_orig_of', sched),
                   ('task_util_est', fair), ('sync_entity_load_avg', fair),
                   ('cpus_share_cache', fair), ('idle_cpu', fair),
                   ('idle_get_state', cpuidle+fair)]:
    print('cass audit', sym, sym in where)
    if sym not in where and sym in s:
        sys.exit('cass: missing required symbol ' + sym)
cass.write_text(s)
anchor = 'const struct sched_class fair_sched_class = {'
assert fair.count(anchor) == 1, fair.count(anchor)
hook = ('/* CASS: fair wakeup placement only (canismajor-cass). */\n'
        '#include "cass.c"\n'
        'static inline void *select_task_rq_fair_dummy(void)\n'
        '{ return (void *)select_task_rq_fair; }\n'
        '#define select_task_rq_fair cass_select_task_rq_fair\n\n')
fair_p.write_text(fair.replace(anchor, hook + anchor, 1))
print('cass: hooked fair_sched_class')
PY
grep -n 'cass.c\|cass_select_task_rq_fair' kernel/sched/fair.c kernel/sched/cass.c | head -20
echo CASS_PATCH_OK
