#define _GNU_SOURCE
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/auxv.h>
int main(void) {
    const char *names[] = {"memcpy", "memmove", "memset", "memcmp", "memchr", "strlen", "strcmp", "strncmp", "strcpy", "strchr"};
    printf("PROBE hwcap %#lx\n", getauxval(AT_HWCAP));
    printf("PROBE hwcap2 %#lx\n", getauxval(AT_HWCAP2));
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        void *fn = dlsym(RTLD_DEFAULT, names[i]);
        Dl_info info;
        if (!fn || !dladdr(fn, &info) || !info.dli_fbase) return 2;
        printf("PROBE %s %#" PRIxPTR " %s\n", names[i],
            (uintptr_t)fn - (uintptr_t)info.dli_fbase, info.dli_fname);
    }
    return 0;
}
