#!/usr/bin/env python3
"""Send one HL7 v2 message over MLLP (TCP) and print the ACK frames.

The production answers with an immediate AA, then, because AckMode=Controlled, a final AA or AE once the FHIR
transaction has completed (AE when the FHIR confirmation is lost). The last ACK is the outcome.

usage: send_hl7.py FILE [HOST] [PORT]      (default localhost 2575)
"""
import socket
import sys
import time
from pathlib import Path

SB, EB, CR = b"\x0b", b"\x1c", b"\r"

def mllp_frame(text: bytes) -> bytes:
    # HL7 segments are separated by CR; accept LF/CRLF fixtures
    segments = text.replace(b"\r\n", b"\n").replace(b"\r", b"\n").strip().split(b"\n")
    return SB + CR.join(segments) + CR + EB + CR

def send(text: bytes, host="localhost", port=2575, idle=2.0):
    """Return the list of ACK messages (one string per ACK frame)."""
    with socket.create_connection((host, port), timeout=30) as s:
        s.sendall(mllp_frame(text))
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

if __name__ == "__main__":
    host = sys.argv[2] if len(sys.argv) > 2 else "localhost"
    port = int(sys.argv[3]) if len(sys.argv) > 3 else 2575
    text = Path(sys.argv[1]).read_bytes()
    for attempt in range(4):
        try:
            acks = send(text, host, port)
            break
        except (ConnectionResetError, ConnectionRefusedError):
            # the listener may be busy with a closing connection; resending is safe, the demo is idempotent
            time.sleep(2)
    else:
        sys.exit("no ACK received")
    for ack in acks:
        print(ack)
