"""Check the per-agent allocation budget with a stand-in for scripts/run."""
from concurrent.futures import ThreadPoolExecutor
import base64
import http.client
import ipaddress
import os
import subprocess
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts/browser'))
from session import Browser
from viewer import Viewer


class BrowserBudget(unittest.TestCase):
    def test_observer_serves_only_frames_and_expires(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / ('a' * 32 + '.log')
            viewer = Viewer(log)
            try:
                connection = http.client.HTTPConnection('127.0.0.1', viewer.server.server_port, timeout=2)
                self.addCleanup(connection.close)
                connection.request('GET', '/json/list')
                self.assertEqual(connection.getresponse().status, 404)
                connection.request('POST', '/' + log.stem)
                self.assertEqual(connection.getresponse().status, 501)
                with self.assertRaises(ValueError):
                    viewer.publish(b'not a frame')
                connection.request('GET', '/' + log.stem)
                with connection.getresponse() as stream:
                    self.assertEqual(stream.status, 200)
                    for suffix in (b'one', b'two'):
                        frame = b'\xff\xd8\xff' + suffix + b'\xff\xd9'
                        viewer.publish(base64.b64encode(frame))
                        self.assertEqual(stream.readline(), b'--frame\r\n')
                        self.assertEqual(stream.readline(), b'Content-Type: image/jpeg\r\n')
                        self.assertEqual(stream.readline(), f'Content-Length: {len(frame)}\r\n'.encode())
                        self.assertEqual(stream.readline(), b'\r\n')
                        self.assertEqual(stream.read(len(frame) + 2), frame + b'\r\n')
                still = http.client.HTTPConnection('127.0.0.1', viewer.server.server_port, timeout=2)
                self.addCleanup(still.close)
                still.request('GET', '/' + log.stem + '/frame.jpg?1')
                with still.getresponse() as response:
                    self.assertEqual(response.status, 200)
                    self.assertEqual(response.getheader('Content-Type'), 'image/jpeg')
                    self.assertEqual(response.read(), frame)
            finally:
                viewer.close()
            self.assertIn('Browser session ended', viewer.page.read_text())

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
            browser.child.terminate()
            browser.child.wait(8)
            with self.assertRaisesRegex(RuntimeError, 'different guest'):
                browser.allocate('192.168.105.9', 9090)
            launcher.write_text(launcher.read_text().replace('/browser/abc', '/browser/def'))
            with ThreadPoolExecutor(4) as pool:
                replacements = list(pool.map(lambda _: browser.allocate('192.168.105.8', 9090), range(4)))
            self.assertEqual(replacements, ['ws://192.168.105.7:9090/devtools/browser/def'] * 4)
            self.assertEqual(calls.read_text().splitlines(), ['boot', 'boot'])
            browser.close()
            self.assertIsNotNone(browser.child.poll())
            with self.assertRaisesRegex(RuntimeError, 'stopping'):
                browser.allocate('192.168.105.8', 9090)


if __name__ == '__main__':
    unittest.main()
