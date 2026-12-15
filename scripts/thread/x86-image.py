"""Materialize this thread's x86_64 kernel, disk and tender arguments on demand."""
import gzip
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile

HERE = Path(__file__).resolve().parents[2]


def add_bytes(archive, path, data, mode=0o600):
    entry = tarfile.TarInfo(path)
    entry.mode = mode
    entry.uid = entry.gid = 1000
    entry.size = len(data)
    archive.addfile(entry, io.BytesIO(data))


def vector(values):
    data = b''.join(os.fsencode(value) + b'\0' for value in values)
    if len(data) > 32768 or len(values) > 255:
        raise ValueError('thread arguments exceed the x86 guest launch limits')
    return data


def add_program(archive, source, path):
    entry = archive.gettarinfo(str(source), path)
    entry.uid = entry.gid = 0
    entry.mode = 0o755
    with source.open('rb') as program:
        archive.addfile(entry, program)


def guest_tool(name, source, dest, *flags):
    if os.environ.get('KYKEON_RUNTIME_BIN'):
        import shutil
        shutil.copy2(HERE / 'libexec/x86_64' / name, dest)
    else:
        subprocess.run(['zig', 'cc', '-target', 'x86_64-linux-musl', '-Os', '-static', '-s',
                        *flags, HERE / 'scripts' / source, '-o', dest], check=True)


def add_tools(out, scratch, browser_script, restricted=False):
    thread = scratch / 'thread'
    subprocess.run([sys.executable, HERE / 'scripts/thread/build.py', '--arch', 'x86_64', thread], check=True)
    add_program(out, thread, 'usr/bin/thread')
    if restricted:
        return
    for alias in ('plan', 'land', 'agora', 'save'):
        entry = tarfile.TarInfo('usr/bin/' + alias)
        entry.type, entry.mode, entry.linkname = tarfile.SYMTYPE, 0o755, '/usr/bin/thread'
        out.addfile(entry)
    if browser_script:
        client = scratch / 'browser'
        guest_tool('browser', 'browser/client.c', client)
        add_program(out, client, 'usr/bin/browser')
        add_program(out, browser_script, 'usr/bin/bs')


BROKER_CONFIGS = {
    'home/agent/.codex/config.toml', 'home/agent/.config/muse/settings.json',
    'home/agent/.pi/agent/models.json', 'home/agent/.prime/agent/models.json',
    'home/agent/.config/opencode/opencode.json',
}


def launch(scratch, original):
    profile = os.environ['KYKEON_THREAD_PROFILE']
    if profile == 'mini-soma-agent':
        profile = 'gremlin'
    images = Path(os.environ.get('KYKEON_X86_AGENT_IMAGES', HERE / 'build/x86_64'))
    if profile not in ('claude', 'codex', 'grok', 'muse', 'pi', 'opencode', 'prime', 'gremlin', 'sh'):
        return None
    if profile == 'gremlin' and os.environ.get('MINI_SOMA_CHECK') == '1':
        return None  # This image does not bundle an x86 Soma checker.
    base = images / (profile + '.tar')
    if not base.exists():
        base = base.with_suffix('.tar.gz')
    if profile == 'gremlin' and not base.is_file():
        base = images / 'mini-soma-agent.tar'
        if not base.is_file():
            base = base.with_suffix('.tar.gz')
    split = original.index('--')
    options = original[:split]
    guest = original[split+2:]

    def values(prefix):
        return [v[len(prefix):] for v in guest if v.startswith(prefix)]
    services = values('--allow=')
    kernel = images / ('agent.hvt' if services else 'agent-offline.hvt')
    gremlin_kernel = images / ('gremlin.hvt' if services else 'gremlin-offline.hvt')
    if profile == 'gremlin' and gremlin_kernel.is_file():
        kernel = gremlin_kernel
    if not kernel.is_file() or not base.is_file():
        return None
    arm_disk = Path(next(v.split('=', 1)[1] for v in options if v.startswith('--block:rootfs=')))
    disk = scratch / 'agent.tar'
    with tarfile.open(arm_disk, 'r:') as arm:
        members = [(entry.name.removeprefix('./').strip('/'), entry) for entry in arm]
        names = {name for name, _ in members}
        browser_script = None
        if 'etc/kykeon/browser' in names:
            browser_script = images / 'bs'
            if not browser_script.is_file():
                browser_script = HERE.parent / 'browser-script/target/x86_64-unknown-linux-musl/release/bs'
            if not browser_script.is_file():
                return None
        with (gzip.open(base, 'rb') if base.suffix == '.gz' else base.open('rb')) as src, disk.open('wb') as dst:
            shutil.copyfileobj(src, dst, 1024*1024)
        with tarfile.open(disk, 'r:') as built:
            def get(path):
                return built.extractfile(path).read().rstrip(b'\0').decode().split('\0')
            args = json.loads(os.environ['KYKEON_THREAD_ARGV'])
            executable = '/bin/sh' if profile == 'sh' else get('etc/kykeon/argv')[0]
            restricted = profile == 'gremlin' and 'MINI_SOMA_TRUST=untrusted' in values('--env=')
            if restricted:
                executable = '/usr/bin/mini-soma-restricted'
                if args != [executable, '--restricted-v1'] or executable[1:] not in built.getnames():
                    raise ValueError('x86 guest lacks the restricted gremlin entry')
            kept = os.environ.get('KYKEON_KEPT_SNAPSHOT') == '1'
            rpc = args[0] == '/usr/bin/gizmo-rpc'
            if rpc:
                args[1] = executable
            elif not (kept and args[0] == '/usr/bin/thread-shell'):
                args[0] = executable
            env = dict(item.split('=', 1) for item in get('etc/kykeon/env'))
        with tarfile.open(disk, 'a', format=tarfile.USTAR_FORMAT) as out:
            base_length = out.offset
            env.update(item.split('=', 1) for item in values('--env='))
            if profile == 'pi':
                env['PI_PACKAGE_DIR'] = '/opt/pi/pi'
            if 'etc/kykeon/thread' in names:
                add_tools(out, scratch, browser_script, restricted)
                goal = os.environ.get('AGORA_THREAD_GOAL') == '1'
                if goal and profile == 'opencode' and 'run' in args[1:]:
                    view = scratch / 'chat-view'
                    guest_tool('chat-view', 'thread/chat-view.c', view)
                    add_program(out, view, 'usr/bin/chat-view')
                    args[:0] = ['/usr/bin/chat-view', 'OpenCode']
                if kept:
                    if rpc or args[0] == '/usr/bin/thread-shell':
                        name = args[0].split('/')[-1]
                        tool = scratch / name
                        guest_tool(name, 'thread/' + ('shell.c' if name == 'thread-shell' else 'gizmo-rpc.c'), tool)
                        add_program(out, tool, 'usr/bin/' + name)
                    args[:0] = ['/usr/bin/thread', 'run-kept']
                explicit_exec = profile == 'codex' and 'exec' in args[1:]
                # Older kernels lack the keyboard device opened by this entry point.
                interactive = (goal and profile not in ('sh', 'gremlin') and not explicit_exec and services
                               and b'/usr/bin/kykeon-terminal\0' in kernel.read_bytes())
                if interactive or (kept and not rpc):
                    wrapper = scratch / 'kykeon-terminal'
                    guest_tool('kykeon-terminal', 'thread/input.c', wrapper, '-DKYKEON_TERMINAL')
                    add_program(out, wrapper, 'usr/bin/kykeon-terminal')
                    args.insert(0, '/usr/bin/kykeon-terminal')
                    env['TERM'] = 'xterm-256color'
                elif goal and not explicit_exec:
                    modes = {'codex': ['exec', '--skip-git-repo-check'], 'claude': ['-p'],
                             'grok': ['-p'], 'muse': ['exec'], 'pi': ['--print']}
                    if profile == 'prime':
                        args[1:1] = ['--mode', 'json', '--print']
                    else:
                        args[1:1] = modes.get(profile, [])
                    if profile == 'codex':
                        if '--no-daemon' in args:
                            args.remove('--no-daemon')
                        args[1:1] = ['--no-daemon', '--disable', 'plugins', '--disable', 'remote_plugin']
            if 'etc/kykeon/market-db' in names:
                client = scratch / 'market-agora'
                subprocess.run([sys.executable, HERE / 'scripts/thread/build.py', '--arch', 'x86_64', client], check=True)
                add_program(out, client, 'usr/bin/agora')
            gateway = next(iter(values('--broker=')), None)
            configs = {'etc/kykeon/browser', 'etc/kykeon/thread', 'etc/kykeon/market-db'}
            if profile == 'gremlin':
                configs.update(('etc/mini-soma.cap', 'etc/kykeon/gremlin.json'))
            if profile == 'pi' and 'etc/kykeon/thread' in names:
                configs.add('etc/agora-sonic.mjs')
            if kept:
                configs.update(('etc/kykeon/gizmo-system.md', 'etc/agora-mail.mjs', 'etc/agora-mail.send'))
            for name, entry in members:
                if name.startswith('home/agent/') or name == 'home/agent' or name in configs:
                    entry.name = name
                    entry.uid = entry.gid = 1000
                    if name == 'home/agent/.claude/settings.json' and profile == 'claude' and entry.isfile():
                        settings = json.load(arm.extractfile(entry))
                        for key, value in settings.get('env', {}).items():
                            effective = env.setdefault(key, value)
                            settings['env'][key] = effective.replace('http://broker.internal:', f'http://{gateway}:') if gateway else effective
                        add_bytes(out, name, json.dumps(settings).encode(), entry.mode)
                        continue
                    if gateway and name in BROKER_CONFIGS and entry.isfile():
                        data = arm.extractfile(entry).read().replace(b'http://broker.internal:', f'http://{gateway}:'.encode())
                        add_bytes(out, name, data, entry.mode)
                        continue
                    out.addfile(entry, arm.extractfile(entry) if entry.isfile() else None)
            if gateway:
                # Some agent transports bypass libc's hosts-file lookup.
                for key, value in env.items():
                    env[key] = value.replace('http://broker.internal:', f'http://{gateway}:')
                add_bytes(out, 'etc/hosts', f'127.0.0.1 localhost\n{gateway} broker.internal\n'.encode(), 0o644)
            add_bytes(out, 'etc/kykeon/argv', vector(args))
            add_bytes(out, 'etc/kykeon/env', vector([f'{k}={v}' for k, v in env.items()]))
    with disk.open('ab') as stream:
        stream.write(bytes(-stream.tell() % 4096))
    # Only this prefix came from the immutable vendor image. The append
    # contains this run's credentials, workspace and thread tools.
    (scratch / 'agent-base.json').write_text(json.dumps([base.name.removesuffix('.gz'), base_length]))
    tender = []
    for opt in options:
        if (profile == 'gremlin' and opt.startswith('--mem=') and
                not os.environ.get('KYKEON_AGENT_MEMORY_MIB')):
            opt = '--mem=384' if kernel == gremlin_kernel else '--mem=2048'
        elif opt.startswith('--block:rootfs='):
            opt = '--block:rootfs=' + str(disk)
        elif opt.startswith('--block-sector-size:rootfs='):
            opt = '--block-sector-size:rootfs=4096'
        elif opt.startswith(('--net:', '--net-mac:', '--net-mtu:')):
            if not services:
                continue
            opt = opt.split(':', 1)[0] + ':service=' + opt.split('=', 1)[1]
        tender.append(opt)
    return tender + ['--', str(kernel)] + (['agent-net', ','.join(services)] if services else ['agent'])


if __name__ == '__main__':
    result = launch(Path(sys.argv[1]), json.load(sys.stdin))
    if result is None:
        sys.exit(3)
    print(json.dumps(result))
