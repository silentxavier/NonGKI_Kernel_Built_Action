#!/usr/bin/env python3
"""SUSFS fixups for kernel-tree-6 + MidoriSU xx + NoMount.
Run from kernel tree root after SUSFS patch, before NoMount.

#37: upstream susfs4ksu kernel-4.14 (v1.5.5) vs MidoriSU xx v2 API:
SUSFS_MAGIC, CMD_SUSFS_ADD_SUS_PATH_LOOP / HIDE_SUS_MNTS_FOR_NON_SU /
ADD_SUS_MAP / ENABLE_AVC_LOG_SPOOFING / SET_PRIORITY_UID_FILTER and
susfs_add_sus_path_loop / set_hide_sus_mnts_for_non_su_procs /
add_sus_map / enable_log / parse_priority_app_strings /
start_sdcard_monitor_fn missing; supercall passes void** arg.
Shim defines + stubs below (stubs return -ENOSYS/0).
"""
import pathlib
import re

ROOT = pathlib.Path.cwd()
NL = chr(10)


def edit(rel, fn):
    path = ROOT / rel
    if not path.exists():
        print(f"susfs_fixup: SKIP missing {rel}", flush=True)
        return
    old = path.read_text()
    new = fn(old)
    if new != old:
        path.write_text(new)
        print(f"susfs_fixup: patched {rel}", flush=True)
    else:
        print(f"susfs_fixup: already ok {rel}", flush=True)


def add_def_include(src):
    if "linux/susfs_def.h" in src or "linux/susfs.h" in src:
        return src
    lines = src.splitlines(True)
    last_inc = -1
    for i, line in enumerate(lines[:80]):
        if line.startswith("#include"):
            last_inc = i
    if last_inc < 0:
        raise SystemExit("susfs_fixup: no #include anchor found")
    ins = "#ifdef CONFIG_KSU_SUSFS" + NL + "#include <linux/susfs_def.h>" + NL + "#endif" + NL
    lines.insert(last_inc + 1, ins)
    return "".join(lines)


CANDIDATES = [
    "block/ioprio.c", "fs/namei.c", "fs/namespace.c",
    "fs/notify/fdinfo.c", "fs/proc/base.c", "fs/proc/cmdline.c",
    "fs/proc/fd.c", "fs/proc/task_mmu.c", "fs/proc_namespace.c",
    "fs/readdir.c", "fs/stat.c", "fs/statfs.c", "fs/super.c",
    "kernel/kallsyms.c", "kernel/sys.c", "mm/memory.c",
    "security/selinux/avc.c",
]
TOKENS = ("STATX_SUS", "TIF_NON_ROOT", "TIF_SUSFS", "AS_FLAGS_SUS",
          "susfs_is_current", "INODE_STATE_SUS", "susfs_task_state",
          "susfs_def_state")
for rel in CANDIDATES:
    path = ROOT / rel
    if path.exists() and any(t in path.read_text() for t in TOKENS):
        edit(rel, add_def_include)


def fix_sched(src):
    if "susfs_task_state" in src:
        return src
    m = re.search(NL + r"(\tunsigned int\s+ptrace;" + NL + ")", src)
    if not m:
        raise SystemExit("susfs_fixup: ptrace anchor not in sched.h")
    ins = (NL + "#ifdef CONFIG_KSU_SUSFS" + NL
           + "\tu64 susfs_task_state;" + NL
           + "\tu64 susfs_def_state;" + NL
           + "\tu64 susfs_last_fake_mnt_id;" + NL
           + "#endif" + NL)
    return src[:m.end()] + ins + src[m.end():]


edit("include/linux/sched.h", fix_sched)

V2_DEFINES = [
    ("SUSFS_MAGIC", "0xFAFAFAFA"),
    ("CMD_SUSFS_ADD_SUS_PATH_LOOP", "0x55553"),
    ("CMD_SUSFS_HIDE_SUS_MNTS_FOR_NON_SU_PROCS", "0x55560"),
    ("CMD_SUSFS_HIDE_SUS_MNTS_FOR_ALL_PROCS", "0x55561"),
    ("CMD_SUSFS_ENABLE_AVC_LOG_SPOOFING", "0x60010"),
    ("CMD_SUSFS_ADD_SUS_MAP", "0x60020"),
    ("CMD_SUSFS_SET_PRIORITY_UID_FILTER", "0x60030"),
]


def fix_def(src):
    out = src
    if "susfs_task_state_t" not in out:
        m = re.search(r"#ifndef[^" + NL + r"]*" + NL + r"#define[^" + NL + r"]*" + NL, out)
        if not m:
            m = re.search(r"#include[^" + NL + r"]*" + NL, out)
        pos = m.end() if m else 0
        ins = (NL + "typedef unsigned long long susfs_task_state_t;" + NL
               + "typedef unsigned long long susfs_state_t;" + NL
               + "typedef unsigned long long susfs_def_state_t;" + NL)
        out = out[:pos] + ins + out[pos:]
    for name, val in V2_DEFINES:
        if name not in out:
            out += NL + "#ifndef " + name + NL + "#define " + name + " " + val + NL + "#endif" + NL
    return out


edit("include/linux/susfs_def.h", fix_def)

SHIM_DECLS = """
/* MidoriSU xx v2 shim on susfs kernel-4.14 (fixup) */
void susfs_add_sus_path_loop(void __user **user_info);
void susfs_set_hide_sus_mnts_for_non_su_procs(void __user **user_info);
int susfs_set_hide_sus_mnts_for_all_procs(void __user *arg);
void susfs_add_sus_map(void __user **user_info);
void susfs_enable_log(void __user **user_info);
void susfs_set_avc_log_spoofing(void __user **user_info);
void susfs_set_priority_uid_filter(void __user **user_info);
void susfs_parse_priority_app_strings(void);
void susfs_start_sdcard_monitor_fn(void);
"""


def fix_susfs_h(src):
    if "susfs_add_sus_path_loop" in src:
        return src
    idx = src.rfind("#endif")
    if idx < 0:
        return src + SHIM_DECLS
    return src[:idx] + SHIM_DECLS + src[idx:]


edit("include/linux/susfs.h", fix_susfs_h)

SHIM_IMPL = """
/* MidoriSU xx v2 shim stubs on susfs kernel-4.14 (fixup) */
void susfs_add_sus_path_loop(void __user **user_info) { return; }
void susfs_set_hide_sus_mnts_for_non_su_procs(void __user **user_info) { return; }
int susfs_set_hide_sus_mnts_for_all_procs(void __user *arg) { return; }
void susfs_add_sus_map(void __user **user_info) { return; }
void susfs_enable_log(void __user **user_info) { return 0; }
void susfs_set_avc_log_spoofing(void __user **user_info) { return; }
void susfs_set_priority_uid_filter(void __user **user_info) { return; }
void susfs_parse_priority_app_strings(void) { }
void susfs_start_sdcard_monitor_fn(void) { }
"""


def fix_susfs_c(src):
    if "susfs_add_sus_path_loop" in src:
        return src
    return src + SHIM_IMPL


edit("fs/susfs.c", fix_susfs_c)


def fix_supercall(src):
    return re.sub(r"(susfs_\w+)\(arg\)", r"\1((void __user *)arg)", src)


edit("drivers/kernelsu/supercall/supercall.c", fix_supercall)


def fix_task_mmu(src):
    start = src.find("static void smap_gather_stats")
    if start < 0:
        return src
    end = src.find(NL + "}" + NL, start)
    if end < 0:
        return src
    body = src[start:end].replace("return 0;", "return;")
    return src[:start] + body + src[end:]


edit("fs/proc/task_mmu.c", fix_task_mmu)
print("susfs_fixup: done", flush=True)


# MidoriSU xx (susfs v2 API) calls these from supercall.c / setuid_hook.c,
# but susfs kernel-4.14 v1.5.5 declares/defines none of them (run #38:
# implicit-function-declaration). setuid_hook.c only includes
# <linux/susfs_def.h>, supercall.c includes <linux/susfs.h>, so the
# declarations must go into both headers; implementations go to fs/susfs.c.
V2_DECLS = """
void susfs_get_enabled_features(void __user **user_info);
void susfs_show_variant(void __user **user_info);
void susfs_show_version(void __user **user_info);
void susfs_set_current_proc_no_su(void);
void susfs_set_current_proc_umounted(void);
void susfs_set_current_proc_umounted_for_zygote_next(void);
"""


def fix_v2_decls(src):
    if "susfs_show_version" in src:
        return src
    idx = src.rfind("#endif")
    if idx < 0:
        return src + V2_DECLS
    return src[:idx] + V2_DECLS + src[idx:]


edit("include/linux/susfs.h", fix_v2_decls)
edit("include/linux/susfs_def.h", fix_v2_decls)

V2_IMPL = r"""
/* MidoriSU xx v2 API on susfs v1.5.5 (fixup): supercall/setuid helpers */
void susfs_show_version(void __user **user_info)
{
    char buf[16] = "v1.5.5";
    if (copy_to_user(*user_info, buf, sizeof(buf)))
        pr_err("susfs: copy_to_user failed in susfs_show_version\\n");
}
void susfs_show_variant(void __user **user_info)
{
    char buf[16] = "NON-GKI";
    if (copy_to_user(*user_info, buf, sizeof(buf)))
        pr_err("susfs: copy_to_user failed in susfs_show_variant\\n");
}
void susfs_get_enabled_features(void __user **user_info)
{
    char buf[512] = {0};
#ifdef CONFIG_KSU_SUSFS_SUS_PATH
    strcat(buf, "CONFIG_KSU_SUSFS_SUS_PATH\\n");
#endif
#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT
    strcat(buf, "CONFIG_KSU_SUSFS_SUS_MOUNT\\n");
#endif
#ifdef CONFIG_KSU_SUSFS_SUS_KSTAT
    strcat(buf, "CONFIG_KSU_SUSFS_SUS_KSTAT\\n");
#endif
#ifdef CONFIG_KSU_SUSFS_TRY_UMOUNT
    strcat(buf, "CONFIG_KSU_SUSFS_TRY_UMOUNT\\n");
#endif
#ifdef CONFIG_KSU_SUSFS_SPOOF_UNAME
    strcat(buf, "CONFIG_KSU_SUSFS_SPOOF_UNAME\\n");
#endif
#ifdef CONFIG_KSU_SUSFS_OPEN_REDIRECT
    strcat(buf, "CONFIG_KSU_SUSFS_OPEN_REDIRECT\\n");
#endif
#ifdef CONFIG_KSU_SUSFS_SUS_SU
    strcat(buf, "CONFIG_KSU_SUSFS_SUS_SU\\n");
#endif
    if (copy_to_user(*user_info, buf, sizeof(buf)))
        pr_err("susfs: copy_to_user failed in susfs_get_enabled_features\\n");
}
void susfs_set_current_proc_no_su(void)
{
    current->susfs_task_state |= TASK_STRUCT_NON_ROOT_USER_APP_PROC;
}
void susfs_set_current_proc_umounted(void)
{
    current->susfs_task_state |= TASK_STRUCT_NON_ROOT_USER_APP_PROC;
}
void susfs_set_current_proc_umounted_for_zygote_next(void)
{
    current->susfs_task_state |= TASK_STRUCT_NON_ROOT_USER_APP_PROC;
}
"""


def fix_v2_impl(src):
    if "susfs_show_version" in src:
        return src
    return src + V2_IMPL


edit("fs/susfs.c", fix_v2_impl)
print("susfs_fixup: v2 supercall/setuid decls+impl added", flush=True)


# run #40: link failed only on susfs_extra_works (work_struct scheduled
# from setuid_hook.c; v2 fs/susfs.c defines it, v1.5.5 does not).
EXTRA_IMPL = r"""
#include <linux/workqueue.h>
static void susfs_extra_works_fn(struct work_struct *work) { }
DECLARE_WORK(susfs_extra_works, susfs_extra_works_fn);
"""


def fix_extra_works(src):
    if "susfs_extra_works" in src:
        return src
    return src + EXTRA_IMPL


edit("fs/susfs.c", fix_extra_works)
print("susfs_fixup: susfs_extra_works added", flush=True)

# rev3 run43: SUSFS v2.4 4.14 patch puts rollup_mode/last_vma sus_map block
# into smap_gather_stats (void) on kernel-tree-6; 4.14 show_smap has no
# rollup_mode and rollup is a separate loop. Strip misplaced block, add
# correct 4.14 checks in show_smap + show_smaps_rollup.
def fix_task_mmu(src):
    if 'rollup_mode' not in src and 'skip_sus_map_walk' not in src:
        return src
    def drop(m):
        return '' if ('rollup_mode' in m.group(0) or 'skip_sus_map_walk' in m.group(0)) else m.group(0)
    src = re.sub(r'#ifdef CONFIG_KSU_SUSFS_SUS_MAP\n(?:.*\n)*?#endif[^\n]*\n', drop, src)
    src = re.sub(r'[^\n]*skip_sus_map_walk:[^\n]*\n', '', src)
    chk = ('#ifdef CONFIG_KSU_SUSFS_SUS_MAP\n'
           '\tif (vma->vm_file && SUSFS_IS_INODE_SUS_MAP(file_inode(vma->vm_file))) {\n'
           '\t\tm_cache_vma(m, vma);\n\t\treturn SEQ_SKIP;\n\t}\n#endif\n')
    if 'return SEQ_SKIP' not in src:
        src = src.replace('\tstruct vm_area_struct *vma = v;\n', '\tstruct vm_area_struct *vma = v;\n' + chk, 1)
    roll = ('#ifdef CONFIG_KSU_SUSFS_SUS_MAP\n'
            '\t\tif (vma->vm_file && SUSFS_IS_INODE_SUS_MAP(file_inode(vma->vm_file)))\n'
            '\t\t\tcontinue;\n#endif\n')
    src = src.replace('\t\tsmap_gather_stats(vma, &mss);', roll + '\t\tsmap_gather_stats(vma, &mss);', 1)
    return src

edit('fs/proc/task_mmu.c', fix_task_mmu)

def fix_task_mmu2(src):
    i = src.find('static int show_smap')
    if i < 0 or 'SEQ_SKIP' in src[i:i+2500]:
        return src
    chk = ('#ifdef CONFIG_KSU_SUSFS_SUS_MAP\n'
           '\tif (vma->vm_file && SUSFS_IS_INODE_SUS_MAP(file_inode(vma->vm_file))) {\n'
           '\t\tm_cache_vma(m, vma);\n\t\treturn SEQ_SKIP;\n\t}\n#endif\n')
    j = src.find('struct vm_area_struct *vma = v;', i)
    if j < 0:
        return src
    k = src.find('\n', j) + 1
    return src[:k] + chk + src[k:]

edit('fs/proc/task_mmu.c', fix_task_mmu2)
