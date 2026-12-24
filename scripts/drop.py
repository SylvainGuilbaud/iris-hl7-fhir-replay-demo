#!/usr/bin/env python3
"""Atomically drop an HL7 fixture (CRLF segments) into the watched inbound dir."""
import sys
from pathlib import Path

def drop(source, inbound, filename):
    target = Path(inbound) / filename
    staging = target.with_suffix(".tmp")
    lines = Path(source).read_bytes().splitlines()
    staging.write_bytes(b"\r\n".join(lines) + b"\r\n")
    staging.replace(target)

if __name__ == "__main__":
    drop(*sys.argv[1:4])
