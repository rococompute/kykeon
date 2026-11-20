"""Runs inside the guest: real Python imports, asyncio, REPL protocol and shell."""
import asyncio
import importlib
import json
from pathlib import Path
import sys

for name in ['ssl', 'ctypes', 'sqlite3', 'requests', 'httpx', 'yaml', 'tomli', 'dotenv',
             'pandas', 'numpy', 'scipy', 'bs4', 'lxml', 'pydantic', 'tyro', 'rlm.repl', 'rlm.mcp']:
    importlib.import_module(name)
    print('import-ok:', name, flush=True)


async def main():
    path = Path('prime-proof.txt')
    path.write_text('alpha')
    assert path.read_text() == 'alpha'
    path.write_text(path.read_text().replace('alpha', 'beta'))
    child = await asyncio.create_subprocess_exec('/bin/sh', '-c', 'cat prime-proof.txt',
                                                  stdout=asyncio.subprocess.PIPE)
    out, _ = await child.communicate()
    assert child.returncode == 0 and out == b'beta', (child.returncode, out)
    child = await asyncio.create_subprocess_exec('/bin/sh', '-c',
        'exec 9>&0 0</dev/null; read -r gate <&9; cat; printf "%s" "$gate"',
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    out, _ = await child.communicate(b'gate-ok\n')
    assert child.returncode == 0 and out == b'gate-ok', (child.returncode, out)
    kernel = await asyncio.create_subprocess_exec(sys.executable, '-P', '-s', '-m', 'rlm.repl',
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    try:
        ready = json.loads(await asyncio.wait_for(kernel.stdout.readline(), 20))
        assert ready.get('event') == 'ready' and ready.get('protocol') == 3, ready
        async def cell(identity, code):
            kernel.stdin.write((json.dumps({'type': 'execute', 'id': identity, 'code': code}) + '\n').encode())
            await kernel.stdin.drain()
            events = []
            while True:
                line = await asyncio.wait_for(kernel.stdout.readline(), 20)
                assert line, 'REPL closed before cell completed'
                event = json.loads(line)
                events.append(event)
                assert event.get('event') != 'error', event
                if event.get('event') == 'done' and event.get('id') == identity:
                    return events
        await cell('first', 'value = 40')
        result = await cell('second', 'value + 2')
        assert any(e.get('event') == 'result' and e.get('text') == '42' for e in result), result
        result = await cell('shell', "from rlm import bash\nr = await bash('printf prime-shell-ok')\nprint(r.exit_code, r.output)")
        text = ''.join(e.get('text', '') for e in result if e.get('event') == 'stdout')
        assert '0 prime-shell-ok' in text, result
        kernel.stdin.write(b'{"type":"shutdown"}\n')
        await kernel.stdin.drain()
        assert await asyncio.wait_for(kernel.wait(), 10) == 0
    finally:
        if kernel.returncode is None:
            kernel.kill()
            await kernel.wait()
    print('prime-python: ok (imports, files, asyncio, persistent REPL, shell)', flush=True)


asyncio.run(main())
