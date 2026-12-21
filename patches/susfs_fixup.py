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
int susfs_add_sus_path_loop(void __user *arg);
int susfs_set_hide_sus_mnts_for_non_su_procs(void __user *arg);
int susfs_set_hide_sus_mnts_for_all_procs(void __user *arg);
int susfs_add_sus_map(void __user *arg);
int susfs_enable_log(void __user *arg);
int susfs_set_avc_log_spoofing(void __user *arg);
int susfs_set_priority_uid_filter(void __user *arg);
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
int susfs_add_sus_path_loop(void __user *arg) { return -ENOSYS; }
int susfs_set_hide_sus_mnts_for_non_su_procs(void __user *arg) { return -ENOSYS; }
int susfs_set_hide_sus_mnts_for_all_procs(void __user *arg) { return -ENOSYS; }
int susfs_add_sus_map(void __user *arg) { return -ENOSYS; }
int susfs_enable_log(void __user *arg) { return 0; }
int susfs_set_avc_log_spoofing(void __user *arg) { return -ENOSYS; }
int susfs_set_priority_uid_filter(void __user *arg) { return -ENOSYS; }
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
