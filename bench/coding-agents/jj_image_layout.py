"""Inspect ELF address overlap and jj archive offsets in the seven deployed prefixes."""
import json
from pathlib import Path
import struct
import tarfile

from common import AGENTS, ROOT


def load_segments(archive, member):
    with archive.extractfile(member) as stream:
        header = stream.read(64)
        if header[:6] != b"\x7fELF\x02\x01":
            raise ValueError(f"{member.name} is not a little-endian ELF64")
        offset, = struct.unpack_from("<Q", header, 32)
        size, count = struct.unpack_from("<HH", header, 54)
        if size != 56:
            raise ValueError(f"unexpected program header size in {member.name}")
        stream.seek(offset)
        headers = struct.iter_unpack("<IIQQQQQQ", stream.read(count * size))
        segments = [dict(flags=flags, offset=file_offset, address=address,
                         file_size=file_size, memory_size=memory_size)
                    for kind, flags, file_offset, address, _, file_size, memory_size, _ in headers if kind == 1]
        return struct.unpack_from("<H", header, 16)[0], segments


def span(segments):
    return [min(s["address"] for s in segments), max(s["address"] + s["memory_size"] for s in segments)]


def main():
    for agent in AGENTS:
        name = {"pi": "opt/pi/pi", "prime": "opt/prime/prime-agent",
                "opencode": "opt/opencode/opencode"}.get(agent, "usr/bin/" + agent)
        with tarfile.open(ROOT / "build" / (agent + "-archive") / "prefix.tar") as archive:
            kind, agent_loads = load_segments(archive, archive.getmember("./" + name))
            member = archive.getmember("./usr/bin/jj")
            jj_kind, jj_loads = load_segments(archive, member)
            low, high = span(jj_loads)
            start, end = span(agent_loads)
            alignment = {}
            for page in (4096, 16384):
                eligible = 0
                for seg in jj_loads:
                    source = member.offset_data + seg["offset"]
                    if seg["flags"] & 2 or (source - seg["address"]) % page:
                        continue
                    eligible += max(0, (source + seg["file_size"]) // page - (source + page - 1) // page) * page
                alignment[str(page)] = eligible
            print(json.dumps(dict(agent=agent, agent_elf_type=kind, jj_elf_type=jj_kind,
                                  agent_span=[start, end], jj_span=[low, high],
                                  fixed_span_overlap_bytes=max(0, min(end, high) - max(start, low))
                                  if kind == jj_kind == 2 else None,
                                  jj_archive_offset=member.offset_data, jj_segments=jj_loads,
                                  congruent_readonly_interior_bytes=alignment)))


if __name__ == "__main__":
    main()
