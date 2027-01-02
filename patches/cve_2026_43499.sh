#!/bin/bash
# CVE-2026-43499 (GhostLock): rtmutex remove_waiter() must clear the
# waiter's pi_blocked_on, not current's. On the futex PI requeue path
# current may not be the waiter owner, leaving a dangling pi_blocked_on
# to a stack rt_mutex_waiter (use-after-free / stack corruption).
set -e

FILE="kernel/locking/rtmutex.c"
if [ ! -f "$FILE" ]; then
  FILE="$GITHUB_WORKSPACE/kernel_workspace/android-kernel/kernel/locking/rtmutex.c"
fi

if grep -q 'waiter->task->pi_blocked_on = NULL;' "$FILE"; then
  echo "CVE-2026-43499: already patched"
  exit 0
fi

if ! grep -q 'current->pi_blocked_on = NULL;' "$FILE"; then
  echo "CVE-2026-43499: vulnerable line not found in $FILE" >&2
  exit 1
fi

sed -i 's/current->pi_blocked_on = NULL;/waiter->task->pi_blocked_on = NULL;/' "$FILE"

grep -q 'waiter->task->pi_blocked_on = NULL;' "$FILE"
if grep -q 'current->pi_blocked_on = NULL;' "$FILE"; then
  echo "CVE-2026-43499: patch verification failed" >&2
  exit 1
fi
echo "CVE-2026-43499: rtmutex remove_waiter patched"
