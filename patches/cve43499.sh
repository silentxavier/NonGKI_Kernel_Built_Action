#!/bin/bash
set -e
# CVE-2026-43499 backport of upstream 3bfdc63936dd
# (rtmutex: Use waiter::task instead of current in remove_waiter()).
#
# remove_waiter() is also called for proxy locking, where current is
# not the task that owns the waiter. On this 4.14 tree it still used
# current for the pi_lock raw_spin_lock, the pi_blocked_on clearing
# and the rt_mutex_adjust_prio_chain() task (rt_mutex_dequeue() runs
# inside that pi_lock here, there is no pi_waiters plist_del).
# Replace every current inside remove_waiter() only with waiter->task;
# the rest of rtmutex.c legitimately uses current and is untouched.
# Run from the kernel source root, like the other patches/*.sh.

f=kernel/locking/rtmutex.c
test -f "$f"

sed -i '/^static void remove_waiter(/,/^}/s/\bcurrent\b/waiter->task/g' "$f"

echo "== remove_waiter() after CVE-2026-43499 backport =="
awk '/^static void remove_waiter\(/{p=1} p{print} p&&/^}/{exit}' "$f"

# Fail the build loudly if the backport did not take.
if awk '/^static void remove_waiter\(/{p=1} p{print} p&&/^}/{exit}' "$f" | grep -qw current; then
  echo "ERROR: current still used in remove_waiter()" >&2
  exit 1
fi
grep -q 'raw_spin_lock(&waiter->task->pi_lock);' "$f"
grep -q 'waiter->task->pi_blocked_on = NULL;' "$f"
grep -q 'raw_spin_unlock(&waiter->task->pi_lock);' "$f"
grep -q 'next_lock, NULL, waiter->task);' "$f"

echo "CVE-2026-43499: remove_waiter() now uses waiter->task"
