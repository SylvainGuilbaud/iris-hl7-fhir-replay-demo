#!/usr/bin/env python3
"""Exercise the file adapter, production, and real IRIS FHIR repository."""
import json
import re
import secrets
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INBOX = "/tmp/fhir-demo-inbox"
MARKER = "FHIR_DEMO_JSON "


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def compose(*args):
    try:
        completed = subprocess.run(
            ["docker", "compose", *args], cwd=ROOT, text=True,
            capture_output=True, timeout=30, check=True,
        )
    except subprocess.CalledProcessError as error:
        raise RuntimeError(f"Compose command failed: {error.stderr or error.stdout}") from error
    return completed.stdout


def fixture(name, order):
    text = (ROOT / "fixtures" / f"{name}.hl7").read_text()
    require(text.count("|F0001^LIS|") == 1, "Fixture must have exactly one demo filler order")
    message = text.replace("|F0001^LIS|", f"|{order}^LIS|")
    return ("\r\n".join(message.splitlines()) + "\r\n").encode()


class Demo:
    def __init__(self, order):
        require(re.fullmatch(r"F[0-9]{1,12}", order), "Unexpected order identifier")
        self.order = order

    def command(self, method):
        command = f'do ##class(Demo.FHIR.Demo).{method}("{self.order}")'
        output = compose("exec", "-T", "iris", "/opt/demo/iris-command.sh", command)
        for line in output.splitlines():
            if line.startswith(MARKER):
                return json.loads(line[len(MARKER):])
        raise RuntimeError(f"IRIS did not return demo JSON:\n{output}")

    def snapshot(self):
        return self.command("Snapshot")

    def arm(self):
        self.command("Arm")

    def submit(self, name, sequence):
        filename = f"{self.order}-{sequence:02d}"
        stage = f"{INBOX}/{filename}.tmp"
        target = f"{INBOX}/{filename}.hl7"
        with tempfile.TemporaryDirectory() as working:
            source = Path(working) / f"{filename}.hl7"
            source.write_bytes(fixture(name, self.order))
            compose("cp", str(source), f"iris:{stage}")
            compose("exec", "-T", "iris", "mv", stage, target)


def wait_for_event(demo, previous_serial, timeout=75):
    deadline = time.monotonic() + timeout
    state = None
    while time.monotonic() < deadline:
        state = demo.snapshot()
        event = state.get("event") or {}
        if event.get("serial", 0) > previous_serial:
            return state
        time.sleep(1)
    raise TimeoutError(f"No completed delivery for {demo.order}. Last snapshot: {state}")


def check_state(state, outcome, statuses, resource_status, value):
    event = state["event"]
    require(event["outcome"] == outcome, f"Unexpected operation outcome: {event}")
    codes = tuple(str(event[key]).split(" ", 1)[0] for key in ("observationStatus", "reportStatus"))
    require(codes == statuses, f"Unexpected transaction entry statuses: {event}")

    observations = state["observations"]
    reports = state["reports"]
    require(len(observations) == len(reports) == 1, "Expected exactly one report and one observation")
    obs, report = observations[0], reports[0]
    require(obs["status"] == report["status"] == resource_status, f"Expected both resources to be {resource_status}")
    require(obs["valueQuantity"]["value"] == value, f"Expected observation value {value}")
    require(obs["valueQuantity"]["code"] == "mmol/L", "Unexpected observation unit")
    require(obs["subject"]["reference"] == report["subject"]["reference"], "Patient references diverged")
    refs = report["result"]
    expected_ref = f'Observation/{obs["id"]}'
    require(len(refs) == 1, "Expected a single observation reference")
    ref = refs[0]["reference"]
    require(ref == expected_ref or (ref.startswith(("http://", "https://")) and ref.endswith("/" + expected_ref)),
            f"Report does not reference its persisted observation: {ref}")
    identities = (obs["id"], report["id"])
    versions = (obs["meta"]["versionId"], report["meta"]["versionId"])
    require(all(identities) and all(versions), "Resource ID or version missing")
    return identities, versions, ref


def run_scenario(demo, await_event=wait_for_event):
    state = demo.snapshot()
    require(not state["observations"] and not state["reports"], "Demo identifiers already exist")
    demo.arm()
    steps = [
        ("original", "confirmation-discarded", ("201", "201"), "final", 4.2),
        ("original", "confirmed", ("200", "200"), "final", 4.2),
        ("corrected", "confirmed", ("200", "200"), "corrected", 4.6),
        ("original", "confirmed", ("200", "200"), "corrected", 4.6),
        ("corrected", "already-corrected", ("", ""), "corrected", 4.6),
    ]
    baseline = previous = None
    serial = 0
    for sequence, (name, outcome, statuses, resource_status, value) in enumerate(steps, 1):
        demo.submit(name, sequence)
        state = await_event(demo, serial)
        serial = state["event"]["serial"]
        result = check_state(state, outcome, statuses, resource_status, value)
        if baseline is None:
            baseline = result
        else:
            require((result[0], result[2]) == (baseline[0], baseline[2]), "Resource IDs or report link changed")
            if sequence == 3:
                require(all(new != old for new, old in zip(result[1], previous[1])),
                        "Correction did not advance both resource versions")
            else:
                require(result == previous, "A replay changed resource IDs, versions, or link")
        previous = result
        print(f"PASS {sequence}. {name} → {outcome}, value {value}, versions {result[1]}", flush=True)


if __name__ == "__main__":
    try:
        order = f"F{secrets.randbelow(10**12):012d}"
        print(f"Demo filler order: {order}", flush=True)
        version = compose("exec", "-T", "iris", "/opt/demo/iris-command.sh", "write !,$ZVERSION,!")
        print(version.strip(), flush=True)
        run_scenario(Demo(order))
    except (AssertionError, OSError, RuntimeError, TimeoutError, subprocess.TimeoutExpired) as error:
        raise SystemExit(f"FAIL: {error}") from error
