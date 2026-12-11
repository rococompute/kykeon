#include "process.h"
#include "userns.h"

unsigned ns_id(struct user_ns *ns, unsigned gid)
{
    if (!ns) return 1000;
    return ns->mapped & (1u << gid) ? ns->inside[gid] : 65534;
}

int ns_enter(struct user_ns *parent, struct user_ns **result)
{
    if (parent && parent->mapped != 3) return -1;
    if (parent && parent->depth >= 32) return -28;
    struct user_ns *ns = alloc_frame();
    if (!ns) return -12;
    static unsigned next_inode = 0x200001;
    ns->ino = next_inode++;
    ns->depth = parent ? parent->depth+1 : 1;
    ns->parent_id[0] = ns_id(parent, 0);
    ns->parent_id[1] = ns_id(parent, 1);
    ns->deny_groups = parent && parent->deny_groups;
    *result = ns;
    return 0;
}

enum ns_control ns_path(const char *path)
{
    if (string_equal(path,"/proc/self/uid_map")) return NS_UID;
    if (string_equal(path,"/proc/self/gid_map")) return NS_GID;
    if (string_equal(path,"/proc/self/setgroups")) return NS_GROUPS;
    return NS_NONE;
}

static int number(const char **cursor, uint32_t *out)
{
    const char *p = *cursor;
    while (*p == ' ' || *p == '\t') ++p;
    if (*p < '0' || *p > '9') return 0;
    uint64_t value = 0;
    while (*p >= '0' && *p <= '9') {
        value = 10 * value + (*p++ - '0');
        if (value >= UINT32_MAX) return 0;
    }
    *cursor = p;
    *out = value;
    return 1;
}

long ns_write(struct user_ns *ns, enum ns_control key, unsigned caps, uintptr_t address, size_t size)
{
    if (!ns) return -1;
    char input[96];
    if (!size || size >= sizeof input) return -22;
    if (!user_copy(address, input, size, 0)) return -14;
    for (size_t i = 0; i < size; ++i) if (!input[i]) return -22;
    input[size] = 0;
    if (input[size-1] == '\n') input[size-1] = 0;
    if (key == NS_GROUPS) {
        if (!(caps & (1u << 21)) || (ns->mapped & 2)) return -1;
        if (!string_equal(input,"deny")) return -22;
        ns->deny_groups = 1;
    } else {
        unsigned required = key == NS_UID ? 7 : 6;
        if ((ns->mapped & (1u << key)) || !(caps & (1u << required)) ||
            (key == NS_GID && !ns->deny_groups)) return -1;
        const char *p = input;
        uint32_t inside, outside, count;
        if (!number(&p,&inside) || !number(&p,&outside) || !number(&p,&count) || *p) return -22;
        if (outside != ns->parent_id[key] || count != 1) return -1;
        ns->inside[key] = inside;
        ns->mapped |= 1u << key;
    }
    return size;
}

static size_t decimal(char *dest, unsigned value)
{
    char reverse[10];
    size_t n = 0;
    do { reverse[n++] = '0' + value % 10; value /= 10; } while (value);
    for (size_t i = 0; i < n; ++i) dest[i] = reverse[n-i-1];
    return n;
}

long ns_read(struct user_ns *ns, enum ns_control key, uintptr_t address, size_t size, uint64_t offset)
{
    char line[48];
    const char *text = line;
    size_t length = 0;
    if (key == NS_GROUPS) {
        text = ns && ns->deny_groups ? "deny\n" : "allow\n";
        while (text[length]) ++length;
    } else if (!ns || (ns->mapped & (1u << key))) {
        length = decimal(line,ns ? ns->inside[key] : 0);
        line[length++] = ' ';
        length += decimal(line+length,ns ? ns->parent_id[key] : 0);
        line[length++] = ' ';
        length += decimal(line+length,ns ? 1 : UINT32_MAX);
        line[length++] = '\n';
    }
    if (offset >= length) return 0;
    if (size > length-offset) size = length-offset;
    return user_copy(address,(void *)(text+offset),size,1) ? (long)size : -14;
}
