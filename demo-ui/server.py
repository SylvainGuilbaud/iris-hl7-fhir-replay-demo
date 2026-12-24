"""Tiny backend for the demo UI: serves the built React app and relays HL7 messages to IRIS over MLLP.

POST /demo/api/send  {"hl7": "<message>"}  ->  {"acks": [...], "status": "AA|AE|..."}
"""
import json
import mimetypes
import os
import base64
import socket
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

IRIS_HOST = os.environ.get("IRIS_HOST", "iris")
IRIS_PORT = int(os.environ.get("IRIS_MLLP_PORT", "2575"))
IRIS_WEB = os.environ.get("IRIS_WEB", "http://webgateway")
FHIR_AUTH = base64.b64encode(
    f'{os.environ.get("FHIR_USER", "fhirdemo")}:{os.environ.get("FHIR_PASSWORD", "fhirdemo-pw")}'.encode()
).decode()
DIST = Path(__file__).parent / "dist"
SB, EB, CR = b"\x0b", b"\x1c", b"\r"


def send_mllp(text: str, idle: float = 2.0):
    segments = text.replace("\r\n", "\n").replace("\r", "\n").strip().split("\n")
    frame = SB + CR.join(s.encode() for s in segments) + CR + EB + CR
    with socket.create_connection((IRIS_HOST, IRIS_PORT), timeout=30) as s:
        s.sendall(frame)
        s.settimeout(idle)
        buf = b""
        try:
            while True:
                chunk = s.recv(4096)
                if not chunk:
                    break
                buf += chunk
        except socket.timeout:
            pass
    frames = [f for f in buf.split(EB + CR) if f.strip(SB + CR)]
    return [f.strip(SB + CR).replace(CR, b"\n").decode(errors="replace") for f in frames]


def last_session():
    """Visual Trace session id of the latest message received by LabTcpIn (via the Demo.FHIR.API REST app)."""
    try:
        req = urllib.request.Request(f"{IRIS_WEB}/api/demo/last-session", headers={"Authorization": f"Basic {FHIR_AUTH}"})
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.load(r).get("sessionId")
    except Exception:
        return None


def ack_code(ack: str):
    for line in ack.split("\n"):
        if line.startswith("MSA|"):
            return line.split("|")[1]
    return None


class Handler(BaseHTTPRequestHandler):
    def _json(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path.rstrip("/") != "/demo/api/send":
            return self._json(404, {"error": "not found"})
        try:
            payload = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            try:
                acks = send_mllp(payload["hl7"])
            except OSError:  # the single listener may still be closing the previous connection
                time.sleep(1)
                acks = send_mllp(payload["hl7"])
        except Exception as e:  # network or JSON error
            return self._json(502, {"error": str(e)})
        codes = [ack_code(a) for a in acks]
        self._json(200, {"acks": acks, "codes": codes, "status": codes[-1] if codes else None, "sessionId": last_session()})

    def do_GET(self):
        path = self.path.split("?")[0]
        rel = path[len("/demo/"):] if path.startswith("/demo/") else ""
        target = (DIST / (rel or "index.html")).resolve()
        if not str(target).startswith(str(DIST.resolve())) or not target.is_file():
            target = DIST / "index.html"
        data = target.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", mimetypes.guess_type(str(target))[0] or "application/octet-stream")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
