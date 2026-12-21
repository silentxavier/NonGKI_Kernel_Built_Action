#!/usr/bin/env python3
"""Fixups so kerncomp SUSFS v2.3.0 (4.14) builds on kernel-tree-6 +
MidoriSU xx. Run from the kernel tree root, after the kerncomp
susfs_patch_to_4.14.patch and before NoMount.

Build #32 failed in fs/stat.c: susfs_is_current_app_uid() and
STATX_SUS_KSTAT_* were used without including <linux/susfs_def.h>.
MidoriSU xx also expects the SUSFS task state in task_struct
(susfs_task_state / susfs_def_state) and the susfs_task_state_t /
susfs_state_t types, which the kerncomp patch does not provide.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path.cwd()


def edit(rel, fn):
    path = ROOT / rel
    if not path.exists():
        print(f"susfs_fixup: SKIP missing {rel}")
        return
    old = path.read_text()
    new = fn(old)
    if new != old:
        path.write_text(new)
        print(f"susfs_fixup: patched {rel}")
    else:
        print(f"susfs_fixup: already ok {rel}")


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
    ins = "#ifdef CONFIG_KSU_SUSFS\n#include <linux/susfs_def.h>\n#endif\n"
    lines.insert(last_inc + 1, ins)
    return "".join(lines)


# Files the kerncomp patch touches that may use SUSFS defines/helpers
# (STATX_SUS_*, TIF_*, AS_FLAGS_*, susfs_is_current_*) without
# including the header that defines them.
CANDIDATES = [
    "block/ioprio.c",
    "fs/namei.c",
    "fs/namespace.c",
    "fs/notify/fdinfo.c",
    "fs/proc/base.c",
    "fs/proc/cmdline.c",
    "fs/proc/fd.c",
    "fs/proc/task_mmu.c",
    "fs/proc_namespace.c",
    "fs/readdir.c",
    "fs/stat.c",
    "fs/statfs.c",
    "fs/super.c",
    "kernel/kallsyms.c",
    "kernel/sys.c",
    "mm/memory.c",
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
    m = re.search(r"\n(\tunsigned int\s+ptrace;\n)", src)
    if not m:
        raise SystemExit("susfs_fixup: ptrace anchor not in sched.h")
    ins = ("\n#ifdef CONFIG_KSU_SUSFS\n"
           "\tu64 susfs_task_state;\n"
           "\tu64 susfs_def_state;\n"
           "\tu64 susfs_last_fake_mnt_id;\n"
           "#endif\n")
    return src[:m.end()] + ins + src[m.end():]


edit("include/linux/sched.h", fix_sched)


def fix_def(src):
    if "susfs_task_state_t" in src:
        return src
    m = re.search(r"(#define SUSFS_VERSION[^\n]*\n)", src)
    if not m:
        m = re.search(r"(#ifndef[^
]*
#define[^
]*
)", src) or re.search(r"(#include[^
]*
)", src)
    ins = ("\n/* MidoriSU xx / SUSFS v2 task-state types (fixup) */\n"
           "typedef u64 susfs_task_state_t;\n"
           "typedef u64 susfs_state_t;\n"
           "typedef u64 susfs_def_state_t;\n")
    return src[:m.end()] + ins + src[m.end():]


edit("include/linux/susfs_def.h", fix_def)

# Diagnostics for the next failure, if any.
for rel in ["include/linux/sched.h", "include/linux/susfs_def.h",
            "fs/stat.c", "fs/susfs.c"]:
    path = ROOT / rel
    if path.exists():
        for i, line in enumerate(path.read_text().splitlines(), 1):
            if "susfs_task_state" in line or "susfs_def_state" in line \
                    or "susfs_state_t" in line or "susfs_def.h" in line:
                print(f"susfs_fixup: {rel}:{i}: {line.strip()}")
print("susfs_fixup: done")
