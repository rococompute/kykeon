"""Loopback CDP access over authenticated, browser-initiated TCP connections."""
import base64
import hmac
from http.client import HTTPException, HTTPResponse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import queue
import secrets
import select
import socketserver
import threading


class Relay:
    def __init__(self, gateway):
        self.token = secrets.token_hex(32)
        self.available = queue.Queue(maxsize=2)
        self.closed = threading.Event()
        relay = self

        class ReturnChannel(socketserver.BaseRequestHandler):
            def handle(self):
                self.request.settimeout(5)
                with self.request.makefile('rb') as reader:
                    if not hmac.compare_digest(reader.readline(66), (relay.token + '\n').encode()):
                        return
                self.request.settimeout(None)
                # The server owns this socket until the local request finishes.
                done = threading.Event()
                try:
                    relay.available.put_nowait((self.request, done))
                except queue.Full:
                    return
                while not relay.closed.is_set() and not done.wait(0.25):
                    pass

        class Local(BaseHTTPRequestHandler):
            rbufsize = 0

            def log_message(self, *_):
                pass

            def do_PUT(self):
                self.do_GET()

            def do_GET(self):
                authority = relay.url.removeprefix('http://')
                origin = self.headers.get('Origin')
                if (self.headers.get_all('Host') != [authority] or
                    origin not in (None, 'devtools://devtools', relay.url) or
                    self.headers.get('Sec-Fetch-Site') == 'cross-site'):
                    self.send_error(403)
                    return
                path = self.path.partition('?')[0]
                upgrade = self.headers.get('Upgrade', '').lower() == 'websocket'
                if self.command == 'PUT':
                    allowed = path == '/json/new' and not upgrade
                elif upgrade:
                    try:
                        key = base64.b64decode(self.headers.get('Sec-WebSocket-Key', ''), validate=True)
                    except ValueError:
                        key = b''
                    allowed = path.startswith(('/devtools/page/', '/devtools/browser/')) and len(key) == 16
                else:
                    allowed = path in ('/json', '/json/', '/json/list', '/json/version', '/json/protocol')
                if not allowed:
                    self.send_error(404)
                    return
                try:
                    upstream, done = relay.available.get(timeout=5)
                except queue.Empty:
                    self.send_error(503)
                    return
                try:
                    headers = [f'{self.command} {self.path} HTTP/1.1', f'Host: {authority}']
                    if upgrade:
                        headers.extend(('Connection: Upgrade', 'Upgrade: websocket',
                                        'Sec-WebSocket-Version: 13',
                                        'Sec-WebSocket-Key: ' + self.headers['Sec-WebSocket-Key']))
                    else:
                        headers.append('Connection: close')
                    upstream.sendall(b'\x01' + ('\r\n'.join(headers) + '\r\n\r\n').encode())
                    upstream.settimeout(10)
                    if upgrade:
                        self.connection.settimeout(10)
                        # Forward the handshake and subsequent frames unchanged.
                        while not relay.closed.is_set():
                            for source in select.select([self.connection, upstream], [], [], 0.5)[0]:
                                data = source.recv(65536)
                                if not data:
                                    return
                                (upstream if source is self.connection else self.connection).sendall(data)
                    else:
                        with HTTPResponse(upstream) as response:
                            response.begin()
                            body = response.read(8 * 1024 * 1024 + 1)
                            if len(body) > 8 * 1024 * 1024:
                                self.send_error(502)
                                return
                            self.send_response(response.status)
                            self.send_header('Content-Type', 'application/json')
                            self.send_header('Content-Length', str(len(body)))
                            self.end_headers()
                            self.wfile.write(body)
                except (HTTPException, OSError, ValueError):
                    self.close_connection = True
                finally:
                    done.set()

        self.back = socketserver.ThreadingTCPServer((gateway, 0), ReturnChannel)
        try:
            self.front = ThreadingHTTPServer(('127.0.0.1', 0), Local)
        except BaseException:
            self.back.server_close()
            raise
        self.endpoint = f'{gateway}:{self.back.server_address[1]}'
        self.url = f'http://127.0.0.1:{self.front.server_port}'
        for server in (self.back, self.front):
            server.daemon_threads = True
            threading.Thread(target=server.serve_forever, daemon=True).start()

    def close(self):
        self.closed.set()
        for server in (self.front, self.back):
            server.shutdown()
            server.server_close()
