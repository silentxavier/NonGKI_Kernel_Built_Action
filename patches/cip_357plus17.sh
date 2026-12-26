#!/usr/bin/env bash
# canisMajor CIP backport: selected 4.14.357+1..+17 fixes from
# MrShockWAVEog/android_kernel_xiaomi_mt6768-s branch personal.
# Exact CIP range: 92634d3c87e65992a24297e2643e196661cf00b5 (last personal
# commit before +1) .. Linux 4.14.357+17 bump. 362 commits incl. 17 bumps.
# Selection: skip version bumps (final EXTRAVERSION set below), skip commits
# touching only non-arm64 arch/Documentation/tools/samples, skip empty
# (already in base), skip 3 known conflicts:
#  7b81191 move_mount feature (base lacks include/linux/lsm_hook_defs.h)
#  e11dd25 tracing kprobe (context differs in base)
#  6a8edef compiler-gcc SANITIZE_ADDRESS (KASAN/gcc only, clang build)
# Any other conflict fails the build for a real fix.
set -euo pipefail
git config user.name cip-backport
git config user.email cip-backport@localhost
BASE=$(git rev-parse HEAD)
echo "CIP base: $BASE"
grep -q '^EXTRAVERSION = -openela' Makefile
git remote add cip-src https://github.com/MrShockWAVEog/android_kernel_xiaomi_mt6768-s.git 2>/dev/null || true
git fetch --depth=1500 cip-src personal
python3 - "$BASE" <<'PY'
import subprocess, re, collections, sys
base=sys.argv[1]
def git(*a, check=False):
    r=subprocess.run(['git']+list(a), text=True, capture_output=True, errors='replace')
    if check and r.returncode: raise SystemExit(r.stdout+r.stderr)
    return r
start='92634d3c87e65992a24297e2643e196661cf00b5'
log=git('log','--reverse','--format=%H%x09%s','FETCH_HEAD',check=True).stdout.splitlines()
bumps={}
for line in log:
    sha,subj=line.split('\t',1)
    m=re.fullmatch(r'Linux 4\.14\.357\+(\d+)',subj)
    if m: bumps[int(m.group(1))]=sha
assert sorted(bumps)==list(range(1,18)), bumps
commits=git('rev-list','--reverse',f'{start}..{bumps[17]}',check=True).stdout.split()
print('CIP range commits:',len(commits),start,'..',bumps[17],flush=True)
assert len(commits)==362, len(commits)
known_conflicts={
 '7b81191d2dee070fc1081538c435f5aa4439dfb4',
 'e11dd25035ee54e32098181a6ef5626a064165f0',
 '6a8edef9065ec04ac90ec10678c7d4646a3aa555'}
def relevant(files):
    for f in files:
        if f.startswith(('Documentation/','tools/','samples/')): continue
        if f.startswith('arch/') and not f.startswith(('arch/arm64/','arch/arm/')): continue
        return True
    return False
inc=1; counts=collections.Counter(); status=collections.Counter()
for sha in commits:
    subj=git('log','-1','--format=%s',sha).stdout.strip()
    files=git('diff-tree','--no-commit-id','--name-only','-r',sha).stdout.splitlines()
    cur=inc
    if re.fullmatch(r'Linux 4\.14\.357\+\d+',subj):
        st='version-bump-skip'
    elif sha in known_conflicts or sha.startswith('1919300bd995'):
        st='known-conflict-skip'
    elif not relevant(files):
        st='irrelevant-skip'
    else:
        r=git('cherry-pick','--no-commit',sha)
        if r.returncode==0:
            if git('diff','--cached','--name-only').stdout.strip():
                git('commit','-q','-m',subj,check=True); st='clean'
            else:
                git('reset','-q','--hard','HEAD'); st='empty'
        else:
            un=git('diff','--name-only','--diff-filter=U').stdout.splitlines()
            print('UNEXPECTED CONFLICT',cur,sha,subj,un,flush=True)
            git('cherry-pick','--abort'); git('reset','-q','--hard','HEAD')
            raise SystemExit(1)
    counts[cur]+=1; status[(cur,st)]+=1
    print(f"CIP +{cur} {sha[:12]} {st} {subj}",flush=True)
    if re.fullmatch(r'Linux 4\.14\.357\+\d+',subj): inc+=1
for i in range(1,18):
    print(f"CIP summary +{i}: total={counts[i]} clean={status[(i,'clean')]} empty={status[(i,'empty')]} irrelevant={status[(i,'irrelevant-skip')]} known-conflict={status[(i,'known-conflict-skip')]} bump={status[(i,'version-bump-skip')]}")
print('CIP applied clean:',sum(v for (i,s),v in status.items() if s=='clean'))
PY
sed -i 's/^EXTRAVERSION = -openela/EXTRAVERSION = +17/' Makefile
grep '^EXTRAVERSION' Makefile
git add Makefile
git commit -q -m 'Linux 4.14.357+17 (selected CIP backport)'
echo "CIP diff vs base:"
git diff --shortstat "$BASE" HEAD
git diff --stat "$BASE" HEAD | tail -5
