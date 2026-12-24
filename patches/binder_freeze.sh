#!/bin/bash
# Binder freeze ioctl backport for 4.14 (canisMajor-perf, MT6768/merlin).
# Audit: binderfs already in tree (drivers/android/binderfs.c, Kconfig
# default y) and priority inheritance already present (inherit_rt,
# min_prio, binder_set_priority); BINDER_FREEZE/BINDER_GET_FROZEN_INFO
# are absent. This adds only the freeze ioctls, following the
# android-4.19/common semantics proven in 4.14 trees (e.g. msm-4.14):
# mark proc frozen, record sync/async transactions arriving while
# frozen, report them via BINDER_GET_FROZEN_INFO. Transactions stay
# queued and are delivered on thaw, as upstream. Inert unless the
# ioctl is called. No defconfig change needed (binder already on).
set -e
cd "$GITHUB_WORKSPACE/kernel_workspace/android-kernel" 2>/dev/null || cd android-kernel 2>/dev/null || true
echo "binder_freeze: pwd=$(pwd)"
python3 - <<'PY'
import re, sys
def edit(path, fn):
    s = open(path).read(); orig = s; s = fn(s)
    assert s != orig, 'no change: ' + path
    open(path, 'w').write(s); print('patched', path)
def sub1(s, pat, repl, name):
    s2, n = re.subn(pat, repl, s, count=1)
    assert n == 1, 'anchor not found: ' + name
    return s2

def patch_h(s):
    assert 'BINDER_FREEZE' not in s, 'freeze already present'
    structs = ('struct binder_freeze_info {\n'
      '\t__u32 pid;\n\t__u32 enable;\n\t__u32 timeout_ms;\n};\n\n'
      'struct binder_frozen_status_info {\n'
      '\t__u32 pid;\n\t__u32 sync_recv;\n\t__u32 async_recv;\n};\n\n')
    s = sub1(s, r'(?m)^#define BINDER_WRITE_READ', structs + '#define BINDER_WRITE_READ', 'WRITE_READ')
    s = sub1(s, r'(?m)^(.*BINDER_SET_CONTEXT_MGR_EXT.*\n)',
      r'\1#define BINDER_FREEZE\t\t_IOW(BINDER, 14, struct binder_freeze_info)\n'
      '#define BINDER_GET_FROZEN_INFO\t_IOWR(BINDER, 15, struct binder_frozen_status_info)\n',
      'SET_CONTEXT_MGR_EXT')
    s = sub1(s, r'(?m)^(.*BR_DEAD_REPLY.*\n)',
      r"\1\tBR_TRANSACTION_PENDING_FROZEN = _IO('r', 19),\n", 'BR_DEAD_REPLY')
    return s
edit('include/uapi/linux/android/binder.h', patch_h)

FUNCS = r'''
/* Binder freeze backport (android-4.19/common semantics) */
static int binder_freeze(struct binder_freeze_info *info)
{
\tstruct binder_proc *proc;
\tint ret = -EINVAL;

\tif (!capable(CAP_SYS_ADMIN))
\t\treturn -EPERM;
\tmutex_lock(&binder_procs_lock);
\thlist_for_each_entry(proc, &binder_procs, proc_node) {
\t\tif (proc->pid != (int)info->pid)
\t\t\tcontinue;
\t\tproc->is_frozen = !!info->enable;
\t\tif (info->enable) {
\t\t\tproc->sync_recv = false;
\t\t\tproc->async_recv = false;
\t\t}
\t\tret = 0;
\t\tbreak;
\t}
\tmutex_unlock(&binder_procs_lock);
\treturn ret;
}

static int binder_get_frozen_info(struct binder_frozen_status_info *info)
{
\tstruct binder_proc *proc;
\tint ret = -EINVAL;

\tif (!capable(CAP_SYS_ADMIN))
\t\treturn -EPERM;
\tmutex_lock(&binder_procs_lock);
\thlist_for_each_entry(proc, &binder_procs, proc_node) {
\t\tif (proc->pid != (int)info->pid)
\t\t\tcontinue;
\t\tinfo->sync_recv = proc->sync_recv;
\t\tinfo->async_recv = proc->async_recv;
\t\tret = 0;
\t\tbreak;
\t}
\tmutex_unlock(&binder_procs_lock);
\treturn ret;
}

'''
CASES = r'''
\tcase BINDER_FREEZE: {
\t\tstruct binder_freeze_info info;

\t\tif (copy_from_user(&info, ubuf, sizeof(info))) {
\t\t\tret = -EFAULT;
\t\t\tgoto err;
\t\t}
\t\tret = binder_freeze(&info);
\t\tbreak;
\t}
\tcase BINDER_GET_FROZEN_INFO: {
\t\tstruct binder_frozen_status_info info;

\t\tif (copy_from_user(&info, ubuf, sizeof(info))) {
\t\t\tret = -EFAULT;
\t\t\tgoto err;
\t\t}
\t\tret = binder_get_frozen_info(&info);
\t\tif (!ret && copy_to_user(ubuf, &info, sizeof(info)))
\t\t\tret = -EFAULT;
\t\tbreak;
\t}
'''
def patch_c(s):
    assert 'is_frozen' not in s, 'freeze already present'
    s = sub1(s, r'(?m)^(\tbool is_dead;\n)',
      r'\1\tbool is_frozen;\n\tbool sync_recv;\n\tbool async_recv;\n', 'is_dead')
    n = s.count('target_proc = target_node->proc;')
    assert n == 1, 'target_proc anchor count=%d' % n
    s = s.replace('target_proc = target_node->proc;',
      'target_proc = target_node->proc;\n'
      '\tif (target_proc && target_proc->is_frozen && !reply) {\n'
      '\t\tif (tr->flags & TF_ONE_WAY)\n'
      '\t\t\ttarget_proc->async_recv = true;\n'
      '\t\telse\n'
      '\t\t\ttarget_proc->sync_recv = true;\n\t}')
    s = sub1(s, r'(?m)^(static long binder_ioctl\()', FUNCS + r'\1', 'binder_ioctl')
    s = sub1(s, r'(?m)^(\tcase BINDER_VERSION:)', CASES + r'\1', 'BINDER_VERSION case')
    return s
edit('drivers/android/binder.c', patch_c)
PY
grep -n "BINDER_FREEZE\|BINDER_GET_FROZEN_INFO\|is_frozen" include/uapi/linux/android/binder.h drivers/android/binder.c
echo "binder_freeze: OK"
