"""A loopback-only, latest-frame MJPEG feed for one Agora browser."""
import base64
import fcntl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading

MAX_ENCODED = 2 * 1024 * 1024


class Viewer:
    def __init__(self, log):
        self.condition = threading.Condition()
        self.frame = None
        self.closed = False
        path = '/' + log.stem
        viewer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_GET(self):
                if self.headers.get('Host') != self.server.server_name_port:
                    self.send_error(404)
                    return
                if self.path.partition('?')[0] == path + '/frame.jpg':
                    with viewer.condition:
                        frame = viewer.frame
                    if frame is None:
                        self.send_error(503)
                        return
                    self.send_response(200)
                    self.send_header('Cache-Control', 'no-store')
                    self.send_header('Content-Type', 'image/jpeg')
                    self.send_header('Content-Length', str(len(frame)))
                    self.end_headers()
                    self.wfile.write(frame)
                    return
                if self.path != path:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header('Cache-Control', 'no-store')
                self.send_header('Content-Type', 'multipart/x-mixed-replace; boundary=frame')
                self.end_headers()
                self.connection.settimeout(5)
                previous = None
                try:
                    while True:
                        with viewer.condition:
                            viewer.condition.wait_for(lambda: viewer.closed or viewer.frame is not previous)
                            if viewer.closed:
                                break
                            previous = viewer.frame
                        self.wfile.write(b'--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ' +
                                         str(len(previous)).encode() + b'\r\n\r\n' + previous + b'\r\n')
                    ended = (b'<svg xmlns="http://www.w3.org/2000/svg" width="420" height="80">'
                             b'<text x="50%" y="50%" text-anchor="middle" fill="white" '
                             b'font-family="system-ui">Browser session ended</text></svg>')
                    self.wfile.write(b'--frame\r\nContent-Type: image/svg+xml\r\nContent-Length: ' +
                                     str(len(ended)).encode() + b'\r\n\r\n' + ended + b'\r\n--frame--\r\n')
                except OSError:
                    pass

        self.server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        self.server.server_name_port = '127.0.0.1:' + str(self.server.server_port)
        self.url = source = 'http://' + self.server.server_name_port + path
        # Stable file URL for C12 session restore. Only the host writes HTML.
        self.page = log.with_suffix('.html')
        staged = self.page.with_suffix('.tmp')
        staged.write_text(f"""<!doctype html><meta charset=utf-8><title>Participant browser</title>
<meta name=referrer content=no-referrer>
<style>
:root{{color-scheme:dark}}
body{{margin:0;height:100vh;display:flex;flex-direction:column;background:#151515;color:white;font:16px system-ui}}
header{{padding:4px 8px;text-align:right;font-size:13px}}
select{{font:inherit}}
#display{{flex:1;min-height:0;overflow:auto;display:flex}}
#display>*{{flex:none;margin:auto}}
#display img{{display:block;max-width:100%;max-height:100%}}
#display.actual img{{max-width:none;max-height:none}}
</style>
<header><label>Zoom <select id="zoom"><option value="fit">Fit to pane</option><option value="actual">100%</option></select></label></header>
<main id="display" tabindex="0" aria-label="Browser preview"><span>Waiting for the participant’s browser</span></main>
<script>
const display = document.getElementById('display');
const zoom = document.getElementById('zoom');
zoom.onchange = () => display.classList.toggle('actual', zoom.value === 'actual');
function refresh() {{
  const image = new Image();
  image.onload = () => {{
    image.alt = 'Live browser frame';
    display.replaceChildren(image);
    setTimeout(refresh, 250);
  }};
  image.onerror = () => setTimeout(refresh, 750);
  image.src = '{source}/frame.jpg?' + Date.now();
}}
refresh();
</script>""")
        # Publish the lease only after taking the POSIX lock. Process death
        # releases it even if the launcher never gets to record an exit.
        lease_path = log.with_suffix('.viewer-lease')
        pending = log.with_suffix('.lease-tmp')
        self.lease = pending.open('xb')
        fcntl.lockf(self.lease, fcntl.LOCK_EX)
        pending.replace(lease_path)
        staged.replace(self.page)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def publish(self, encoded):
        if len(encoded) > MAX_ENCODED:
            raise ValueError('oversized frame')
        frame = base64.b64decode(encoded, validate=True)
        if not frame.startswith(b'\xff\xd8\xff') or not frame.endswith(b'\xff\xd9'):
            raise ValueError('invalid JPEG frame')
        with self.condition:
            self.frame = frame
            self.condition.notify_all()

    def close(self):
        with self.condition:
            if self.closed:
                return
            self.closed = True
            self.condition.notify_all()
        staged = self.page.with_suffix('.tmp')
        try:
            staged.write_text('<!doctype html><meta charset=utf-8><title>Participant browser</title>'
                              '<body style="background:#151515;color:white;font:16px system-ui;'
                              'display:grid;place-items:center;height:95vh">Browser session ended</body>')
            staged.replace(self.page)
        except FileNotFoundError:
            pass  # The operator can tear down the market while a guest is exiting.
        self.lease.close()
        self.server.shutdown()
        self.server.server_close()
