#!/usr/bin/env python3
"""Fixups so kerncomp SUSFS v2.3.0 (4.14) builds on kernel-tree-6 +
MidoriSU xx. Run from the kernel tree root, after the kerncomp
susfs_patch_to_4.14.patch and before NoMount.

#32 fs/stat.c: susfs_is_current_app_uid/STATX_SUS_KSTAT without
<linux/susfs_def.h>. MidoriSU xx expects susfs_task_state /
susfs_def_state in task_struct and susfs_task_state_t/susfs_state_t.
#33 SUSFS_VERSION is in susfs.h, not susfs_def.h.
#35 fs/proc/task_mmu.c void smap_gather_stats got 'return 0;'.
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


def fix_def(src):
    if "susfs_task_state_t" in src:
        return src
    m = re.search(r"#ifndef[^" + NL + r"]*" + NL + r"#define[^" + NL + r"]*" + NL, src)
    if not m:
        m = re.search(r"#include[^" + NL + r"]*" + NL, src)
    pos = m.end() if m else 0
    ins = (NL + "/* MidoriSU xx / SUSFS v2 task-state types (fixup) */" + NL
           + "typedef unsigned long long susfs_task_state_t;" + NL
           + "typedef unsigned long long susfs_state_t;" + NL
           + "typedef unsigned long long susfs_def_state_t;" + NL)
    return src[:pos] + ins + src[pos:]


edit("include/linux/susfs_def.h", fix_def)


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

for rel in ["include/linux/sched.h", "include/linux/susfs_def.h",
            "fs/stat.c", "fs/susfs.c"]:
    path = ROOT / rel
    if path.exists():
        for i, line in enumerate(path.read_text().splitlines(), 1):
            if "susfs_task_state" in line or "susfs_def_state" in line or "susfs_state_t" in line or "susfs_def.h" in line:
                print(f"susfs_fixup: {rel}:{i}: {line.strip()}", flush=True)
print("susfs_fixup: done", flush=True)
