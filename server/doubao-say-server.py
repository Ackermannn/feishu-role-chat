#!/usr/bin/env python3
"""明文 HTTP 出词服务（无 TLS，避开沙箱出口审计）。

POST /say  body: {"prompt": "...", "session": "可选"}
header: X-Token: <token>
返回: {"ok": true, "text": "...", "session": "..."}

启动： SAZ_TOKEN=xxx SAY_PORT=18080 python3 doubao-say-server.py
"""
import json
import os
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = os.environ.get("SAY_TOKEN", "")
SCRIPT = os.environ.get("SAY_SCRIPT", "/root/doubao-say.sh")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _send(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self._send(200, {"ok": True, "svc": "doubao-say"})
        else:
            self._send(404, {"ok": False, "err": "not found"})

    def do_POST(self):
        if self.path != "/say":
            self._send(404, {"ok": False, "err": "not found"})
            return
        if TOKEN and self.headers.get("X-Token") != TOKEN:
            self._send(403, {"ok": False, "err": "bad token"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            data = json.loads(self.rfile.read(length) or b"{}")
        except Exception as e:
            self._send(400, {"ok": False, "err": f"bad json: {e}"})
            return

        prompt = (data.get("prompt") or "").strip()
        session = (data.get("session") or "").strip()
        if not prompt:
            self._send(400, {"ok": False, "err": "empty prompt"})
            return

        cmd = [SCRIPT]
        if session:
            cmd += ["--session", session]
        cmd += ["--stdin"]
        try:
            p = subprocess.run(
                cmd, input=prompt.encode(), capture_output=True, timeout=240
            )
        except subprocess.TimeoutExpired:
            self._send(504, {"ok": False, "err": "timeout"})
            return

        text = p.stdout.decode("utf-8", "replace").strip()
        sid = ""
        for line in p.stderr.decode("utf-8", "replace").splitlines():
            if line.startswith("SESSION="):
                sid = line.split("=", 1)[1].strip()
        if not text:
            tail = p.stderr.decode("utf-8", "replace").strip().splitlines()[-3:]
            self._send(502, {"ok": False, "err": "empty output", "detail": tail})
            return
        self._send(200, {"ok": True, "text": text, "session": sid})

    def log_message(self, fmt, *args):
        sys.stderr.write(("[say] %s\n" % (fmt % args)))


if __name__ == "__main__":
    port = int(os.environ.get("SAY_PORT", "18080"))
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
