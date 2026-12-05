# Headless Edge + CDP scripted play harness for the Web build.
# Stdlib only (hand-rolled RFC6455 client; server frames are unmasked).
#
#   python tmp/web_play.py tmp/steps/xxx.json
#
# Steps (JSON array):
#   {"op":"wait","s":2.0}
#   {"op":"shot","name":"title"}
#   {"op":"key","key":"KeyW","hold":0.4}
#   {"op":"keydown","key":"KeyW"} / {"op":"keyup","key":"KeyW"}
#   {"op":"mouse","x":480,"y":270}
#   {"op":"mousedown","button":"left"} / {"op":"mouseup","button":"left"}
#   {"op":"click","x":480,"y":270}
#   {"op":"eval","js":"return 1"}
#   {"op":"mark","text":"..."}   -> writes a marker into console.log
import base64, json, os, socket, struct, subprocess, sys, time, urllib.request

DEBUG_PORT = 9231
GAME_URL = "http://127.0.0.1:8137/index.html"
OUT_DIR = r"D:\mygame\tmp\shots\webplay"
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
VIEW_W, VIEW_H = 960, 540

KEYS = {
    "KeyW": ("w", 87), "KeyA": ("a", 65), "KeyS": ("s", 83), "KeyD": ("d", 68),
    "KeyE": ("e", 69), "KeyR": ("r", 82), "KeyO": ("o", 79), "KeyV": ("v", 86),
    "KeyC": ("c", 67), "KeyQ": ("q", 81), "KeyF": ("f", 70), "KeyT": ("t", 84),
    "Digit1": ("1", 49), "Digit2": ("2", 50), "Digit3": ("3", 51),
    "Space": (" ", 32), "Escape": ("Escape", 27), "Enter": ("Enter", 13),
    "ShiftLeft": ("Shift", 16), "ControlLeft": ("Control", 17), "Tab": ("Tab", 9),
    "ArrowUp": ("ArrowUp", 38), "ArrowDown": ("ArrowDown", 40),
    "ArrowLeft": ("ArrowLeft", 37), "ArrowRight": ("ArrowRight", 39),
}


def http_json(path):
    with urllib.request.urlopen("http://127.0.0.1:%d%s" % (DEBUG_PORT, path), timeout=10) as r:
        return json.loads(r.read().decode("utf-8"))


class WS:
    def __init__(self, url):
        assert url.startswith("ws://")
        rest = url[5:]
        host, path = rest.split("/", 1)
        h, _, p = host.partition(":")
        self.sock = socket.create_connection((h, int(p) if p else 80), timeout=20)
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
            if opcode == 9:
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


class Session:
    def __init__(self, ws, log_path):
        self.ws = ws
        self.next_id = 1
        self.log = open(log_path, "a", encoding="utf-8")
        self.events = []

    def call(self, method, params=None, timeout=60.0):
        mid = self.next_id
        self.next_id += 1
        self.ws.send({"id": mid, "method": method, "params": params or {}})
        deadline = time.time() + timeout
        while time.time() < deadline:
            opcode, payload = self.ws.recv_msg()
            if opcode != 1:
                continue
            msg = json.loads(payload.decode("utf-8", "replace"))
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError("%s: %s" % (method, msg["error"]))
                return msg.get("result", {})
            self._event(msg)
        raise TimeoutError(method)

    def _event(self, msg):
        m = msg.get("method")
        if m == "Runtime.consoleAPICalled":
            p = msg.get("params", {})
            args = [a.get("value", a.get("description", "")) for a in p.get("args", [])]
            line = "[console.%s] %s" % (p.get("type", "log"), " ".join(str(a) for a in args))
            self.log.write(line + "\n")
            self.log.flush()
        elif m == "Runtime.exceptionThrown":
            p = msg.get("params", {}).get("exceptionDetails", {})
            line = "[exception] %s" % (p.get("text", "") + " " + str(p.get("exception", {}).get("description", "")))
            self.log.write(line + "\n")
            self.log.flush()
        elif m == "Log.entryAdded":
            p = msg.get("params", {}).get("entry", {})
            self.log.write("[log.%s] %s\n" % (p.get("level", "info"), p.get("text", "")))
            self.log.flush()

    def drain(self, seconds):
        end = time.time() + seconds
        while time.time() < end:
            self.ws.sock.settimeout(max(0.05, end - time.time()))
            try:
                opcode, payload = self.ws.recv_msg()
            except (socket.timeout, TimeoutError):
                break
            except ConnectionError:
                break
            if opcode != 1:
                continue
            try:
                self._event(json.loads(payload.decode("utf-8", "replace")))
            except Exception:
                pass
        self.ws.sock.settimeout(30)

    # ── input ────────────────────────────────────────────────
    def key_down(self, code):
        key, vk = KEYS.get(code, (code, 0))
        self.call("Input.dispatchKeyEvent", {
            "type": "rawKeyDown", "key": key, "code": code,
            "windowsVirtualKeyCode": vk, "nativeVirtualKeyCode": vk,
        })

    def key_up(self, code):
        key, vk = KEYS.get(code, (code, 0))
        self.call("Input.dispatchKeyEvent", {
            "type": "keyUp", "key": key, "code": code,
            "windowsVirtualKeyCode": vk, "nativeVirtualKeyCode": vk,
        })

    def mouse_move(self, x, y, buttons=0):
        self.call("Input.dispatchMouseEvent", {
            "type": "mouseMoved", "x": x, "y": y, "button": "none", "buttons": buttons,
        })

    def mouse_button(self, kind, x, y, button="left", buttons=1):
        self.call("Input.dispatchMouseEvent", {
            "type": kind, "x": x, "y": y, "button": button,
            "buttons": buttons if kind != "mouseReleased" else 0, "clickCount": 1,
        })


def launch_edge():
    profile = os.path.join(os.environ.get("TEMP", "."), "echo_cdp_profile_%d" % DEBUG_PORT)
    args = [
        EDGE, "--headless=new", "--remote-debugging-port=%d" % DEBUG_PORT,
        "--user-data-dir=%s" % profile, "--no-first-run", "--no-default-browser-check",
        "--disable-gpu-sandbox", "--use-angle=swiftshader", "--enable-unsafe-swiftshader",
        "--autoplay-policy=no-user-gesture-required", "--mute-audio",
        "--window-size=%d,%d" % (VIEW_W, VIEW_H), "about:blank",
    ]
    return subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def wait_for_cdp(timeout=40.0):
    end = time.time() + timeout
    while time.time() < end:
        try:
            return http_json("/json")
        except Exception:
            time.sleep(0.5)
    raise RuntimeError("CDP did not come up")


def run(steps, out_dir, url):
    os.makedirs(out_dir, exist_ok=True)
    log_path = os.path.join(out_dir, "console.log")
    open(log_path, "w", encoding="utf-8").close()
    proc = launch_edge()
    try:
        targets = wait_for_cdp()
        page = [t for t in targets if t.get("type") == "page"]
        ws = WS(page[0]["webSocketDebuggerUrl"])
        s = Session(ws, log_path)
        s.call("Page.enable")
        s.call("Runtime.enable")
        s.call("Log.enable")
        s.call("Emulation.setDeviceMetricsOverride", {
            "width": VIEW_W, "height": VIEW_H, "deviceScaleFactor": 1, "mobile": False})
        s.call("Page.navigate", {"url": url})
        for step in steps:
            op = step.get("op")
            if op == "wait":
                s.drain(float(step.get("s", 1.0)))
            elif op == "shot":
                res = s.call("Page.captureScreenshot", {"format": "png"})
                data = base64.b64decode(res["data"])
                path = os.path.join(out_dir, step.get("name", "shot") + ".png")
                with open(path, "wb") as f:
                    f.write(data)
                print("SHOT %s (%d bytes)" % (path, len(data)))
            elif op == "key":
                code = step["key"]
                s.key_down(code)
                s.drain(float(step.get("hold", 0.1)))
                s.key_up(code)
            elif op == "keydown":
                s.key_down(step["key"])
            elif op == "keyup":
                s.key_up(step["key"])
            elif op == "mouse":
                s.mouse_move(float(step["x"]), float(step["y"]))
            elif op == "mousedown":
                s.mouse_button("mousePressed", float(step.get("x", VIEW_W / 2)),
                               float(step.get("y", VIEW_H / 2)), step.get("button", "left"))
            elif op == "mouseup":
                s.mouse_button("mouseReleased", float(step.get("x", VIEW_W / 2)),
                               float(step.get("y", VIEW_H / 2)), step.get("button", "left"))
            elif op == "click":
                x, y = float(step["x"]), float(step["y"])
                s.mouse_move(x, y)
                s.mouse_button("mousePressed", x, y, step.get("button", "left"))
                s.drain(0.05)
                s.mouse_button("mouseReleased", x, y, step.get("button", "left"))
            elif op == "eval":
                res = s.call("Runtime.evaluate", {
                    "expression": step["js"], "returnByValue": True, "awaitPromise": True})
                print("EVAL %s" % json.dumps(res.get("result", {}).get("value", res), ensure_ascii=False))
            elif op == "echo":
                payload = json.dumps(step["cmd"], ensure_ascii=False)
                res = s.call("Runtime.evaluate", {
                    "expression": "window.echo_cmd && window.echo_cmd(%s)" % json.dumps(payload),
                    "returnByValue": True})
                print("ECHO %s -> %s" % (payload, json.dumps(res.get("result", {}).get("value", None))))
            elif op == "state":
                res = s.call("Runtime.evaluate", {
                    "expression": "window.__echo || null", "returnByValue": True})
                print("STATE %s" % json.dumps(res.get("result", {}).get("value", None), ensure_ascii=False))
            elif op == "mark":
                s.log.write("=== MARK %s ===\n" % step.get("text", ""))
                s.log.flush()
            else:
                print("UNKNOWN OP %s" % op)
        s.drain(0.3)
    finally:
        try:
            proc.terminate()
        except Exception:
            pass
    print("CONSOLE %s" % log_path)
    return 0


if __name__ == "__main__":
    steps_path = sys.argv[1] if len(sys.argv) > 1 else None
    if not steps_path:
        print("usage: web_play.py steps.json [out_dir] [url]")
        sys.exit(2)
    with open(steps_path, "r", encoding="utf-8") as f:
        steps = json.load(f)
    out = sys.argv[2] if len(sys.argv) > 2 else OUT_DIR
    url = sys.argv[3] if len(sys.argv) > 3 else GAME_URL
    sys.exit(run(steps, out, url))
