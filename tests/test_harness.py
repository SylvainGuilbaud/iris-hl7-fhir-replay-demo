"""Offline checks for the fixtures and end-to-end assertion logic."""
import copy
import unittest

from e2e import fixture, run_scenario


def snapshot(serial, outcome, statuses, resource_status, value, version):
    obs = {
        "resourceType": "Observation", "id": "obs-1", "meta": {"versionId": version},
        "status": resource_status, "subject": {"reference": "Patient/1"},
        "valueQuantity": {"value": value, "code": "mmol/L"},
    }
    report = {
        "resourceType": "DiagnosticReport", "id": "report-1", "meta": {"versionId": version},
        "status": resource_status, "subject": {"reference": "Patient/1"},
        "result": [{"reference": "Observation/obs-1"}],
    }
    event = dict(zip(("observationStatus", "reportStatus"), statuses))
    event.update(serial=serial, outcome=outcome)
    return {"event": event, "observations": [obs], "reports": [report]}


class Stub:
    """Supply observations of the repository to exercise the verifier."""
    def __init__(self):
        self.submissions = []
        self.armed = False
        self.results = [
            snapshot(1, "confirmation-discarded", ("201 Created", "201 Created"), "final", 4.2, "1"),
            snapshot(2, "confirmed", ("200 OK", "200 OK"), "final", 4.2, "1"),
            snapshot(3, "confirmed", ("200 OK", "200 OK"), "corrected", 4.6, "2"),
            snapshot(4, "confirmed", ("200 OK", "200 OK"), "corrected", 4.6, "2"),
            snapshot(5, "already-corrected", ("", ""), "corrected", 4.6, "2"),
        ]

    def snapshot(self):
        return {"observations": [], "reports": [], "event": {}}

    def arm(self):
        self.armed = True

    def submit(self, name, sequence):
        assert self.armed
        self.submissions.append((name, sequence))

    def event(self, previous_serial):
        return self.results[previous_serial]


class HarnessTests(unittest.TestCase):
    def test_fixture_field_positions_and_identity(self):
        previous = None
        for name, value, status, message_id in [
            ("original", b"4.2", b"F", b"MSG-001"),
            ("corrected", b"4.6", b"C", b"MSG-002"),
        ]:
            parts = [line.split(b"|") for line in fixture(name, "F123").split(b"\r\n") if line]
            msh, pid, obr, obx = parts
            self.assertListEqual([row[0] for row in parts], [b"MSH", b"PID", b"OBR", b"OBX"])
            self.assertEqual(msh[8], b"ORU^R01^ORU_R01")
            self.assertEqual(msh[9], message_id)
            self.assertEqual(pid[3].split(b"^")[0], b"P1001")
            self.assertEqual(obr[3], b"F123^LIS")
            self.assertEqual(obr[25], status)
            self.assertEqual(obx[5], value)
            self.assertEqual(obx[11], status)
            identity = (pid[3], obr[3], obx[3], obx[4])
            if previous:
                self.assertEqual(identity, previous)
            previous = identity

    def test_verifier_accepts_expected_results(self):
        stub = Stub()
        run_scenario(stub, lambda demo, serial: demo.event(serial))
        self.assertEqual([name for name, _ in stub.submissions],
                         ["original", "original", "corrected", "original", "corrected"])

    def test_verifier_rejects_duplicate_replay(self):
        stub = Stub()
        stub.results[1]["observations"].append(copy.deepcopy(stub.results[1]["observations"][0]))
        with self.assertRaisesRegex(AssertionError, "exactly one"):
            run_scenario(stub, lambda demo, serial: demo.event(serial))

    def test_verifier_rejects_new_version_from_replay(self):
        stub = Stub()
        stub.results[1]["reports"][0]["meta"]["versionId"] = "2"
        with self.assertRaisesRegex(AssertionError, "replay changed"):
            run_scenario(stub, lambda demo, serial: demo.event(serial))

    def test_verifier_rejects_partial_correction(self):
        stub = Stub()
        stub.results[2]["reports"][0]["meta"]["versionId"] = "1"
        with self.assertRaisesRegex(AssertionError, "both resource versions"):
            run_scenario(stub, lambda demo, serial: demo.event(serial))
