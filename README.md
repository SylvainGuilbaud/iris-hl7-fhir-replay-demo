# HL7 v2 → FHIR R4 replay & correction on InterSystems IRIS for Health

A hands-on demo of a classic integration problem: a lab sends an HL7 v2 result over MLLP, the FHIR confirmation is lost, the lab replays the message, then sends a correction. IRIS for Health turns the HL7 v2 `ORU^R01` into FHIR R4 resources so that **a replay never creates duplicates** and **a correction updates the same Observation and DiagnosticReport atomically**, with the full history kept by the FHIR server.

Companion code for the Developer Community article [FHIR_Replay_and_Correction_with_IRIS_for_Health.md](FHIR_Replay_and_Correction_with_IRIS_for_Health.md). Built on IRIS for Health Community Edition, which contains the same interoperability engine as InterSystems Health Connect. It is a demonstration, not a production template.

![Demo UI](docs/screenshots/04-correction.png)

## What the demo shows

- **HL7 v2 over TCP/MLLP** into an Interoperability production (`EnsLib.HL7.Service.TCPService`, controlled ACK mode: an immediate `AA`, then a final `AA` or `AE` once FHIR has answered).
- **Idempotent replay**: the FHIR transaction Bundle uses conditional creates (`If-None-Exist`) on business identifiers, so sending the same message again changes nothing.
- **Atomic correction**: a corrected result (`OBX-11` = `C`) is applied as one transaction Bundle of `PUT` entries guarded by `If-Match` (optimistic locking). Same ids, version 2, status `corrected`, version 1 still readable through `_history`.
- **Lost confirmation simulation**: FHIR commits but the sender gets an `AE`, the exact situation that makes replay necessary.
- **Visual Trace of the transformation**: the HL7 input and every FHIR request and response are messages in the production, and the I/O archive keeps the raw MLLP and HTTP exchanges.
- **A React demo app** that sends random lab results, replays and corrects them, and shows the ACKs, the FHIR resources and Visual Trace side by side.
- **A read-only FHIR proxy and Swagger UI** to browse the results with plain GET links.

## Prerequisites

- Docker with Compose v2.
- `bash`, and `python3` on the host for the MLLP client script (the demo UI does not need it).
- Access to the IRIS for Health Community and Web Gateway images (`containers.intersystems.com`). Override the IRIS image with the `IRIS_IMAGE` variable if needed.

## Installation

```bash
git clone https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo.git
cd iris-hl7-fhir-replay-demo
scripts/up.sh
```

`scripts/up.sh` runs `docker compose up -d --build` and removes the one-shot `init-volumes` container. IRIS configures itself at startup ([merge.cpf](merge.cpf), then `scripts/container-setup.sh` through `iris-main --after`): users and roles, `DEMO` namespace, FHIR R4 server, production. The first start takes 2 to 3 minutes; until then the proxy answers 502/500.

## Use it

### In the browser

Open <http://localhost:8081/demo/>. The steps, with a time stamp for every action in **2. Send**:

1. **Form**: random patient, filler order and potassium value; the colors match the PID, OBR and OBX segments of the HL7 message. Tick the checkbox to simulate a lost FHIR confirmation.

   ![Form](docs/screenshots/01-form.png)

2. **Send original**: with the lost confirmation, FHIR commits but the sender gets `AA` then `AE`. A red **Resend** button appears on that row.

   ![Original, lost reply](docs/screenshots/02-send-original-lost-reply.png)

3. **Replay original**: same ids and versions, final ACK `AA`.

   ![Replay](docs/screenshots/03-replay.png)

4. **Send correction**: the same Observation and DiagnosticReport move to version 2, status `corrected`. The demo accepts one correction per result.

   ![Correction](docs/screenshots/04-correction.png)

5. **Resend after an AE**: the correction is sent again, unchanged, and the result does not change.

   ![Resend a correction](docs/screenshots/08-resend-correction.png)

6. **Visual Trace** (magnifier in the first column): the HL7 input, the FHIR requests and responses, and the I/O archive of `LabTcpIn` and `LabFHIR`. It opens inside the page, without a login.

   ![Visual Trace](docs/screenshots/05-visual-trace.png)

### From the command line

```bash
scripts/run_demo.sh      # lost reply -> replay -> correction -> replay of both, over MLLP
scripts/show.sh          # print the current Observation / DiagnosticReport at any time
python3 scripts/send_hl7.py fixtures/original.hl7   # send one message, prints the ACKs
```

Expected result of `run_demo.sh`: the same logical ids throughout; version 1 / `final` / 4.2 after the first two steps, version 2 / `corrected` / 4.6 after the correction, unchanged after the replays. Append `NTE|1||SIMULATE-LOST-REPLY` to a message to simulate the lost confirmation for that message.

## How it works

```
HL7 v2 (MLLP :2575) ─► LabTcpIn ─► LabTransform ─► LabFHIR ─► Web Gateway ─► FHIR R4 server
   ORU^R01              service     process:        operation:    nginx        (HS.FHIRServer)
                                    HL7 → FHIR      HTTP + I/O
                                    Bundle          archive
```

![Architecture](docs/architecture.png)

Source of the diagram: [docs/architecture.svg](docs/architecture.svg).

| Path | Purpose |
| --- | --- |
| [src/Demo/FHIR/LabTransform.cls](src/Demo/FHIR/LabTransform.cls) | Business process: validates the `ORU^R01`, builds the FHIR transaction Bundle (conditional create / `If-Match` update), returns the application ACK. Each FHIR call is a message, so Visual Trace shows the resources |
| [src/Demo/FHIR/LabPublisher.cls](src/Demo/FHIR/LabPublisher.cls) | Business operation on `EnsLib.HTTP.OutboundAdapter`: FHIR REST calls through the Web Gateway (`webgateway:80`), Archive I/O on |
| [src/Demo/FHIR/Request.cls](src/Demo/FHIR/Request.cls), [Response.cls](src/Demo/FHIR/Response.cls) | FHIR call messages between the two |
| [src/Demo/FHIR/API.cls](src/Demo/FHIR/API.cls) | Tiny REST app that gives the demo UI the Visual Trace session id of each send |
| [src/Demo/FHIR/Setup.cls](src/Demo/FHIR/Setup.cls) | Creates the `DEMO` namespace, FHIR R4 endpoint, credentials and the production (`LabTcpIn` → `LabTransform` → `LabFHIR`, Testing enabled) |
| [merge.cpf](merge.cpf) | Commented CPF merge: demo users and roles, persistent volumes, journal and WIJ settings |
| [docker-compose.yml](docker-compose.yml) | IRIS for Health Community, Web Gateway, read-only proxy, Swagger UI, demo UI |
| [demo-ui/](demo-ui/) | React app (Vite) and the small relay that turns HTTP into MLLP |
| [swagger/](swagger/), [webgateway/](webgateway/) | OpenAPI spec and proxy config; Web Gateway configuration |
| [fixtures/](fixtures/) | The two HL7 messages (original 4.2, corrected 4.6) |

## Security

This is a local demo with published credentials. Change all of it for anything else.

- The FHIR endpoint uses password authentication with two least-privilege users created by [merge.cpf](merge.cpf): `fhirwriter` / `fhirwriter-pw` (role `DemoFHIR`, write access to the demo and FHIR databases) is used by `LabFHIR`, through the `FHIRWriter` entry of the Credentials table; `fhirdemo` / `fhirdemo-pw` (role `DemoReader`) is read-only: it reads FHIR resources and can browse the production, messages, message contents, Visual Trace and event log, but cannot start or stop the production or resend messages.
- The proxy signs in as `fhirdemo` for the `/fhir/` links and the embedded portal pages (single sign-on, no login form). The Management Portal still asks for a real login (`_SYSTEM` / `SYS`, set not to expire by `merge.cpf`).
- The IRIS web port 52773 is not published. The proxy on 8081 is the single entry point.
- A portal (CSP) session keeps the roles it had when it was created: after a change of roles, clear the site cookies or use a private window.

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

## Persistence and reset

Four named volumes survive `docker compose down`: `iris-databases` (`/databases`, the instance data directory with the DEMO and FHIR repository databases), `iris-journal` (`/journal`), `iris-journal2` (`/journal2`, alternate journal) and `iris-wij` (`/WIJ`, write image journal). [merge.cpf](merge.cpf) points IRIS at them and `ISC_DATA_DIRECTORY` relocates the instance data. A one-shot `init-volumes` service (same IRIS image) fixes volume ownership. The setup is idempotent and runs at every start; `scripts/setup.sh` re-runs it by hand.

```bash
docker compose down -v   # also deletes the four volumes
```

## License

MIT, see [LICENSE](LICENSE).
