"""Check the per-agent allocation budget with a stand-in for scripts/run."""
from concurrent.futures import ThreadPoolExecutor
import ipaddress
import os
import subprocess
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts/browser'))
from session import Browser


class BrowserBudget(unittest.TestCase):
    def test_release_after_allocator_exit(self):
        watcher = subprocess.Popen([sys.executable, str(Path(__file__).resolve().parents[1] /
                                    'scripts/browser/session.py'), '--watch-browser', 'sh', '-c',
                                    'echo $$; exec sleep 60'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   text=True)
        with watcher:
            child_pid = int(watcher.stdout.readline())
            watcher.stdin.close()
            self.assertEqual(watcher.wait(8), 0)
            with self.assertRaises(ProcessLookupError):
                os.kill(child_pid, 0)

    def test_lifetime(self):
        with tempfile.TemporaryDirectory() as directory:
            repo = Path(directory)
            (repo / 'scripts').mkdir()
            calls = repo / 'calls'
            launcher = repo / 'scripts/run'
            launcher.write_text(f'''#!/bin/sh
echo boot >> "{calls}"
echo "CDP endpoint: http://192.168.105.7:$2"
echo "DevTools listening on ws://127.0.0.1:$2/devtools/browser/abc"
exec sleep 60
''')
            launcher.chmod(0o700)
            browser = Browser(repo, ipaddress.ip_network('192.168.105.0/24'))
            self.addCleanup(browser.close)
            self.assertFalse(calls.exists())
            with ThreadPoolExecutor(4) as pool:
                urls = list(pool.map(lambda _: browser.allocate('192.168.105.8', 9090), range(4)))
            self.assertEqual(urls, ['ws://192.168.105.7:9090/devtools/browser/abc'] * 4)
            self.assertEqual(calls.read_text().splitlines(), ['boot'])
            with self.assertRaisesRegex(RuntimeError, 'different guest'):
                browser.allocate('192.168.105.9', 9090)
            browser.close()
            self.assertIsNotNone(browser.child.poll())
            with self.assertRaisesRegex(RuntimeError, 'stopping'):
                browser.allocate('192.168.105.8', 9090)


if __name__ == '__main__':
    unittest.main()
