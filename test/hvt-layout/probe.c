#include "solo5.h"

int solo5_app_main(const struct solo5_start_info *si) {
    extern char _stext[];
    solo5_handle_t block, network;
    struct solo5_block_info block_info;
    struct solo5_net_info network_info;
    struct solo5_user_memory_info memory;
    static uint8_t first_sector[512];
    static const char marker[] = "Asahi HVT disk, network and Kykeon image layout passed\n";
    if ((uintptr_t)_stext != 0xc0000000UL ||
        si->heap_start < 0xc0000000UL ||
        solo5_user_memory_acquire("guest", &memory) != SOLO5_R_OK ||
        memory.address != 0x200000UL || memory.size != 0xbfd00000UL ||
        solo5_net_acquire("service", &network, &network_info) != SOLO5_R_OK ||
        solo5_block_acquire("rootfs", &block, &block_info) != SOLO5_R_OK ||
        solo5_block_read(block, 0, first_sector, sizeof first_sector) != SOLO5_R_OK ||
        first_sector[257] != 'u' || first_sector[258] != 's') {
        return 1;
    }
    solo5_console_write(marker, sizeof marker - 1);
    return 0;
}
