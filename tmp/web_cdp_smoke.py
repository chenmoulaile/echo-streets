# Minimal CDP smoke: launch page, wait real seconds, capture screenshot.
# Stdlib only (hand-rolled RFC6455 client; server frames are unmasked).
import base64, json, os, socket, struct, sys, time, urllib.request

DEBUG_PORT = 9223
GAME_URL = "http://127.0.0.1:8137/index.html"
OUT = r"D:\mygame\tmp\shots\web\web_title_cdp.png"
WAIT_S = 45.0

def http_json(path):
    with urllib.request.urlopen("http://127.0.0.1:%d%s" % (DEBUG_PORT, path), timeout=10) as r:
        return json.loads(r.read().decode("utf-8"))

class WS:
    def __init__(self, url):
        assert url.startswith("ws://")
        rest = url[5:]
        host, path = rest.split("/", 1)
        self.sock = socket.create_connection((host.split(":")[0], int(host.split(":")[1]) if ":" in host else 80), timeout=20)
        self.sock.settimeout(30)
        key = base64.b64encode(os.urandom(16)).decode()
        req = ("GET /%s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
               "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (path, host, key))
        self.sock.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.sock.recv(4096)
        assert b"101" in buf.split(b"\r\n")[0], buf[:200]

    def send(self, obj):
        data = json.dumps(obj).encode("utf-8")
        header = bytearray([0x81])
        n = len(data)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header += struct.pack(">H", n)
        else:
            header.append(0x80 | 127)
            header += struct.pack(">Q", n)
        mask = os.urandom(4)
        header += mask
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.sock.sendall(bytes(header) + masked)

    def recv_msg(self):
        # returns (opcode, payload); handles fragmentation
        fin, opcode = 0, 0
        payload = b""
        while True:
            hdr = self._read_exact(2)
            fin = hdr[0] & 0x80
            opcode = hdr[0] & 0x0F
            ln = hdr[1] & 0x7F
            if ln == 126:
                ln = struct.unpack(">H", self._read_exact(2))[0]
            elif ln == 127:
                ln = struct.unpack(">Q", self._read_exact(8))[0]
            chunk = self._read_exact(ln) if ln else b""
            if opcode == 9:  # ping -> pong
                self._send_raw(0x8A, chunk)
                continue
            if opcode == 8:
                raise ConnectionError("closed by server")
            payload += chunk
            if fin:
                return opcode, payload

    def _send_raw(self, opcode, data):
        header = bytearray([opcode])
        n = len(data)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header += struct.pack(">H", n)
        else:
            header.append(0x80 | 127)
            header += struct.pack(">Q", n)
        mask = os.urandom(4)
        header += mask
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.sock.sendall(bytes(header) + masked)

    def _read_exact(self, n):
        buf = b""
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("socket closed")
            buf += chunk
        return buf

def main():
    targets = http_json("/json")
    page = [t for t in targets if t.get("type") == "page"]
    if not page:
        print("SMOKE ERR: no page target")
        return 2
    ws_url = page[0]["webSocketDebuggerUrl"]
    ws = WS(ws_url)
    ws.send({"id": 1, "method": "Page.enable"})
    ws.send({"id": 2, "method": "Emulation.setDeviceMetricsOverride",
             "params": {"width": 960, "height": 540, "deviceScaleFactor": 1, "mobile": False}})
    ws.send({"id": 3, "method": "Page.navigate", "params": {"url": GAME_URL}})
    print("SMOKE navigating, waiting %.0f s real time" % WAIT_S)
    time.sleep(WAIT_S)
    ws.send({"id": 4, "method": "Page.captureScreenshot", "params": {"format": "png"}})
    deadline = time.time() + 60
    shot = None
    while time.time() < deadline:
        opcode, payload = ws.recv_msg()
        if opcode != 1:
            continue
        msg = json.loads(payload.decode("utf-8", "replace"))
        if msg.get("id") == 4:
            if "result" in msg and "data" in msg["result"]:
                shot = base64.b64decode(msg["result"]["data"])
            break
    if shot is None:
        print("SMOKE ERR: no screenshot")
        return 3
    with open(OUT, "wb") as f:
        f.write(shot)
    print("SMOKE OK: %s (%d bytes)" % (OUT, len(shot)))
    return 0

if __name__ == "__main__":
    sys.exit(main())
