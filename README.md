# HL7 v2 → FHIR R4 replay & correction demo (IRIS for Health Community)

Companion code for [FHIR_Replay_and_Correction_with_IRIS_for_Health.md](FHIR_Replay_and_Correction_with_IRIS_for_Health.md).
A lab sends a final potassium result (4.2), the confirmation is lost, the lab replays it, then sends a correction (4.6).
The replay must not create duplicates; the correction must update the same Observation and DiagnosticReport atomically.

Repository: <https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo>

## Layout

| Path | Purpose |
| --- | --- |
| [docker-compose.yml](docker-compose.yml) | IRIS for Health Community container (override image with `IRIS_IMAGE`) |
| [src/Demo/FHIR/LabTransform.cls](src/Demo/FHIR/LabTransform.cls) | Business process: HL7 v2 ORU^R01 → FHIR transaction Bundle (conditional create / `If-Match` update). Each FHIR call is a message, so Visual Trace shows the FHIR resources |
| [src/Demo/FHIR/LabPublisher.cls](src/Demo/FHIR/LabPublisher.cls) | Business operation: sends the FHIR REST calls over HTTP |
| [src/Demo/FHIR/Request.cls](src/Demo/FHIR/Request.cls), [Response.cls](src/Demo/FHIR/Response.cls) | FHIR call messages between the two |
| [src/Demo/FHIR/API.cls](src/Demo/FHIR/API.cls) | Tiny REST app (`/api/demo/last-session`) that gives the demo UI the Visual Trace session id of each send |
| [src/Demo/FHIR/Setup.cls](src/Demo/FHIR/Setup.cls) | Creates the `DEMO` namespace, FHIR R4 endpoint and production (`LabTcpIn` → `LabTransform` → `LabFHIR`) |
| [fixtures/original.hl7](fixtures/original.hl7), [fixtures/corrected.hl7](fixtures/corrected.hl7) | The two HL7 messages |
| [demo-ui/](demo-ui/) | Small React app: random HL7 form, send / replay / correct, live FHIR result |
| [swagger/](swagger/) | OpenAPI spec for Swagger UI and the nginx proxy config |
| [webgateway/](webgateway/) | InterSystems Web Gateway (nginx) configuration |

HL7 v2 messages enter over TCP/MLLP on port 2575 (`EnsLib.HL7.Service.TCPService`).

## Run it

Built on IRIS for Health Community Edition (the interoperability engine behind InterSystems Health Connect), for demonstration only.

```bash
scripts/up.sh            # docker compose up -d + removes the one-shot init-volumes container
                         # compose also runs scripts/container-setup.sh inside IRIS (iris-main --after):
                         # DEMO namespace, FHIR R4 server, patient, production. First start takes ~2-3 minutes.
scripts/run_demo.sh      # lost reply -> replay -> correction -> replay of both (sent over MLLP)
scripts/show.sh          # print current Observation / DiagnosticReport at any time
```

Security: the FHIR endpoint uses password auth with two least-privilege users created by [merge.cpf](merge.cpf) (`Demo.FHIR.Setup` then adds the database resources once they exist): `fhirwriter` / `fhirwriter-pw` (role `DemoFHIR`, read/write on the demo and FHIR databases) is used by `LabPublisher` to write resources, and `fhirdemo` / `fhirdemo-pw` (role `DemoReader`) is a read-only interoperability user: it reads FHIR resources and can browse the production, messages, **message contents** and Visual Trace, but cannot start or stop the production or resend messages. The proxy signs in as `fhirdemo` for the `/fhir/` links and the embedded portal (single sign-on, no login form). Change all of this for anything beyond a local demo. Note: a portal (CSP) session keeps the roles it had when it was created, so after the roles change (for example after updating the setup), clear the site cookies or open the demo in a private window to get a new session.

Expected output of `run_demo.sh`: same logical ids throughout; version 1 / `final` / 4.2 after steps 1-2, version 2 / `corrected` / 4.6 after step 3, unchanged after step 4.

Send a message manually over MLLP with `python3 scripts/send_hl7.py fixtures/original.hl7` (it prints the ACKs: an immediate `AA`, then the final `AA` or `AE`). Append `NTE|1||SIMULATE-LOST-REPLY` to a message to simulate a lost FHIR confirmation for that message.

### React demo

<http://localhost:8081/demo/> fills in random patient, order and potassium value; send the original, replay it, send a correction, and watch the FHIR resources and the ACKs. Every send gets a magnifier icon in the first column of the delivery table; it opens that send's Visual Trace embedded on the right (no login: the proxy signs in as the read-only `fhirdemo` user). The `fhirdemo` user has the `%EnsRole_Operator` role and `%Ens_MessageContent`, so it can read message bodies. Open the Visual Trace beside it to see the HL7 input and the FHIR Bundles.

## Links (container on localhost)

### FHIR results (click after running `scripts/run_demo.sh`)

`fhir-proxy` (port 8081) is a read-only, GET-only nginx proxy in front of the IRIS FHIR endpoint. It injects the `fhirdemo` credentials, so these links open straight in the browser and return real JSON. Right after `docker compose up` or a restart IRIS needs a minute or two; until then the proxy answers 500/502, so wait and reload. Logical ids `2` and `3` are what a fresh setup produces; use the identifier searches if yours differ.

| What you see | Link |
| --- | --- |
| Observation by business identifier: one result, value 4.2 then 4.6, `final` then `corrected` | <http://localhost:8081/fhir/r4/Observation?identifier=urn%3Aexample%3Alis%3Alab-a%3Aobservation%7CF0001-2823-3-1&_pretty=true> |
| DiagnosticReport by business identifier: one result, `result` points to the Observation | <http://localhost:8081/fhir/r4/DiagnosticReport?identifier=urn%3Aexample%3Alis%3Alab-a%3Areport%7CF0001&_pretty=true> |
| Observation `2`, current version | <http://localhost:8081/fhir/r4/Observation/2?_pretty=true> |
| Observation `2`, version history: v1 = 4.2 `final`, v2 = 4.6 `corrected` | <http://localhost:8081/fhir/r4/Observation/2/_history?_pretty=true> |
| DiagnosticReport `3`, current version | <http://localhost:8081/fhir/r4/DiagnosticReport/3?_pretty=true> |
| DiagnosticReport `3`, version history | <http://localhost:8081/fhir/r4/DiagnosticReport/3/_history?_pretty=true> |
| All Observations (exactly one, however many times you replay) | <http://localhost:8081/fhir/r4/Observation?_pretty=true> |
| All DiagnosticReports | <http://localhost:8081/fhir/r4/DiagnosticReport?_pretty=true> |
| Synthetic patient `P1001` | <http://localhost:8081/fhir/r4/Patient?identifier=urn%3Aexample%3Ademo%3Amrn%7CP1001&_pretty=true> |
| CapabilityStatement | <http://localhost:8081/fhir/r4/metadata?_pretty=true> |

`LabFHIR` calls FHIR through the same gateway (`webgateway:80`, credentials `FHIRWriter`, Archive I/O on) and the production has Testing enabled. The IRIS web port 52773 is not published; the proxy on 8081 is the single entry point (`/fhir/` is read-only and pre-authenticated, everything else, including the Management Portal, passes through unchanged).

### React demo and Swagger UI

<http://localhost:8081/demo/> is the React app (random HL7 form, see above).

<http://localhost:8080> (Swagger UI) lists the same GET operations with pre-filled identifiers. Use **Try it out** → **Execute** to see live responses through the proxy.

### Management Portal

| What | URL |
| --- | --- |
| Management Portal, through the Web Gateway (`_SYSTEM` / `SYS`) | <http://localhost:8081/csp/sys/UtilHome.csp> |
| Production configuration (`DEMO`) | <http://localhost:8081/csp/healthshare/demo/EnsPortal.ProductionConfig.zen?$NAMESPACE=DEMO> |
| Message viewer / Visual Trace | <http://localhost:8081/csp/healthshare/demo/EnsPortal.MessageViewer.zen?$NAMESPACE=DEMO> |
| I/O archive (raw MLLP in/out of `LabTcpIn`, HTTP request/response of `LabFHIR`) | <http://localhost:8081/csp/healthshare/demo/EnsPortal.IOLog.zen?$NAMESPACE=DEMO> |
| Event log (includes the trace events of every host) | <http://localhost:8081/csp/healthshare/demo/EnsPortal.EventLog.zen?$NAMESPACE=DEMO> |

## Persistence

Four named volumes survive `docker compose down`: `iris-databases` (`/databases`, holds the instance data directory with all databases incl. DEMO and the FHIR repository), `iris-journal` (`/journal`), `iris-journal2` (`/journal2`, alternate journal) and `iris-wij` (`/WIJ`, write image journal). [merge.cpf](merge.cpf) points IRIS at them (`wijdir`, journal `CurrentDirectory`/`AlternateDirectory`) and `ISC_DATA_DIRECTORY` in the compose file relocates the instance data. A one-shot `init-volumes` service (same IRIS image, no extra download) fixes volume ownership for `irisowner`. The setup is idempotent and runs at every start; after a restart the data is still there. `scripts/setup.sh` re-runs it by hand.

## Reset

```bash
docker compose down -v   # also deletes the four volumes
```

## Architecture

![Architecture](docs/architecture.png)

Source: [docs/architecture.svg](docs/architecture.svg).

```
browser ──► fhir-proxy (nginx :8081) ──► webgateway (InterSystems Web Gateway, nginx) ──► iris (superserver :1972)
             /fhir/  read-only, adds demo credentials, CORS
             /       portal and everything else, unchanged
swagger-ui (:8080) ──► fhir-proxy
```

## License

MIT, see [LICENSE](LICENSE). The demo is for learning only: it uses IRIS for Health Community Edition and published demo credentials.
