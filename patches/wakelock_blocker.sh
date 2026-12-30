#!/bin/bash
# Wakelock blocker for 4.14 (merlin/xxksu build124 base).
# Hooks wakeup_source_activate() in drivers/base/power/wakeup.c, which
# covers kernel wakeup sources and userspace wakelocks (via pm_wake_lock).
# Conservative default blocklist: Wi-Fi scan, sensor and app wakelocks only.
# Whitelist is checked first and can never be blocked, even if a user adds
# a matching entry to the runtime blocklist:
#   WhatsApp, GMS, telephony/RIL, alarm/RTC.
# Runtime control: /sys/kernel/wakelock_blocker/{blocklist,enabled,
#   whitelist,blocked_count}
#   echo 'wifiscan,sensorservice' > .../blocklist
#   echo '' > .../blocklist   # block nothing
#   echo 0 > .../enabled      # disable entirely
# Matching is case-insensitive substring; tokens shorter than 3 chars are
# ignored. Boot untested: rollback is build124 (canismajor-nomount 217b8a5).
set -eu
F=drivers/base/power/wakeup.c
test -f "$F"
if grep -q wakelock_blocker_should_block "$F"; then echo 'wakelock_blocker: already applied'; exit 0; fi
python3 - "$F" <<'PYEOF'
import sys
p=sys.argv[1]; s=open(p).read()
inc='#include <linux/device.h>\n'
assert s.count(inc)==1, 'include anchor'
s=s.replace(inc, inc+'#include <linux/ctype.h>\n#include <linux/kobject.h>\n#include <linux/string.h>\n#include <linux/sysfs.h>\n',1)
code=r'''
/* wakelock_blocker: conservative, whitelist-first, runtime-editable. */
#define WL_BLOCKLIST_MAX 1024
static char wl_blocklist[WL_BLOCKLIST_MAX] =
    "wifiscan,wifi_scan,wlan_scan,scan_wake_lock,wifi_scan_lock,"
    "sensorservice,sensor_wakelock,sensors_wakelock,sensor_ind,"
    "syncloopwakelock,wakefulintentservice,*job*";
static DEFINE_SPINLOCK(wl_blocklist_lock);
static bool wl_enabled = true;
static atomic64_t wl_blocked_count = ATOMIC64_INIT(0);
/* Never blocked: WhatsApp, GMS, telephony/RIL, alarm/RTC. */
static const char *const wl_whitelist[] = {
    "whatsapp", "com.google.android.gms", "gms", "telephony",
    "com.android.phone", "ril", "alarm", "alarmmanager",
    "rtc_wake", "wakeup_alarm", NULL
};
static bool wl_contains_ci(const char *name, const char *pat, size_t plen)
{
    size_t nlen = strlen(name), i, j;
    if (!plen || plen > nlen)
        return false;
    for (i = 0; i + plen <= nlen; i++) {
        for (j = 0; j < plen; j++)
            if (tolower(name[i + j]) != tolower(pat[j]))
                break;
        if (j == plen)
            return true;
    }
    return false;
}
static bool wakelock_blocker_should_block(struct wakeup_source *ws)
{
    const char *name = ws->name;
    unsigned long flags;
    const char *p;
    int i;
    bool blocked = false;
    if (!name || !READ_ONCE(wl_enabled))
        return false;
    for (i = 0; wl_whitelist[i]; i++)
        if (wl_contains_ci(name, wl_whitelist[i], strlen(wl_whitelist[i])))
            return false;
    spin_lock_irqsave(&wl_blocklist_lock, flags);
    p = wl_blocklist;
    while (*p && !blocked) {
        const char *start;
        while (*p == ',' || *p == ';' || *p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')
            p++;
        start = p;
        while (*p && *p != ',' && *p != ';' && *p != ' ' && *p != '\t' && *p != '\n' && *p != '\r')
            p++;
        if (p - start >= 3)
            blocked = wl_contains_ci(name, start, p - start);
    }
    spin_unlock_irqrestore(&wl_blocklist_lock, flags);
    return blocked;
}
static ssize_t blocklist_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
    unsigned long flags; int len;
    spin_lock_irqsave(&wl_blocklist_lock, flags);
    len = scnprintf(buf, PAGE_SIZE, "%s\n", wl_blocklist);
    spin_unlock_irqrestore(&wl_blocklist_lock, flags);
    return len;
}
static ssize_t blocklist_store(struct kobject *kobj, struct kobj_attribute *attr, const char *buf, size_t count)
{
    unsigned long flags; size_t len = count;
    if (len >= WL_BLOCKLIST_MAX)
        return -EINVAL;
    while (len && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
        len--;
    spin_lock_irqsave(&wl_blocklist_lock, flags);
    memcpy(wl_blocklist, buf, len);
    wl_blocklist[len] = '\0';
    spin_unlock_irqrestore(&wl_blocklist_lock, flags);
    pr_info("wakelock_blocker: blocklist updated (%zu bytes)\n", len);
    return count;
}
static ssize_t enabled_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
    return scnprintf(buf, PAGE_SIZE, "%d\n", READ_ONCE(wl_enabled));
}
static ssize_t enabled_store(struct kobject *kobj, struct kobj_attribute *attr, const char *buf, size_t count)
{
    bool v;
    if (kstrtobool(buf, &v))
        return -EINVAL;
    WRITE_ONCE(wl_enabled, v);
    return count;
}
static ssize_t whitelist_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
    int i, len = 0;
    for (i = 0; wl_whitelist[i]; i++)
        len += scnprintf(buf + len, PAGE_SIZE - len, "%s%s", i ? "," : "", wl_whitelist[i]);
    len += scnprintf(buf + len, PAGE_SIZE - len, "\n");
    return len;
}
static ssize_t blocked_count_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
    return scnprintf(buf, PAGE_SIZE, "%lld\n", (long long)atomic64_read(&wl_blocked_count));
}
static struct kobj_attribute wl_blocklist_attr = __ATTR(blocklist, 0644, blocklist_show, blocklist_store);
static struct kobj_attribute wl_enabled_attr = __ATTR(enabled, 0644, enabled_show, enabled_store);
static struct kobj_attribute wl_whitelist_attr = __ATTR(whitelist, 0444, whitelist_show, NULL);
static struct kobj_attribute wl_blocked_count_attr = __ATTR(blocked_count, 0444, blocked_count_show, NULL);
static struct attribute *wl_attrs[] = { &wl_blocklist_attr.attr, &wl_enabled_attr.attr, &wl_whitelist_attr.attr, &wl_blocked_count_attr.attr, NULL };
static struct attribute_group wl_attr_group = { .attrs = wl_attrs };
static int __init wakelock_blocker_init(void)
{
    struct kobject *kobj; int ret;
    kobj = kobject_create_and_add("wakelock_blocker", kernel_kobj);
    if (!kobj) {
        pr_warn("wakelock_blocker: sysfs unavailable, defaults still active\n");
        return 0;
    }
    ret = sysfs_create_group(kobj, &wl_attr_group);
    if (ret)
        pr_warn("wakelock_blocker: sysfs group failed (%d)\n", ret);
    else
        pr_info("wakelock_blocker: /sys/kernel/wakelock_blocker ready\n");
    return 0;
}
late_initcall(wakelock_blocker_init);

'''
anchor='static void wakeup_source_activate(struct wakeup_source *ws)\n'
assert s.count(anchor)==1, 'activate anchor'
s=s.replace(anchor, code+anchor,1)
hook='\tif (ws->active)\n\t\treturn;\n'
assert s.count(hook)==1, 'hook anchor count %d' % s.count(hook)
s=s.replace(hook, hook+'\tif (wakelock_blocker_should_block(ws)) {\n\t\tatomic64_inc(&wl_blocked_count);\n\t\tpr_info_ratelimited("wakelock_blocker: blocked %s\\n", ws->name);\n\t\treturn;\n\t}\n',1)
open(p,'w').write(s)
print('wakelock_blocker: patched',p)
PYEOF
# --- audit ---
grep -q 'wakelock_blocker_should_block(ws)' "$F"
grep -q 'kobject_create_and_add("wakelock_blocker", kernel_kobj)' "$F"
grep -q '__ATTR(blocklist, 0644' "$F"
python3 - "$F" <<'PYEOF'
import sys, re
s=open(sys.argv[1]).read()
assert s.count('wakelock_blocker_should_block(ws)')==1, 'hook exactly once'
fn=s[s.index('static bool wakelock_blocker_should_block'):]
assert fn.index('wl_whitelist') < fn.index('wl_blocklist_lock'), 'whitelist before blocklist'
default=re.search(r'static char wl_blocklist.*?;', s, re.S).group(0).lower()
for bad in ('whatsapp','gms','telephony','alarm','com.android.phone'):
    assert bad not in default, 'default must not contain '+bad
for need in ('wifiscan','sensorservice','syncloopwakelock'):
    assert need in default, 'missing default '+need
for need in ('"whatsapp"','"gms"','"telephony"','"alarm"'):
    assert need in s, 'missing whitelist '+need
print('wakelock_blocker audit OK: hook=1 whitelist-first defaults clean')
print('default blocklist:', ' '.join(default.split()))
PYEOF
