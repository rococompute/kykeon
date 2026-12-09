#!/usr/bin/env python3
"""Own one lazy Chromium unikernel for the lifetime of an agent.sh run."""
from collections import deque
from datetime import datetime, timezone
import fcntl
import hashlib
import hmac
import ipaddress
import os
from pathlib import Path
import re
import secrets
import select
import signal
import shutil
import socketserver
import subprocess
import sys
import tempfile
import tarfile
import threading

from viewer import Viewer

HERE = Path(__file__).resolve().parents[2]


def guest_client():
    source = HERE / 'scripts/browser/client.c'
    cache = HERE / 'build/browser'
    cache.mkdir(parents=True, exist_ok=True)
    client = cache / 'client'
    with (cache / 'build.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not client.exists() or source.stat().st_mtime_ns > client.stat().st_mtime_ns:
            staged = cache / 'client.tmp'
            subprocess.run(['zig', 'cc', '-target', 'aarch64-linux-musl', '-Os', '-static',
                            '-s', '-Wl,--image-base=0x400000', source, '-o', staged], check=True)
            staged.replace(client)
        if not (os.environ.get('KYKEON_BROWSER_PREVIEW') and os.environ.get('KYKEON_BROWSER_LOG_DIR')):
            return client
        source_dir = source.parent / 'watch'
        watcher = cache / 'browser-watch'
        inputs = [Path(__file__), source_dir / 'Cargo.toml', source_dir / 'Cargo.lock', source_dir / 'src/main.rs']
        if not watcher.exists() or any(p.stat().st_mtime_ns > watcher.stat().st_mtime_ns for p in inputs):
            target = 'aarch64-unknown-linux-musl'
            artifacts = cache / 'cargo'
            env = dict(os.environ, CARGO_TARGET_DIR=str(artifacts),
                       CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER='rust-lld',
                       RUSTFLAGS='-C linker-flavor=ld.lld -C relocation-model=static -C link-arg=--image-base=0x400000')
            subprocess.run(['cargo', 'build', '--locked', '--release', '--target', target],
                           cwd=source_dir, env=env, check=True)
            staged = watcher.with_suffix('.tmp')
            shutil.copy2(artifacts / target / 'release' / watcher.name, staged)
            staged.replace(watcher)
    return client


def watch_disk(rootfs, watcher):
    # Keep the original tar offsets for the tender's read-only ELF mappings.
    # APFS clones share the payload and only the extra executable takes space.
    key = hashlib.sha256(str(rootfs.resolve()).encode()).hexdigest()[:16]
    output = watcher.parent / ('watch-' + key + '.tar')
    with (watcher.parent / 'build.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if output.exists() and output.stat().st_mtime_ns >= max(
                rootfs.stat().st_mtime_ns, watcher.stat().st_mtime_ns):
            return output
        # A packaged watch disk can serve every session directly, including
        # from a read-only volume. Only reuse a regular, executable helper
        # whose bytes match this installation.
        with tarfile.open(rootfs, 'r:') as archive:
            try:
                member = archive.getmember('./browser-watch')
            except KeyError:
                member = None
            if (member is not None and member.isfile() and member.mode & 0o111
                    and member.size == watcher.stat().st_size):
                with archive.extractfile(member) as helper:
                    if helper.read() == watcher.read_bytes():
                        return rootfs
        staged = output.with_suffix('.tmp')
        subprocess.run(['/bin/cp', '-c', rootfs, staged], check=True)
        staged.chmod(0o600)
        with tarfile.open(staged, 'a') as archive:
            archive.add(watcher, arcname='./browser-watch', recursive=False)
        with staged.open('ab') as disk:
            disk.write(bytes(-disk.tell() % 32768))
        staged.replace(output)
    return output


def stop_browser(child):
    # scripts/run starts a pipeline. Its whole process group belongs to this run.
    if child.poll() is not None:
        return
    try:
        os.killpg(child.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        child.wait(5)
    except subprocess.TimeoutExpired:
        os.killpg(child.pid, signal.SIGKILL)
        child.wait()


def telemetry(file, event):
    if file:
        with open(file, 'a', encoding='utf-8') as output:
            print(datetime.now(timezone.utc).isoformat(timespec='seconds'), event, file=output)


def watch_browser(argv):
    # Agora can kill the turn's whole process group on timeout. The pipe is
    # the ownership lease: the kernel closes it even if the allocator dies.
    def terminate(signum, frame):
        raise SystemExit(128 + signum)

    signal.signal(signal.SIGTERM, terminate)
    child = subprocess.Popen(argv, stdin=subprocess.DEVNULL, start_new_session=True)
    try:
        telemetry(os.environ.get('KYKEON_BROWSER_LOG'), 'Browser launcher started')
        while child.poll() is None:
            if select.select([sys.stdin], [], [], 0.5)[0]:
                break
        return child.poll() or 0
    finally:
        stop_browser(child)
        telemetry(os.environ.get('KYKEON_BROWSER_LOG'), f'Browser launcher stopped (status {child.returncode})')


class Browser:
    def __init__(self, repository, network):
        self.repository = repository
        self.network = network
        self.lock = threading.Lock()
        self.child = None
        self.viewer = None
        self.owner = None
        self.uri = None
        self.closed = False
        self.console = None

    def allocate(self, peer, port):
        with self.lock:
            if self.closed:
                raise RuntimeError('agent is stopping')
            if ipaddress.IPv4Address(peer) not in self.network:
                raise RuntimeError('agent address is outside the configured subnet')
            if self.owner is not None and peer != self.owner:
                raise RuntimeError('browser belongs to a different guest')
            if self.child is not None:
                if self.child.poll() is None:
                    if self.uri is None:
                        raise RuntimeError('browser is waiting for compute or starting; retry browser allocation')
                    return self.uri
                self.child.stdin.close()
                self.console.join()
                self.child = self.viewer = self.uri = None
            env = dict(os.environ, KYKEON=str(HERE), KYKEON_VMNET_PEER=peer, KYKEON_CDP_PORT=str(port))
            env.pop("AGORA_PLACEMENT_FILE", None)  # a browser has its own lifetime and placement
            log_file = None
            if directory := os.environ.get('KYKEON_BROWSER_LOG_DIR'):
                Path(directory).mkdir(mode=0o700, parents=True, exist_ok=True)
                log_file = Path(directory) / (secrets.token_hex(16) + '.log')
                env['KYKEON_BROWSER_LOG'] = str(log_file)
            if log_file and os.environ.get('KYKEON_BROWSER_PREVIEW'):
                rootfs = Path(env.get('BROWSER_ROOTFS', self.repository / '_build/rootfs.tar'))
                env['BROWSER_ROOTFS'] = str(watch_disk(rootfs, HERE / 'build/browser/browser-watch'))
                self.viewer = Viewer(log_file)
                env['KYKEON_BROWSER_WATCH'] = '1'
            self.owner = peer
            self.child = subprocess.Popen([sys.executable, __file__, '--watch-browser',
                                           self.repository / 'scripts/run', 'cdp', str(port)],
                                          stdin=subprocess.PIPE,
                                          env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                          start_new_session=True, text=True, errors='replace')
            ready = threading.Event()
            address = []
            path = []
            log = deque(maxlen=8)
            child = self.child

            viewer = self.viewer

            def read_console():
                with child.stdout as stream:
                    for line in stream:
                        if line.startswith('AGORA_FRAME '):
                            try:
                                if viewer:
                                    viewer.publish(line[12:].strip().encode('ascii'))
                            except (ValueError, UnicodeError):
                                pass
                            continue
                        if line.strip() == 'AGORA_HTTP 403':
                            telemetry(log_file, 'Page access refused (HTTP 403)')
                            continue
                        if line.strip() == 'AGORA_HTTP 429':
                            telemetry(log_file, 'Page rate limited (HTTP 429)')
                            continue
                        log.append(line.strip())
                        endpoint = re.fullmatch(r'CDP endpoint: http://([0-9.]+):' + str(port), line.strip())
                        devtools = re.fullmatch(r'DevTools listening on ws://127\.0\.0\.1:' + str(port)
                                                + r'(/devtools/browser/[0-9a-fA-F-]+)', line.strip())
                        if endpoint:
                            address[:] = [endpoint[1]]
                        if devtools:
                            path[:] = [devtools[1]]
                        if address and path and not ready.is_set():
                            if ipaddress.ip_address(address[0]) in self.network:
                                self.uri = f'ws://{address[0]}:{port}{path[0]}'
                                telemetry(log_file, 'Chromium ready for agent QA')
                            ready.set()
                ready.set()
                if viewer:
                    viewer.close()

            self.console = threading.Thread(target=read_console, daemon=True)
            self.console.start()
            if ready.wait(35):
                if self.uri:
                    return self.uri
            elif env.get('AGORA_COMPUTE_HVT') and child.poll() is None:
                # A pool can queue or stage a guest longer than one CDP request.
                # Keep this allocation; the same caller can reconnect when ready.
                raise RuntimeError('browser is waiting for compute or starting; retry browser allocation')
            telemetry(log_file, 'Chromium startup failed')
            print('browser startup:', *list(log), sep='\n', file=sys.stderr)
            child.stdin.close()
            child.wait()
            self.console.join()
            self.child = self.viewer = self.uri = None
            raise RuntimeError('Chromium did not publish a CDP endpoint on the agent subnet; check the browser image and launcher log')

    def close(self):
        with self.lock:
            self.closed = True
            if self.viewer:
                self.viewer.close()
                self.viewer = None
            if self.child is not None:
                self.child.stdin.close()
                self.child.wait()


def main(argv):
    gateway = os.environ.get('KYKEON_GATEWAY', '192.168.105.1')
    network = ipaddress.IPv4Network(os.environ.get('KYKEON_BROWSER_SUBNET', gateway + '/24'), strict=False)
    if ipaddress.IPv4Address(gateway) not in network:
        sys.exit('browser: KYKEON_BROWSER_SUBNET must include KYKEON_GATEWAY')
    if sys.platform != 'darwin':
        sys.exit('browser: paired browser VMs require macOS vmnet')
    repository = Path(os.environ.get('KYKEON_BROWSER_REPO', HERE.parent / 'unikernel-browser')).resolve()
    for file in [repository / 'scripts/run', Path(os.environ.get('BROWSER_IMAGE', repository / '_build/browser.hvt')),
                 Path(os.environ.get('BROWSER_ROOTFS', repository / '_build/rootfs.tar'))]:
        if not file.is_file():
            sys.exit(f'browser: missing {file}; build the unikernel-browser CDP image first')
    preview = os.environ.get('KYKEON_BROWSER_PREVIEW')
    if preview is not None:
        host, _, port = preview.partition(':')
        try:
            address = ipaddress.IPv4Address(host)
        except ipaddress.AddressValueError:
            sys.exit('browser: preview must be a numeric IPv4:PORT')
        if (address not in network or address in (network.network_address, network.broadcast_address,
                                                  ipaddress.IPv4Address(gateway))
                or not re.fullmatch('[1-9][0-9]{0,4}', port) or int(port) > 65535):
            sys.exit('browser: preview must be a guest IPv4:PORT on the vmnet subnet')
    client = guest_client()
    browser = Browser(repository, network)
    token = secrets.token_hex(32)

    class Allocate(socketserver.StreamRequestHandler):
        def handle(self):
            self.connection.settimeout(5)
            credential = self.rfile.readline(66)
            if not hmac.compare_digest(credential, token.encode() + b'\n'):
                self.wfile.write(b'unauthorized\n')
                return
            try:
                uri = browser.allocate(self.client_address[0], self.server.server_address[1])
            except (RuntimeError, OSError) as error:
                uri = str(error)
            self.wfile.write((uri + '\n').encode())

    with tempfile.TemporaryDirectory(prefix='kykeon-browser-') as directory, \
            socketserver.ThreadingTCPServer((gateway, 0), Allocate) as server:
        server.daemon_threads = True
        port = server.server_address[1]
        config = Path(directory) / 'browser'
        config.write_text(f'{gateway} {port} {token}\n')
        env = dict(os.environ, KYKEON_BROWSER_CONFIG=str(config), KYKEON_BROWSER_CLIENT=str(client),
                   KYKEON_BROWSER_PORT=str(port), KYKEON_BROWSER_SUBNET=str(network))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        agent = subprocess.Popen(argv, env=env)
        def forward(signum, frame):
            agent.send_signal(signum)
        try:
            for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
                signal.signal(sig, forward)
            return agent.wait()
        finally:
            server.shutdown()
            browser.close()


if __name__ == '__main__':
    if sys.argv[1:2] == ['--watch-browser']:
        sys.exit(watch_browser(sys.argv[2:]))
    sys.exit(main(sys.argv[1:]))
