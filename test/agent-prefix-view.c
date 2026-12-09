/* Distinguish the immutable prefix from the private tail in a test archive. */
#include "solo5.h"
#include "hvt_abi.h"

static uint8_t stream[HVT_BLOCK_STREAM_MIN];

static int check_stream(solo5_handle_t handle, uint64_t offset, uint8_t expected)
{
    volatile struct hvt_hc_block_read req = {
        .handle = handle, .offset = offset, .data = stream,
        .len = sizeof(stream), .ret = -1
    };
    hvt_do_hypercall(HVT_HYPERCALL_BLOCK_READ, &req);
    if (req.ret != SOLO5_R_OK || req.len != sizeof(stream))
        return 0;
    return stream[0] == expected && stream[sizeof(stream) - 1] == expected;
}

int solo5_app_main(const struct solo5_start_info *si)
{
    solo5_handle_t handle;
    struct solo5_block_info info;
    uint8_t sector[512];
    uint8_t expected = (uint8_t)si->cmdline[0];
    if (solo5_block_acquire("storage", &handle, &info) != SOLO5_R_OK ||
        info.capacity < sizeof(stream))
        return 1;
    if (solo5_block_read(handle, 0, sector, sizeof(sector)) != SOLO5_R_OK ||
        sector[0] != expected || !check_stream(handle, 0, expected))
        return 2;
    /* Reads straddling the boundary use the self-contained run file. */
    if (!check_stream(handle, info.capacity - sizeof(stream), 'D') ||
        solo5_block_read(handle, info.capacity - sizeof(sector), sector,
                         sizeof(sector)) != SOLO5_R_OK || sector[0] != 'D')
        return 3;
    solo5_console_write("SUCCESS\n", 8);
    return 0;
}
