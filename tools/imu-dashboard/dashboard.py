#!/usr/bin/env python3
"""Live IMU view and tuning for the robot, at http://localhost:8000.

Join the robot's CDTP-Robot Wi-Fi, then run: python3 dashboard.py
For a phone on the same Wi-Fi: python3 dashboard.py --lan, then open the printed address on the phone.
Stdlib only. The robot streams IMU data at 50 Hz to whoever last sent it a command (UDP 4211); this script
keeps that alive, relays packets to the browser over Server-Sent Events and forwards commands from the page.
Every packet and command is appended to ~/cdtp-logs/robot-YYYYMMDD.jsonl (one JSON object per line, "pc_t" = PC time).
--join puts this PC back on CDTP-Robot whenever the robot goes quiet (it falls back to other networks on its own).
"""
import argparse
import json
import queue
import subprocess
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROBOT = ("192.168.4.1", 4211)
LISTEN_PORT = 4210            # also receives the robot's 5 Hz broadcast telemetry
KEEPALIVE_S = 1.0
MAX_CMD_LEN = 90              # robot reads 95 bytes per datagram
PAGE = Path(__file__).parent / "index.html"   # re-read per request so page edits need no restart

LOG_DIR = Path.home() / "cdtp-logs"   # not under /mnt/localdisk: the ntfs3 driver there has crashed on heavy writes
JOIN_AFTER_S = 8.0                    # robot silent this long -> try nmcli con up

clients: list[queue.Queue] = []
clients_lock = threading.Lock()


def publish(msg: str) -> None:
    with clients_lock:
        for q in clients:
            if q.qsize() < 500:           # a stalled tab drops data instead of growing memory
                q.put(msg)


log_lock = threading.Lock()
last_rx = 0.0


def log(obj: dict) -> None:
    now = time.time()
    line = json.dumps({"pc_t": round(now, 3), **obj}) + "\n"
    path = LOG_DIR / time.strftime("robot-%Y%m%d.jsonl", time.localtime(now))
    with log_lock, open(path, "a") as f:   # reopen per line: survives rotation, ~50 lines/s is cheap
        f.write(line)


def udp_rx(sock: socket.socket) -> None:
    global last_rx
    while True:
        data, addr = sock.recvfrom(2048)
        last_rx = time.time()
        text = data.decode("utf-8", "replace")
        try:
            obj = json.loads(text)
            publish(text)
        except ValueError:                # console reply text
            obj = {"reply": text}
            publish(json.dumps(obj))
        log(obj if isinstance(obj, dict) else {"data": obj})


def auto_join() -> None:
    while True:
        time.sleep(2)
        if time.time() - last_rx < JOIN_AFTER_S:
            continue
        try:
            r = subprocess.run(["nmcli", "--wait", "10", "con", "up", "CDTP-Robot"], capture_output=True, timeout=15)
            if r.returncode == 0:
                log({"event": "joined CDTP-Robot"})
        except (OSError, subprocess.TimeoutExpired):
            pass                          # robot off or out of range: try again


def keepalive(sock: socket.socket) -> None:
    while True:
        try:
            sock.sendto(b"hi", ROBOT)
        except OSError:                   # not on the robot's Wi-Fi yet
            pass
        time.sleep(KEEPALIVE_S)


class Handler(BaseHTTPRequestHandler):
    sock: socket.socket

    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path == "/":
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(PAGE.read_bytes())
        elif self.path == "/events":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()
            q: queue.Queue = queue.Queue()
            with clients_lock:
                clients.append(q)
            try:
                while True:
                    try:
                        msg = q.get(timeout=2)
                        self.wfile.write(f"data: {msg}\n\n".encode())
                    except queue.Empty:
                        self.wfile.write(b": ping\n\n")
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass
            finally:
                with clients_lock:
                    clients.remove(q)
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path != "/cmd":
            return self.send_error(404)
        if self.headers.get("X-Dashboard") != "1":   # other sites can't set it without a CORS preflight we never answer
            return self.send_error(403)
        n = int(self.headers.get("Content-Length", 0))
        cmd = self.rfile.read(min(n, 1024)).decode("utf-8", "replace").strip()
        if not cmd or len(cmd) > MAX_CMD_LEN or not cmd.isprintable():
            return self.send_error(400, "bad command")
        log({"cmd": cmd})
        try:
            self.sock.sendto(cmd.encode(), ROBOT)
        except OSError as e:
            return self.send_error(503, f"robot unreachable: {e}")
        self.send_response(204)
        self.end_headers()


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--port", type=int, default=8000)
    ap.add_argument("--lan", action="store_true",
                    help="also serve on the robot Wi-Fi (for a phone); anyone on that Wi-Fi can then drive the motors")
    ap.add_argument("--join", action="store_true", help="keep this PC on the CDTP-Robot Wi-Fi (nmcli)")
    args = ap.parse_args()
    LOG_DIR.mkdir(exist_ok=True)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    sock.bind(("0.0.0.0", LISTEN_PORT))
    Handler.sock = sock
    threading.Thread(target=udp_rx, args=(sock,), daemon=True).start()
    threading.Thread(target=keepalive, args=(sock,), daemon=True).start()
    if args.join:
        threading.Thread(target=auto_join, daemon=True).start()
    # Localhost by default: the page can drive motors. --lan adds nothing the robot's own UDP port doesn't already
    # allow to someone on its (WPA2) Wi-Fi.
    srv = ThreadingHTTPServer(("0.0.0.0" if args.lan else "127.0.0.1", args.port), Handler)
    srv.daemon_threads = True
    print(f"dashboard: http://localhost:{args.port}  (robot {ROBOT[0]}:{ROBOT[1]})  log: {LOG_DIR}")
    if args.lan:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            probe.connect(ROBOT)          # no packet sent; picks the interface that reaches the robot
            print(f"phone:     http://{probe.getsockname()[0]}:{args.port}")
        except OSError:
            print("phone:     not on the robot Wi-Fi yet; use this PC's 192.168.4.x address")
        finally:
            probe.close()
    srv.serve_forever()


if __name__ == "__main__":
    main()
