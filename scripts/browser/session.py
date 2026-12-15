#!/usr/bin/env python3
"""Own one lazy Chromium unikernel for the lifetime of an agent.sh run."""
from collections import deque
from datetime import datetime, timezone
import fcntl
import hashlib
import hmac
import ipaddress
import json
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

from relay import Relay
from viewer import Viewer

HERE = Path(__file__).resolve().parents[2]


def access_mode():
    # Existing C12 launches explicitly request a preview and its viewer log.
    legacy_view = os.environ.get('KYKEON_BROWSER_PREVIEW') and os.environ.get('KYKEON_BROWSER_LOG_DIR')
    mode = os.environ.get('BROWSER_HOST_ACCESS', 'viewer' if legacy_view else 'agent')
    if mode not in ('agent', 'viewer', 'devtools'):
        raise ValueError('BROWSER_HOST_ACCESS must be agent, viewer or devtools')
    return mode


def prepare_client():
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
    return client


def prepare_watcher(architecture):
    if architecture not in ('aarch64', 'x86_64'):
        raise ValueError(f'unsupported browser architecture: {architecture}')
    cache = HERE / 'build/browser'
    if architecture != 'aarch64':
        cache /= architecture
    cache.mkdir(parents=True, exist_ok=True)
    source = HERE / 'scripts/browser/watch'
    watcher = cache / 'browser-watch'
    inputs = [Path(__file__), source / 'Cargo.toml', source / 'Cargo.lock', source / 'src/main.rs']
    with (cache / 'build.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not watcher.exists() or any(p.stat().st_mtime_ns > watcher.stat().st_mtime_ns for p in inputs):
            target = f'{architecture}-unknown-linux-musl'
            artifacts = cache / 'cargo'
            env = dict(os.environ, CARGO_TARGET_DIR=str(artifacts),
                       RUSTFLAGS='-C linker-flavor=ld.lld ' + (
                           '-C relocation-model=pic -C target-feature=+crt-static' if architecture == 'x86_64'
                           else '-C relocation-model=static -C link-arg=--image-base=0x400000'))
            env['CARGO_TARGET_' + target.upper().replace('-', '_') + '_LINKER'] = 'rust-lld'
            subprocess.run(['cargo', 'build', '--locked', '--release', '--target', target],
                           cwd=source, env=env, check=True)
            staged = watcher.with_suffix('.tmp')
            shutil.copy2(artifacts / target / 'release' / watcher.name, staged)
            staged.touch()
            staged.replace(watcher)
    return watcher


def browser_architecture(rootfs):
    with tarfile.open(rootfs, 'r:') as archive:
        for member in archive:
            if member.name.removeprefix('./') == 'opt/chromium/chrome' and member.isfile():
                with archive.extractfile(member) as chrome:
                    header = chrome.read(20)
                if len(header) == 20 and header[:6] == b'\x7fELF\x02\x01':
                    architecture = {183: 'aarch64', 62: 'x86_64'}.get(int.from_bytes(header[18:20], 'little'))
                    if architecture:
                        return architecture
                break
    raise ValueError(f'no supported Chromium executable in {rootfs}')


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


class AllocationPending(RuntimeError):
    pass


ALLOCATION_WAIT_SECONDS = 35


class Browser:
    def __init__(self, repository, network, *, standalone=False):
        self.standalone = standalone
        self.repository = repository
        self.network = network
        self.lock = threading.Lock()
        self.child = None
        self.viewer = None
        self.owner = None
        self.uri = None
        wait_file = os.environ.get("AGORA_BROWSER_WAIT_FILE")
        self.wait_file = Path(wait_file) if wait_file else None
        self.closed = False
        self.console = None

    def allocate(self, peer, port, guest_args=()):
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
                        raise AllocationPending('browser is waiting for compute or starting; retry browser allocation')
                    if self.wait_file:
                        self.wait_file.unlink(missing_ok=True)
                    return self.uri
                self.child.stdin.close()
                self.console.join()
                self.child = self.viewer = self.uri = None
                if self.wait_file:
                    self.wait_file.unlink(missing_ok=True)
            env = dict(os.environ, KYKEON=str(HERE), KYKEON_VMNET_PEER=peer, KYKEON_CDP_PORT=str(port))
            env.pop("AGORA_REQUIRED_HOST", None)  # Only the orchestrator VM holds the host lease.
            if browser_host := env.pop("AGORA_BROWSER_HOST", None):
                env["AGORA_TARGET_HOST"] = browser_host
            # A viewer may replace the native disk with a watched copy below.
            # Only the standard image pair can be substituted during placement.
            if not env.get('BROWSER_IMAGE') and not env.get('BROWSER_ROOTFS'):
                env['AGORA_IMAGE_ID'] = 'unikernel-browser'
            if self.standalone:
                env["KYKEON_STANDALONE_ACCESS"] = "1"
            env.pop("AGORA_PLACEMENT_FILE", None)  # a browser has its own lifetime and placement
            log_file = None
            if directory := os.environ.get('KYKEON_BROWSER_LOG_DIR'):
                Path(directory).mkdir(mode=0o700, parents=True, exist_ok=True)
                log_file = Path(directory) / (secrets.token_hex(16) + '.log')
                env['KYKEON_BROWSER_LOG'] = str(log_file)
            mode = access_mode()
            relay = None
            info = None
            scratch = None
            if mode != 'agent':
                if log_file is None:
                    scratch = tempfile.TemporaryDirectory(prefix='browser-access-')
                    log_file = Path(scratch.name) / (secrets.token_hex(16) + '.log')
                rootfs = Path(env.get('BROWSER_ROOTFS', self.repository / '_build/rootfs.tar'))
                env['BROWSER_ROOTFS'] = str(watch_disk(rootfs, prepare_watcher(browser_architecture(rootfs))))
                self.viewer = Viewer(log_file)
                env['KYKEON_BROWSER_WATCH'] = '1'

            def close_access():
                if info:
                    info.unlink(missing_ok=True)
                if relay:
                    relay.close()
                if self.viewer:
                    self.viewer.close()
                if scratch:
                    scratch.cleanup()

            self.owner = peer
            try:
                if mode == 'devtools':
                    relay = Relay(env.get('KYKEON_GATEWAY', '192.168.105.1'))
                    env.update(KYKEON_CDP_RELAY=relay.endpoint, KYKEON_CDP_TOKEN=relay.token)
                self.child = subprocess.Popen([sys.executable, __file__, '--watch-browser',
                                               self.repository / 'scripts/run', 'cdp', str(port), *guest_args],
                                              stdin=subprocess.PIPE,
                                              env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                              start_new_session=True, text=True, errors='replace')
            except BaseException:
                close_access()
                raise
            ready = threading.Event()
            address = []
            path = []
            log = deque(maxlen=8)
            child = self.child

            viewer = self.viewer

            def publish_access():
                nonlocal info
                if viewer:
                    endpoints = {'mode': mode, 'viewerURL': viewer.url}
                    if relay:
                        endpoints['devtoolsURL'] = relay.url
                        if self.standalone:
                            print(f'CDP endpoint: {relay.url}', flush=True)
                    info = log_file.with_suffix('.access.json')
                    staged = info.with_suffix('.tmp-json')
                    staged.write_text(json.dumps(endpoints))
                    staged.replace(info)
                    for key, value in endpoints.items():
                        if key.endswith('URL'):
                            telemetry(log_file, f'{key} {value}')
                            print(f'Browser {key} {value}', file=sys.stderr, flush=True)

            def read_console():
                try:
                    consume_console()
                finally:
                    ready.set()
                    close_access()

            def consume_console():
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
                        line = line.strip()
                        if (line.startswith('Agora: waiting for a compatible host') or
                                re.fullmatch(r'Agora: [0-9]+ MiB guest assigned to [^\s]+', line) or
                                line == 'DHCP timed out'):
                            telemetry(log_file, line)
                        log.append(line)
                        endpoint = re.fullmatch(r'CDP endpoint: http://([0-9.]+):' + str(port), line.strip())
                        devtools = re.fullmatch(r'DevTools listening on ws://127\.0\.0\.1:' + str(port)
                                                + r'(/devtools/browser/[0-9a-fA-F-]+)', line.strip())
                        if endpoint:
                            address[:] = [endpoint[1]]
                        if devtools:
                            path[:] = [devtools[1]]
                        if address and path and not ready.is_set():
                            if ipaddress.ip_address(address[0]) in self.network:
                                publish_access()
                                self.uri = f'ws://{address[0]}:{port}{path[0]}'
                                telemetry(log_file, 'Chromium ready for agent QA')
                            ready.set()

            self.console = threading.Thread(target=read_console, daemon=True)
            self.console.start()
            if ready.wait(ALLOCATION_WAIT_SECONDS):
                if self.uri:
                    return self.uri
            elif env.get('AGORA_COMPUTE_HVT') and child.poll() is None:
                # A pool can queue or stage a guest longer than one CDP request.
                # Keep this allocation; the same caller can reconnect when ready.
                if self.wait_file and log_file:
                    staged = self.wait_file.with_suffix(".tmp")
                    staged.write_text(log_file.stem)
                    staged.replace(self.wait_file)
                    if self.uri:
                        self.wait_file.unlink(missing_ok=True)
                        return self.uri
                    telemetry(log_file, 'Browser request pending; waiting for Chromium readiness')
                raise AllocationPending('browser is waiting for compute or starting; retry browser allocation')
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
            if self.child is not None:
                self.child.stdin.close()
                self.child.wait()
                if self.console:
                    self.console.join()


def standalone(repository, args):
    gateway = os.environ.get('KYKEON_GATEWAY', '192.168.105.1')
    network = ipaddress.IPv4Network(os.environ.get('KYKEON_BROWSER_SUBNET', gateway + '/24'), strict=False)
    port = int(args.pop(0)) if args and args[0].isdigit() else 9222
    if not 1 <= port <= 65535:
        sys.exit('browser: CDP port must be between 1 and 65535')
    if sys.platform != 'darwin':
        sys.exit('standalone host access requires macOS vmnet')
    browser = Browser(Path(repository), network, standalone=True)
    def stop(signum, frame):
        raise SystemExit(128 + signum)
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, stop)
    try:
        try:
            browser.allocate(gateway, port, args)
        except AllocationPending:
            # Standalone owns this allocation until signalled, including staging time.
            pass
        return browser.child.wait()
    finally:
        browser.close()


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
    client = prepare_client()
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
    if len(sys.argv) == 4 and sys.argv[1] == '--watch-disk':
        print(watch_disk(Path(sys.argv[3]), prepare_watcher(sys.argv[2])))
        sys.exit(0)
    if len(sys.argv) == 3 and sys.argv[1] == '--build-watcher':
        print(prepare_watcher(sys.argv[2]))
        sys.exit(0)
    if sys.argv[1:2] == ['--watch-browser']:
        sys.exit(watch_browser(sys.argv[2:]))
    try:
        access_mode()
    except ValueError as error:
        sys.exit(str(error))
    if sys.argv[1:2] == ['--standalone']:
        sys.exit(standalone(sys.argv[2], sys.argv[3:]))
    sys.exit(main(sys.argv[1:]))
