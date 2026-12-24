# HL7 v2 → FHIR R4 replay & correction demo (IRIS for Health Community)

Companion code for [FHIR_Replay_and_Correction_with_IRIS_for_Health(1).md](FHIR_Replay_and_Correction_with_IRIS_for_Health(1).md).
A lab sends a final potassium result (4.2), the confirmation is lost, the lab replays it, then sends a correction (4.6).
The replay must not create duplicates; the correction must update the same Observation and DiagnosticReport atomically.

Repository: <https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo>

## Layout

| Path | Purpose |
| --- | --- |
| [docker-compose.yml](docker-compose.yml) | IRIS for Health Community container (override image with `IRIS_IMAGE`) |
| [src/Demo/FHIR/LabPublisher.cls](src/Demo/FHIR/LabPublisher.cls) | Business operation: HL7 → FHIR transaction (conditional create / `If-Match` update) |
| [src/Demo/FHIR/Setup.cls](src/Demo/FHIR/Setup.cls) | Creates the `DEMO` namespace, FHIR R4 endpoint, patient and production |
| [fixtures/original.hl7](fixtures/original.hl7), [fixtures/corrected.hl7](fixtures/corrected.hl7) | The two HL7 messages |
| `inbound/` | Mounted at `/inbound` in the container; the file service watches it |

## Run it

Built on IRIS for Health Community Edition (the interoperability engine behind InterSystems Health Connect), for demonstration only.

```bash
docker compose up -d     # starts IRIS; merge.cpf stops the _SYSTEM/SuperUser default passwords from expiring
# wait ~1 minute for IRIS to start, then:
scripts/setup.sh         # DEMO namespace, FHIR R4 server, demo user, patient, production
scripts/run_demo.sh      # lost reply -> replay -> correction -> replay of both
scripts/show.sh          # print current Observation / DiagnosticReport at any time
```

Security: the FHIR endpoint uses password auth with a dedicated least-privilege user `fhirdemo` (password `fhirdemo-pw`), created by `Demo.FHIR.Setup`; `LabPublisher` has `FHIRUser`/`FHIRPassword` settings. Change them for anything beyond a local demo.

Expected output of `run_demo.sh`: same logical ids throughout; version 1 / `final` / 4.2 after steps 1-2, version 2 / `corrected` / 4.6 after step 3, unchanged after step 4.

Drop a file manually with `python3 scripts/drop.py fixtures/original.hl7 inbound 01-original.hl7`.

## Links (container on localhost)

| What | URL |
| --- | --- |
| Management Portal | <http://localhost:52773/csp/sys/UtilHome.csp> |
| Production configuration (`DEMO`) | <http://localhost:52773/csp/healthshare/demo/EnsPortal.ProductionConfig.zen?$NAMESPACE=DEMO> |
| Message viewer / Visual Trace | <http://localhost:52773/csp/healthshare/demo/EnsPortal.MessageViewer.zen?$NAMESPACE=DEMO> |
| Event log | <http://localhost:52773/csp/healthshare/demo/EnsPortal.EventLog.zen?$NAMESPACE=DEMO> |
| FHIR capability statement | <http://localhost:52773/fhir/r4/metadata> |
| Observations | <http://localhost:52773/fhir/r4/Observation> |
| DiagnosticReports | <http://localhost:52773/fhir/r4/DiagnosticReport> |

Portal login: `_SYSTEM` / `SYS` (merge.cpf disables the forced password change).

## Reset

```bash
docker compose down -v && rm -f inbound/*.hl7 inbound/archive/*
```
