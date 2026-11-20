#!/usr/bin/env python3
"""Offline checks for ARM64 library acquisition; no network or host installation."""
import contextlib
import hashlib
import importlib.util
import io
import json
import lzma
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("pi_runtime", HERE / "scripts/fetch-pi-runtime.py")
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)


def deb(entries):
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:xz") as tar:
        for name, content, link in entries:
            member = tarfile.TarInfo(name)
            if link is not None:
                member.type, member.linkname = tarfile.SYMTYPE, link
                tar.addfile(member)
            else:
                member.size = len(content)
                tar.addfile(member, io.BytesIO(content))
    blob = bytearray(b"!<arch>\n")
    for name, payload in [("debian-binary", b"2.0\n"), ("data.tar.xz", data.getvalue())]:
        header = f"{name + '/':<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(payload):<10}`\n".encode()
        assert len(header) == 60
        blob.extend(header + payload + (b"\n" if len(payload) % 2 else b""))
    return bytes(blob)


class Runtime(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="kykeon-pi-runtime-")
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_extract_only_libraries_and_root_absolute_links(self):
        blob = deb([("./usr/lib/aarch64-linux-gnu/libfixture.so", b"library", None),
                    ("./lib/libfixture.so", b"", "/usr/lib/aarch64-linux-gnu/libfixture.so"),
                    ("./usr/bin/should-not-install", b"executable", None),
                    ("./usr/share/doc/COPYING", b"license", None)])
        runtime.extract_libraries(blob, self.root)
        self.assertEqual((self.root / "lib/libfixture.so").read_bytes(), b"library")
        self.assertFalse((self.root / "usr/bin").exists())
        self.assertFalse((self.root / "usr/share").exists())
        self.assertFalse((self.root / "lib/libfixture.so").readlink().is_absolute())

    def test_refuse_unsafe_paths_and_symlinks(self):
        for entries in [[("../escape", b"bad", None)], [("lib/escape", b"", "../../outside")]]:
            with self.subTest(entries=entries), self.assertRaises((ValueError, tarfile.FilterError)):
                runtime.extract_libraries(deb(entries), self.root)
        self.assertFalse((self.root.parent / "outside").exists())

    def test_ar_errors(self):
        with self.assertRaisesRegex(ValueError, "not a Debian"):
            runtime.deb_data(b"not ar")
        with self.assertRaisesRegex(ValueError, "no data"):
            runtime.deb_data(b"!<arch>\n")

    def fixture(self, bad_checksum=False):
        files, blocks = {}, []
        for name in sorted(runtime.PACKAGES):
            blob = deb([(f"usr/lib/{name}.so", name.encode(), None)])
            filename = f"pool/main/test/{name}_fixture_arm64.deb"
            digest = "bad" if bad_checksum else hashlib.sha256(blob).hexdigest()
            blocks.append(f"Package: {name}\nArchitecture: arm64\nVersion: fixture\nFilename: {filename}\nSHA256: {digest}")
            files[runtime.BASE + filename] = blob
        files[runtime.INDEX] = lzma.compress("\n\n".join(blocks).encode())
        return files

    def test_fetch_records_hashes_and_refuses_overwrite(self):
        files = self.fixture()
        dest = self.root / "runtime"
        with patch.object(runtime, "download", side_effect=files.__getitem__), contextlib.redirect_stdout(io.StringIO()):
            runtime.fetch(dest)
        manifest = json.loads((dest / "KYKEON-RUNTIME.json").read_text())
        self.assertEqual({p["package"] for p in manifest["packages"]}, runtime.PACKAGES)
        self.assertEqual((dest / "usr/lib/libc6.so").read_bytes(), b"libc6")
        self.assertEqual((dest / "lib/libc6.so").read_bytes(), b"libc6")
        with patch.object(runtime, "download") as download, self.assertRaisesRegex(ValueError, "already exists"):
            runtime.fetch(dest)
        download.assert_not_called()

    def test_bad_checksum_never_installs_partial_runtime(self):
        files = self.fixture(bad_checksum=True)
        dest = self.root / "runtime"
        with patch.object(runtime, "download", side_effect=files.__getitem__), self.assertRaisesRegex(ValueError, "checksum mismatch"):
            runtime.fetch(dest)
        self.assertFalse(dest.exists())

    def test_missing_arm64_packages(self):
        with self.assertRaisesRegex(ValueError, "index is missing"):
            runtime.package_records(lzma.compress(b"Package: libc6\nArchitecture: amd64\n"))


if __name__ == "__main__":
    unittest.main()
