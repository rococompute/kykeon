#ifndef KYKEON_X86_ROOTFS_H
#define KYKEON_X86_ROOTFS_H
#include <solo5.h>
struct disk_file { uint64_t offset, size; };
int system_node(const char *path,const char *contents);
int mount_rootfs(void);
int find_file(const char *path, struct disk_file *file);
int read_file(struct disk_file file, uint64_t offset, void *out, size_t size);

struct fs_node {
    struct fs_node *next;
    struct fs_node *next_in_bucket;
    char path[512], target[512];
    struct disk_file disk;
    struct memory_file *ram;
    struct endpoint *socket;
    unsigned mode, uid, gid, ino, managed;
    int64_t times[6]; /* Linux atime, mtime and ctime as sec/nsec pairs. */
};
struct fs_node *fs_lookup(const char *path);
int fs_create(const char *path, unsigned mode, struct fs_node **out);
void fs_hold(struct fs_node *node);
void fs_drop(struct fs_node *node);
int fs_rename(const char *from,const char *to,unsigned flags);
int fs_unlink(struct fs_node *node, int dir);
struct fs_node *fs_next_child(const struct fs_node *dir, unsigned after, const char **name);
unsigned fs_permissions(const struct fs_node *node);
#endif
