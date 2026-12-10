#!/usr/bin/env python3
"""Offline packaging/launcher checks. These do not certify a Pi guest boot."""
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "scripts"))
spec = importlib.util.spec_from_file_location("pi_payload", HERE / "scripts/pi-payload.py")
pi = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pi)


def elf(path, interpreter=None, needed=(), machine=183, runpath=None):
    """Small ELF fixture with real PT_INTERP/PT_DYNAMIC layout; never executable."""
    path.parent.mkdir(parents=True, exist_ok=True)
    strings = b"\0" + b"\0".join(name.encode() for name in needed) + b"\0"
    runpath_offset = len(strings)
    if runpath:
        strings += runpath.encode() + b"\0"
    interp = interpreter.encode() + b"\0" if interpreter else b""
    blob = bytearray(4096)
    blob[:16] = b"\x7fELF\x02\x01\x01" + b"\0" * 9
    struct.pack_into("<HHIQQQIHHHHHH", blob, 16, 3, machine, 1, 0, 64, 0, 0, 64, 56,
                     3 if interpreter else 2, 0, 0, 0)
    headers = [(1, 5, 0, 0x10000, 0, len(blob), len(blob), 4096),
               (2, 4, 512, 0x10200, 0, 16 * (3 + len(needed) + bool(runpath)), 0, 8)]
    if interp:
        headers.append((3, 4, 768, 0x10300, 0, len(interp), len(interp), 1))
        blob[768:768 + len(interp)] = interp
    for i, header in enumerate(headers):
        struct.pack_into("<IIQQQQQQ", blob, 64 + i * 56, *header)
    entries = [(5, 0x10400), (10, len(strings))]
    pos = 1
    for name in needed:
        entries.append((1, pos))
        pos += len(name) + 1
    if runpath:
        entries.append((29, runpath_offset))
    entries.append((0, 0))
    for i, entry in enumerate(entries):
        struct.pack_into("<qQ", blob, 512 + i * 16, *entry)
    blob[1024:1024 + len(strings)] = strings
    path.write_bytes(blob)
    path.chmod(0o755)


class PiSupport(unittest.TestCase):
    def test_elf_reads_only_referenced_string_table_tail(self):
        from linux_payload import elf_info

        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "agent"
            elf(path, needed=["liba.so", "libb.so"], runpath="$ORIGIN/lib")
            blob = bytearray(path.read_bytes())
            table = 1024
            original_size = struct.unpack_from("<Q", blob, 536)[0]
            names = blob[table:table + original_size]
            padding = 2048
            blob[table:table + padding] = b"x" * padding
            blob[table + padding:table + padding + original_size] = names
            struct.pack_into("<Q", blob, 536, original_size + padding)
            for entry in (2, 3, 4):
                value = 512 + 16 * entry + 8
                start = struct.unpack_from("<Q", blob, value)[0]
                struct.pack_into("<Q", blob, value, start + padding)
            # The first dependency in the dynamic section need not come first in .dynstr.
            blob[544:560], blob[560:576] = blob[560:576], blob[544:560]
            with patch("linux_payload.open", return_value=io.BytesIO(blob)) as opened:
                stream = opened.return_value
                with patch.object(stream, "read", wraps=stream.read) as reads:
                    self.assertEqual(elf_info(path), (None, ["libb.so", "liba.so"], ["$ORIGIN/lib"]))
                    self.assertEqual(reads.call_args.args, (original_size - 1,))


    def test_failed_compression_preserves_verified_payload(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "pi"
            original = b"x" * 1048576
            path.write_bytes(original)
            path.chmod(0o755)

            def corrupt_copy(argv, **kwargs):
                with argv[-1].open("wb") as stream:
                    stream.truncate(len(original))
                argv[-1].chmod(0o755)

            with patch.object(sys, "platform", "darwin"), patch.object(subprocess, "run", side_effect=corrupt_copy):
                pi.compress_install_file(path)
            self.assertEqual(path.read_bytes(), original)
            self.assertEqual(path.stat().st_mode & 0o777, 0o755)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="kykeon-pi-test-")
        self.root = Path(self.tmp.name)
        self.payload = self.root / "payload"
        self.runtime = self.root / "runtime"
        self.payload.mkdir()
        (self.payload / "package.json").write_text(json.dumps({"version": pi.VERSION}))
        (self.payload / "theme").mkdir()
        (self.payload / "theme/dark.json").write_text('{"name":"dark"}')
        (self.payload / "photon_rs_bg.wasm").write_bytes(b"\0asm")
        (self.payload / "assets").mkdir()
        (self.payload / "native/linux/prebuilds/linux-arm64").mkdir(parents=True)
        elf(self.payload / "pi")

    def tearDown(self):
        self.tmp.cleanup()

    def test_staging_keeps_assets_and_only_capability_credentials(self):
        dest = self.root / "guest"
        with patch.dict(os.environ, {"ANTHROPIC_API_KEY": "HOST-SECRET-DO-NOT-COPY"}):
            pi.stage(self.payload, self.runtime, dest, "http://broker.internal:18790", "mat_fixture", "anthropic", "custom-model")
        config = dest / "home/agent/.pi/agent"
        models = json.loads((config / "models.json").read_text())["providers"]["anthropic"]
        self.assertEqual(models, {"baseUrl": "http://broker.internal:18790/anthropic", "apiKey": "mat_fixture"})
        settings = json.loads((config / "settings.json").read_text())
        self.assertEqual(settings["defaultModel"], "custom-model")
        self.assertEqual(settings["shellPath"], "/bin/sh")
        self.assertEqual(settings["transport"], "sse")
        self.assertEqual(settings["cacheWarming"], "off")
        self.assertEqual((config / "models.json").stat().st_mode & 0o777, 0o600)
        self.assertEqual((dest / "opt/pi/theme/dark.json").read_text(), '{"name":"dark"}')
        self.assertNotIn("HOST-SECRET", "".join(p.read_text() for p in config.iterdir()))

    def test_home_note_only_when_home_is_set(self):
        plain = self.root / "plain"
        pi.stage(self.payload, self.runtime, plain, "http://broker.internal:18790", "mat_fixture", "anthropic", "")
        self.assertFalse((plain / "home/agent/.pi/agent/APPEND_SYSTEM.md").exists())
        homed = self.root / "homed"
        pi.stage(self.payload, self.runtime, homed, "http://broker.internal:18790", "mat_fixture", "anthropic", "",
                 home="/home/agent/work/.pi-home")
        note = (homed / "home/agent/.pi/agent/APPEND_SYSTEM.md").read_text()
        for path in ("/home/agent/work/.pi-home/MEMORY.md", "/home/agent/work/.pi-home/skills/NAME/SKILL.md",
                     "/home/agent/work/.pi-home/prompts/NAME.md", "/home/agent/work/.pi-home/sessions"):
            self.assertIn(path, note)
        self.assertNotIn("mat_fixture", note)

    def test_provider_endpoint_paths(self):
        for provider, suffix in [("openai", "/openai/v1"), ("xai", "/xai/v1")]:
            dest = self.root / provider
            pi.stage(self.payload, self.runtime, dest, "http://broker.internal:18790/", "mat_fixture", provider, "")
            models = json.loads((dest / "home/agent/.pi/agent/models.json").read_text())
            self.assertEqual(models["providers"][provider]["baseUrl"], "http://broker.internal:18790" + suffix)

    def test_archive_inventory_rechecks_changed_payload_and_runtime(self):
        spec = importlib.util.spec_from_file_location("pi_index_test", HERE / "scripts/pack-agent-root.py")
        pack = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(pack)

        def indexed():
            files = []
            signature = pack.payload_digest(self.payload, "/opt/pi", files).hexdigest()
            return pi.dependencies(self.payload, self.runtime, (signature, files))

        with patch.object(pi, "HERE", self.root):
            self.assertEqual(indexed(), pi.dependencies(self.payload, self.runtime))
            index = self.root / "build/pi-archive/elf-index.json"
            self.assertIn("/opt/pi/pi", json.loads(index.read_text())["elfs"])
            elf(self.payload / "new.node", needed=["libnew.so"])
            with self.assertRaisesRegex(ValueError, "missing ARM64 runtime libnew.so"):
                indexed()
            library = self.runtime / "lib/libnew.so"
            elf(library)
            self.assertEqual(indexed(), pi.dependencies(self.payload, self.runtime))
            self.assertIn("/opt/pi/new.node", json.loads(index.read_text())["elfs"])
            library.unlink()
            with self.assertRaisesRegex(ValueError, "missing ARM64 runtime libnew.so"):
                indexed()

    def test_missing_loader_fails_before_staging(self):
        elf(self.payload / "pi", "/lib/ld-linux-aarch64.so.1")
        dest = self.root / "guest"
        with self.assertRaisesRegex(ValueError, "missing ARM64 runtime /lib/ld-linux-aarch64.so.1"):
            pi.stage(self.payload, self.runtime, dest, "http://broker.internal", "mat_fixture", "anthropic", "")
        self.assertFalse(dest.exists())

    def test_transitive_libraries_and_absolute_linux_symlinks(self):
        elf(self.payload / "pi", "/lib/ld-linux-aarch64.so.1", ["libc.so.6"])
        elf(self.runtime / "usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1")
        elf(self.runtime / "usr/lib/aarch64-linux-gnu/libc.so.6", needed=["libextra.so.1"])
        elf(self.runtime / "usr/lib/aarch64-linux-gnu/libextra.so.1")
        (self.runtime / "lib").symlink_to("/usr/lib")
        (self.runtime / "usr/lib/ld-linux-aarch64.so.1").symlink_to("aarch64-linux-gnu/ld-linux-aarch64.so.1")
        dest = self.root / "guest"
        pi.stage(self.payload, self.runtime, dest, "http://broker.internal", "mat_fixture", "anthropic", "")
        self.assertTrue((dest / "lib/ld-linux-aarch64.so.1").is_file())
        self.assertTrue((dest / "lib/aarch64-linux-gnu/libextra.so.1").is_file())
        self.assertFalse((dest / "lib/ld-linux-aarch64.so.1").is_symlink())

    def test_archive_staging_handles_spaces_and_equals_in_sources(self):
        from linux_payload import stage_runtime_libraries
        root = self.root / "stage"
        root.mkdir()
        manifest = self.root / "runtime.json"
        normal = self.root / "runtime lib"
        unusual = self.root / "runtime=lib"
        normal.write_bytes(b"loader")
        unusual.write_bytes(b"library")
        libraries = {"/lib/ld.so": normal, "/lib/extra.so": unusual}
        stage_runtime_libraries(libraries, root, manifest)
        self.assertEqual(json.loads(manifest.read_text()), [f"{normal.resolve()}=/lib/ld.so"])
        self.assertFalse((root / "lib/ld.so").exists())
        self.assertEqual((root / "lib/extra.so").read_bytes(), b"library")

    def test_wrong_architecture_and_incomplete_distribution(self):
        elf(self.payload / "pi", machine=62)
        with self.assertRaisesRegex(ValueError, "not a Linux ARM64"):
            pi.dependencies(self.payload, self.runtime)
        elf(self.payload / "pi")
        (self.payload / "package.json").unlink()
        with self.assertRaisesRegex(ValueError, "complete Pi"):
            pi.dependencies(self.payload, self.runtime)

    def test_native_helper_origin_libraries(self):
        elf(self.payload / "native/linux/prebuilds/linux-arm64/helper", needed=["libfixture.so"], runpath="$ORIGIN/../lib")
        elf(self.payload / "native/linux/prebuilds/lib/libfixture.so", needed=["libc.so.6"])
        elf(self.runtime / "usr/lib/aarch64-linux-gnu/libc.so.6")
        dest = self.root / "guest"
        pi.stage(self.payload, self.runtime, dest, "http://broker.internal", "mat_fixture", "anthropic", "")
        self.assertTrue((dest / "opt/pi/native/linux/prebuilds/lib/libfixture.so").exists())
        self.assertTrue((dest / "usr/lib/aarch64-linux-gnu/libc.so.6").exists())

    def test_runtime_links_cannot_escape_or_loop(self):
        self.runtime.mkdir()
        (self.runtime / "escape").symlink_to("../payload/pi")
        with self.assertRaisesRegex(ValueError, "escapes sysroot"):
            pi.rooted_file(self.runtime, "/escape")
        (self.runtime / "loop").symlink_to("loop")
        with self.assertRaisesRegex(ValueError, "symlink loop"):
            pi.rooted_file(self.runtime, "/loop")

    def archive(self, bad_member=None):
        archive = self.root / "release.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(self.payload, arcname="pi")
            if bad_member:
                member = tarfile.TarInfo(bad_member)
                member.size = 4
                tar.addfile(member, io.BytesIO(b"oops"))
        return archive

    def test_install_checksum_and_preserve_existing_payload(self):
        archive = self.archive()
        dest = self.root / "installed"
        with self.assertRaisesRegex(ValueError, "checksum mismatch"):
            pi.fetch(archive, dest)
        self.assertFalse(dest.exists())
        with patch.object(pi, "SHA256", hashlib.sha256(archive.read_bytes()).hexdigest()):
            pi.fetch(archive, dest)
        self.assertTrue((dest / "theme/dark.json").exists())
        self.assertEqual(json.loads((dest / "KYKEON-PAYLOAD.json").read_text())["version"], pi.VERSION)
        with self.assertRaisesRegex(ValueError, "already exists"):
            pi.fetch(archive, dest)

    def test_install_refuses_traversal_even_with_matching_digest(self):
        archive = self.archive("pi/../../escaped")
        with patch.object(pi, "SHA256", hashlib.sha256(archive.read_bytes()).hexdigest()):
            with self.assertRaisesRegex(ValueError, "unexpected Pi archive member"):
                pi.fetch(archive, self.root / "installed")
        self.assertFalse((self.root / "escaped").exists())

    def launcher(self):
        repo = self.root / "kykeon"
        for d in ("scripts", "broker", "bin"):
            (repo / d).mkdir(parents=True)
        for name in ("agent.sh", "toolchain.sh", "guest-network.sh", "mkrootfs.sh", "pack-agent-root.py", "archive-tree.py", "pi-payload.py", "linux_payload.py"):
            shutil.copy2(HERE / "scripts" / name, repo / "scripts" / name)
        # Isolate the shared broker and replace VM boot with an argv receipt.
        # Payload staging, JSON generation, shell quoting and rootfs tar are real.
        stubs = {
            "python3": f'#!/bin/sh\ncase "$1" in */ensure-running.py) exit 0;; esac\nexec "{sys.executable}" "$@"\n',
            "opam": '#!/bin/sh\ncase "$1" in switch) echo kykeon;; esac\n',
            "solo5-vmnet": f'#!{sys.executable}\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n# accepts --no-dns\n',
        }
        for name, body in stubs.items():
            (repo / "bin" / name).write_text(body)
            (repo / "bin" / name).chmod(0o755)
        headers = repo / 'switch/include/solo5'
        headers.mkdir(parents=True)
        (headers / 'solo5.h').write_text('#define SOLO5_HAVE_USER_MEMORY 1\n')
        env = {k: v for k, v in os.environ.items() if not k.startswith("KYKEON_PI_")}
        env.update(PATH=str(repo / "bin") + os.pathsep + os.environ["PATH"],
                   OPAM_SWITCH_PREFIX=str(repo / "switch"), KYKEON_SWITCH="kykeon",
                   KYKEON_PI_PAYLOAD=str(self.payload), KYKEON_PI_SYSROOT=str(self.runtime))
        return repo, env

    def test_launcher_headless_arguments_rootfs_and_egress(self):
        repo, env = self.launcher()
        prompt = "Read README.md, then write 'hello' to greeting.txt; $(do-not-execute)"
        run = repo / "run"
        result = subprocess.run(["sh", str(repo / "scripts/agent.sh"), "pi", "--run-dir", str(run),
                                 "--stdin-null", "--console", "screen", "--timeout", "45",
                                 "--workspace-backend", "192.168.105.1:20001", "--workspace-token", "workspace-test",
                                 "--", "--print", prompt], env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        args = json.loads(result.stdout)
        self.assertIn("--allow=192.168.105.1/32:18790", args)
        self.assertIn("--no-dns", args)
        self.assertIn("--allow=192.168.105.1/32:20001", args)
        self.assertIn("--stdin-null", args)
        self.assertIn("--env=PI_OFFLINE=1", args)
        self.assertIn("--env=BUN_JSC_useConcurrentGC=false", args)
        self.assertIn("--env=BUN_JSC_useConcurrentJIT=false", args)
        self.assertIn("--env=BUN_JSC_thresholdForOptimizeAfterWarmUp=8000", args)
        command = next(a[len("--cmd="):] for a in args if a.startswith("--cmd="))
        self.assertIn("/opt/pi/pi", command)
        self.assertIn("--no-extensions", command)
        self.assertIn("--print", command)
        # Undo only the Solo5 command-line layer, then parse the actual guest argv.
        decoded = re.sub(r"\\(.)", r"\1", command)
        self.assertEqual(shlex.split(decoded)[-2:], ["--print", prompt])
        sector = int(next(arg.split("=")[1] for arg in args if arg.startswith("--block-sector-size:rootfs=")))
        self.assertEqual((run / "pi-run.tar").stat().st_size % sector, 0)
        with tarfile.open(run / "pi-run.tar") as tar:
            self.assertIn(b"timeout:0", tar.extractfile("./etc/resolv.conf").read())
            models = json.load(tar.extractfile("./home/agent/.pi/agent/models.json"))
            token = models["providers"]["anthropic"]["apiKey"]
            self.assertTrue(token.startswith("mat_"))
            self.assertEqual((repo / "build/broker.tokens").read_text().split(), [token, "anthropic"])
            self.assertIn("./opt/pi/theme/dark.json", tar.getnames())
        self.assertNotIn(token, result.stdout + result.stderr)
        self.assertFalse(list(run.glob("stage.*")))

    def test_launcher_print_engine_defaults_respect_overrides(self):
        repo, env = self.launcher()
        launcher = ["sh", repo / "scripts/agent.sh", "pi", "--run-dir", repo / "run"]
        for arguments, expected in (
                ([], []),
                (["--env", "BUN_JSC_thresholdForOptimizeAfterWarmUp=5000", "--", "-p", "hi"],
                 ["--env=BUN_JSC_useConcurrentGC=false", "--env=BUN_JSC_useConcurrentJIT=false",
                  "--env=BUN_JSC_thresholdForOptimizeAfterWarmUp=5000"])):
            with self.subTest(arguments=arguments):
                result = subprocess.run(launcher + arguments, env=env, capture_output=True, text=True, check=True)
                options = [value for value in json.loads(result.stdout) if value.startswith("--env=BUN_JSC_")]
                self.assertCountEqual(options, expected)

    def test_launcher_pi_home_loads_explicit_paths_inside_the_workspace(self):
        repo, env = self.launcher()
        launcher = ["sh", repo / "scripts/agent.sh", "pi", "--run-dir", repo / "run", "--", "-p", "hi"]

        def guest_argv(extra):
            result = subprocess.run(launcher, env={**env, **extra}, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            args = json.loads(result.stdout)
            command = next(a[len("--cmd="):] for a in args if a.startswith("--cmd="))
            with tarfile.open(repo / "run/pi-run.tar") as tar:
                names = tar.getnames()
                note = (tar.extractfile("./home/agent/.pi/agent/APPEND_SYSTEM.md").read().decode()
                        if "./home/agent/.pi/agent/APPEND_SYSTEM.md" in names else None)
            return shlex.split(re.sub(r"\\(.)", r"\1", command)), note

        argv, note = guest_argv({})
        self.assertIsNone(note)
        self.assertNotIn("--skill", argv)
        self.assertNotIn("--session-dir", argv)

        home = "/home/agent/work/.pi-home"
        argv, note = guest_argv({"KYKEON_PI_HOME": home + "/"})
        for flag, value in (("--skill", home + "/skills"), ("--prompt-template", home + "/prompts"),
                            ("--session-dir", home + "/sessions")):
            self.assertEqual(argv[argv.index(flag) + 1], value)
        # discovery stays off: the home's paths are the only skills and templates
        for flag in ("--no-extensions", "--no-skills", "--no-prompt-templates", "--no-approve"):
            self.assertIn(flag, argv)
        self.assertEqual(argv[-2:], ["-p", "hi"])
        self.assertIn(home + "/MEMORY.md", note)

        # The workspace root itself may be the home (Agora's kept workspaces).
        argv, note = guest_argv({"KYKEON_PI_HOME": "/home/agent/work"})
        self.assertEqual(argv[argv.index("--skill") + 1], "/home/agent/work/skills")
        self.assertIn("/home/agent/work/MEMORY.md", note)

        for bad in ("/home/agent/.pi-home", "/home/agent/workshop", "/home/agent/work/../x",
                    "/home/agent/work/a b"):
            with self.subTest(home=bad):
                result = subprocess.run(launcher, env={**env, "KYKEON_PI_HOME": bad}, capture_output=True, text=True)
                self.assertEqual(result.returncode, 2)
                self.assertIn("KYKEON_PI_HOME", result.stderr)

    def test_failed_archive_preparation_cleans_stage_without_registering(self):
        repo, env = self.launcher()
        (repo / "scripts/pack-agent-root.py").write_text("#!/bin/sh\nexit 7\n")
        run = repo / "failed-run"
        result = subprocess.run(["sh", repo / "scripts/agent.sh", "pi", "--run-dir", run],
                                env=env, capture_output=True)
        self.assertEqual(result.returncode, 7)
        self.assertEqual(list(run.iterdir()), [])
        self.assertFalse((repo / "build/broker.tokens").exists())

    def test_launcher_missing_payload_does_not_register_a_token(self):
        repo, env = self.launcher()
        env["KYKEON_PI_PAYLOAD"] = str(self.root / "missing")
        result = subprocess.run(["sh", str(repo / "scripts/agent.sh"), "pi", "--", "--version"],
                                env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no Linux ARM64 Pi", result.stderr)
        self.assertFalse((repo / "build/broker.tokens").exists())


if __name__ == "__main__":
    unittest.main()
