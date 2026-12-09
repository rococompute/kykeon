"""Verify the experimental Chromium's relocation targets against the stock archive."""
import argparse
from contextlib import contextmanager
import mmap
import struct
import tarfile


@contextmanager
def chromium(archive):
    with tarfile.open(archive, "r:") as bundle:
        member = bundle.getmember("./opt/chromium/chrome")
        with mmap.mmap(bundle.fileobj.fileno(), 0, access=mmap.ACCESS_READ) as disk:
            with memoryview(disk)[member.offset_data:member.offset_data + member.size] as view:
                yield view


class Image:
    def __init__(self, data):
        self.data = data
        assert data[:6] == b"\x7fELF\x02\x01"
        offset, = self.read("Q", 32)
        size, count = self.read("HH", 54)
        headers = [self.read("IIQQQQQQ", offset + i * size) for i in range(count)]
        self.loads = [h for h in headers if h[0] == 1]
        dynamic, = [h for h in headers if h[0] == 2]
        self.tags = dict(self.read("QQ", i) for i in range(dynamic[2], dynamic[2] + dynamic[5], 16))

    def read(self, fmt, offset):
        return struct.unpack_from("<" + fmt, self.data, offset)

    def offset(self, address, size):
        segment, = [h for h in self.loads if h[3] <= address and address + size <= h[3] + h[5]]
        return address - segment[3] + segment[2]


def verify(stock, compact):
    count = stock.tags[0x6ffffff9]
    source = stock.offset(stock.tags[7], stock.tags[8])
    relative_end = source + 24 * count
    compact_rela = compact.offset(compact.tags[7], compact.tags[8])
    assert stock.data[relative_end:source + stock.tags[8]] == compact.data[compact_rela:compact_rela + compact.tags[8]]
    assert stock.tags[9] == compact.tags[9] == 24 and compact.tags[37] == 8
    start = compact.offset(compact.tags[36], compact.tags[35])
    checked = 0
    cursor = None
    for pos in range(start, start + compact.tags[35], 8):
        word, = compact.read("Q", pos)
        if word & 1:
            assert cursor is not None
            targets = [cursor + bit * 8 for bit in range(63) if word & (2 << bit)]
            cursor += 504
        else:
            targets = [word]
            cursor = word + 8
        for target in targets:
            assert checked < count
            addr, kind, addend = stock.read("QQq", source + checked * 24)
            assert target == addr and kind == 1027
            assert compact.read("q", compact.offset(target, 8)) == (addend,)
            checked += 1
    assert checked == count
    print(f"{count} targets and addends match, {compact.tags[8] // 24} remaining RELA records match")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock_archive")
    parser.add_argument("compact_archive")
    args = parser.parse_args()
    with chromium(args.stock_archive) as original, chromium(args.compact_archive) as packed:
        verify(Image(original), Image(packed))
