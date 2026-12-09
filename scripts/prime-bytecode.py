"""Build an optional archive overlay using the pinned Prime compiler's output as the reference."""
import hashlib
import importlib.util
from pathlib import Path
import py_compile
import sys


# SHA-256 over sorted source names and bytecode digests from Linux CPython 3.11.18.
REFERENCE = '11eaf3a76ffd43e3f4d68ffc99fe203771bdc6a966241497613462d6429e34ae'


def build(library, overlay):
    if sys.implementation.cache_tag != 'cpython-311':
        return False
    digest = hashlib.sha256()
    sources = Path(__file__).with_name('prime-bytecode-sources.txt').read_text().splitlines()
    for name in sources:
        relative = Path(name)
        if relative.is_absolute() or '..' in relative.parts or relative.suffix != '.py':
            return False
        source = library / relative
        relative_cache = Path(importlib.util.cache_from_source(name))
        destination = overlay / relative_cache
        destination.parent.mkdir(parents=True, exist_ok=True)
        py_compile.compile(str(source), cfile=str(destination),
                           dfile='/opt/prime/python/lib/python3.11/' + name,
                           doraise=True, invalidation_mode=py_compile.PycInvalidationMode.CHECKED_HASH)
        digest.update(name.encode() + b'\0' + hashlib.sha256(destination.read_bytes()).digest())
        # Preserve a cache file already supplied by the installed distribution.
        if (library / relative_cache).exists():
            destination.unlink()
    return digest.hexdigest() == REFERENCE


if __name__ == '__main__':
    try:
        verified = build(Path(sys.argv[1]), Path(sys.argv[2]))
    except (OSError, py_compile.PyCompileError):
        verified = False
    sys.exit(0 if verified else 1)
