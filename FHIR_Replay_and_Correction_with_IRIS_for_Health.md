# The FHIR Server Saved It. Your Interface Timed Out. Now What?

*A hands-on HL7 v2 to FHIR R4 lab-result demo for InterSystems Health Connect, built on IRIS for Health Community Edition*

The lab sends a final potassium result of **4.2 mmol/L**. IRIS for Health submits a FHIR transaction. The receiving server commits it, but the sending workflow loses the confirmation. The lab resends the original HL7 message. Later, it sends a correction with a value of **4.6 mmol/L**.

Both messages take the same route through the interoperability production. They need different write behavior at the destination. The replay should find the existing report and observation. The correction should update those same resources together.

In this demo, an interoperability production in InterSystems IRIS for Health Community Edition receives two synthetic HL7 v2 messages over MLLP (TCP), transforms them into FHIR R4 resources and sends them to a FHIR R4 repository. You can run both in one Community Edition instance and compare the resources after each submission. [Deploy and Explore Community Editions](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=ACLOUD)

## Health Connect, IRIS for Health and this demo

The interoperability production in this article is the kind of integration engine that [InterSystems Health Connect](https://www.intersystems.com/products/health-connect/) provides: business services, operations, message queues, Visual Trace and an Event Log, with HL7 v2 and FHIR R4 support. The same production classes (`EnsLib.HL7.Service.TCPService`, `Ens.BusinessProcess`, `Ens.BusinessOperation`) and FHIR server run on InterSystems IRIS for Health, which includes the Health Connect interoperability capabilities.

The companion demo ([source on GitHub](https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo)) is built on **InterSystems IRIS for Health Community Edition**, for demonstration purposes only. Community Edition is free and runs in a single container, so you can reproduce everything here without a license. It is not a production deployment: the sample uses a synthetic patient, a local-only FHIR endpoint, a demo user with a published password and a developer-preview image. A real Health Connect deployment adds the controls the demo leaves out: proper authentication and TLS, mirroring or other high-availability options, and an agreed identifier policy with each sender.

The diagram shows how the pieces fit together in the companion repository: the `LabTcpIn` (MLLP), `LabTransform` and `LabFHIR` hosts inside IRIS for Health, the FHIR R4 server, the Web Gateway and read-only proxy in front, and the persistent volumes.

![Architecture of the demo](docs/architecture.png)

## Start with one lab result

Save this as `original.hl7`. The identifiers and patient are synthetic.

```hl7
MSH|^~\&|LIS|LAB-A|IRISHEALTH|DEMO|20261223102000+0000||ORU^R01^ORU_R01|MSG-001|P|2.5.1
PID|1||P1001^^^DEMO-MRN^MR||Example^Taylor
OBR|1|P0001^EHR|F0001^LIS|2823-3^Potassium^LN|||20261223101500+0000|||||||||||||||20261223102000+0000|||F
OBX|1|NM|2823-3^Potassium^LN|1|4.2|mmol/L^millimole per liter^UCUM|||||F
```

| HL7 v2 field | How the demo uses it |
| --- | --- |
| `MSH-10` | `MSG-001` identifies this message for troubleshooting. The correction has a different message control ID. |
| `PID-3.1` | `P1001` identifies the synthetic patient. The production looks the `Patient` up by this MRN and creates a synthetic one when it does not exist yet. |
| `OBR-3.1` | `F0001` is the filler order number. It becomes the report’s business identifier within a lab-specific identifier system. |
| `OBX-3.1` and `OBX-4` | The observation identifier is `F0001-2823-3-1`, composed of the filler order, test code, and observation sub-ID. |
| `OBX-5` and `OBX-6` | The observation value is a JSON number with a UCUM unit. |
| `OBR-25` and `OBX-11` | The fixture uses `F` for the final report and result and `C` for the correction. |

The identifier systems include `lab-a` so another lab can use the same local order number without matching this report. For a real feed, agree with the LIS team on which fields remain stable across retransmissions and corrections, especially when an order contains repeated tests or several results. This sample maps one OBR and one OBX and looks the patient up by MRN.

## Build the FHIR transaction

The final result creates one `Observation` and one `DiagnosticReport`. The example uses `Patient/demo-patient` as a placeholder. In the demo, `LabTransform` looks the patient up by MRN and substitutes the logical ID the server assigned.

```json
{
  "resourceType": "Bundle",
  "type": "transaction",
  "entry": [
    {
      "fullUrl": "urn:uuid:25825b97-fb97-4fc7-8933-68510cd5f676",
      "resource": {
        "resourceType": "Observation",
        "identifier": [
          {
            "system": "urn:example:lis:lab-a:observation",
            "value": "F0001-2823-3-1"
          }
        ],
        "status": "final",
        "code": {
          "coding": [{"system": "http://loinc.org", "code": "2823-3"}]
        },
        "subject": {"reference": "Patient/demo-patient"},
        "valueQuantity": {
          "value": 4.2,
          "unit": "mmol/L",
          "system": "http://unitsofmeasure.org",
          "code": "mmol/L"
        }
      },
      "request": {
        "method": "POST",
        "url": "Observation",
        "ifNoneExist": "identifier=urn%3Aexample%3Alis%3Alab-a%3Aobservation%7CF0001-2823-3-1"
      }
    },
    {
      "resource": {
        "resourceType": "DiagnosticReport",
        "identifier": [
          {"system": "urn:example:lis:lab-a:report", "value": "F0001"}
        ],
        "status": "final",
        "code": {
          "coding": [{"system": "http://loinc.org", "code": "2823-3"}]
        },
        "subject": {"reference": "Patient/demo-patient"},
        "result": [{"reference": "urn:uuid:25825b97-fb97-4fc7-8933-68510cd5f676"}]
      },
      "request": {
        "method": "POST",
        "url": "DiagnosticReport",
        "ifNoneExist": "identifier=urn%3Aexample%3Alis%3Alab-a%3Areport%7CF0001"
      }
    }
  ]
}
```

Send the transaction to the FHIR service base, for example `POST /fhir/r4`. Sending it to `/fhir/r4/Bundle` invokes the create interaction for a Bundle resource. The observation’s `urn:uuid` gives the report a reference it can use before the server assigns a logical ID. The two `ifNoneExist` searches drive the replay behavior. With zero matches the server creates the resource, with one match it reuses the existing resource, and with multiple matches the conditional create fails. FHIR transactions apply the entries atomically. [FHIR R4 REST API](https://hl7.org/fhir/R4/http.html) · [FHIR R4 Bundle](https://hl7.org/fhir/R4/bundle.html)

## Run the demo on IRIS for Health Community Edition

### 1. Start the stack with Docker Compose

The [companion repository](https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo) holds everything: `docker compose up` starts IRIS for Health Community Edition, an InterSystems Web Gateway, a read-only FHIR proxy, Swagger UI and a small React app. IRIS configures itself at startup (FHIR R4 server, demo user, production), so there is nothing to click in the Management Portal.

```bash
git clone https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo
cd iris-hl7-fhir-replay-demo
scripts/up.sh          # docker compose up -d --build, then removes the one-shot init container
```

The first start takes a few minutes. The `latest-preview` image tag tracks developer preview builds and can change between runs, so record the image digest (`docker image inspect`) alongside your results. Override the image with `IRIS_IMAGE`. This is the compose file.

```yaml
services:
  # Named volumes are created root-owned; IRIS runs as irisowner (uid 51773).
  init-volumes:
    image: ${IRIS_IMAGE:-containers.intersystems.com/intersystems/irishealth-community:latest-preview}
    user: root
    entrypoint: ["chown", "-R", "51773:51773", "/databases", "/journal", "/journal2", "/WIJ"]
    volumes:
      - iris-databases:/databases
      - iris-journal:/journal
      - iris-journal2:/journal2
      - iris-wij:/WIJ
  iris:
    image: ${IRIS_IMAGE:-containers.intersystems.com/intersystems/irishealth-community:latest-preview}
    container_name: fhir-replay-iris
    hostname: fhir-replay-iris
    ports:
      - "1972:1972"
      - "2575:2575"   # HL7 v2 over MLLP (LabTcpIn)
    # iris-main --after: runs once IRIS is up; loads the code, builds the FHIR server, patient and production (idempotent)
    command: --after /demo/scripts/container-setup.sh
    depends_on:
      init-volumes:
        condition: service_completed_successfully
    environment:
      - ISC_CPF_MERGE_FILE=/demo/merge.cpf
      # Instance data (mgr/, all databases incl. DEMO and the FHIR repository) lives on a volume
      - ISC_DATA_DIRECTORY=/databases/iris
    volumes:
      - iris-databases:/databases
      - iris-journal:/journal
      - iris-journal2:/journal2
      - iris-wij:/WIJ
      - ./merge.cpf:/demo/merge.cpf:ro
      - ./src:/demo/src
      - ./scripts:/demo/scripts:ro
  webgateway:
    image: ${WEBGATEWAY_IMAGE:-containers.intersystems.com/intersystems/webgateway-nginx:latest-preview}
    container_name: fhir-replay-webgateway
    hostname: webgateway
    environment:
      - ISC_CSP_CONF_FILE=/webgateway-shared/CSP.conf
      - ISC_CSP_INI_FILE=/webgateway-shared/CSP.ini
    volumes:
      - ./webgateway:/webgateway-shared
    depends_on:
      - iris
  fhir-proxy:
    image: nginx:alpine
    container_name: fhir-replay-proxy
    ports:
      - "8081:80"
    volumes:
      - ./swagger/nginx.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on:
      - webgateway
  swagger-ui:
    image: swaggerapi/swagger-ui
    container_name: fhir-replay-swagger
    ports:
      - "8080:8080"
    environment:
      - SWAGGER_JSON=/spec/openapi.yaml
      - PERSIST_AUTHORIZATION=true
    volumes:
      - ./swagger/openapi.yaml:/spec/openapi.yaml:ro

  demo-ui:
    build: ./demo-ui
    container_name: fhir-replay-ui
    environment:
      - IRIS_HOST=iris
      - IRIS_MLLP_PORT=2575
      - IRIS_WEB=http://webgateway
      - FHIR_USER=fhirdemo
      - FHIR_PASSWORD=fhirdemo-pw
    depends_on:
      - iris

volumes:
  iris-databases:
  iris-journal:
  iris-journal2:
  iris-wij:
```

What each piece does:

- `init-volumes` runs once and fixes ownership of the four named volumes (`/databases`, `/journal`, `/journal2`, `/WIJ`), because IRIS runs as `irisowner`. `scripts/up.sh` removes the finished container.
- `iris` starts with `ISC_CPF_MERGE_FILE`: [merge.cpf](https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo/blob/main/merge.cpf) keeps the default `_SYSTEM` and `SuperUser` passwords from expiring, creates the least-privilege `DemoFHIR` / `DemoReader` roles and the `fhirwriter` / `fhirdemo` users, and moves the WIJ and journals to their volumes. `ISC_DATA_DIRECTORY` keeps all databases, including the FHIR repository, on a volume. `--after` runs `scripts/container-setup.sh` once IRIS is up: it loads `src/`, installs the FHIR R4 server and creates and starts the production. It is safe to run on every start.
- `webgateway` is the InterSystems Web Gateway (nginx build) in front of IRIS. Port 52773 is not published.
- `fhir-proxy` is the single entry point on `http://localhost:8081`: `/fhir/` is read-only and signs in as `fhirdemo`, `/demo/` is the React app, the Interoperability portal pages (Visual Trace, Message Viewer) are signed in as `fhirdemo` too so they embed in the React app without a login form, and everything else (Management Portal) passes through to the gateway and asks for a real login.
- `swagger-ui` (`http://localhost:8080`) and `demo-ui` (`http://localhost:8081/demo/`) are described below. HL7 messages arrive on TCP port `2575`.

For this demo the FHIR endpoint is private and local-only, with password authentication and two dedicated least-privilege users: `fhirwriter`, used by the production, can read and write only the demo namespace and the FHIR repository databases; `fhirdemo` is a read-only interoperability user that can read FHIR resources and browse the production, messages, message contents and Visual Trace, but cannot start/stop the production or resend messages. Do not open it to unauthenticated users. [Installing a FHIR server](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=HXFHIRINS_server_install_new)

Check `GET [base]/metadata` (`http://localhost:8081/fhir/r4/metadata`) for transaction support, conditional create and identifier search on `Observation` and `DiagnosticReport`, and version-aware updates. The demo reads full resources from a search result and needs `meta.versionId` for both. [FHIR R4 CapabilityStatement](https://hl7.org/fhir/R4/capabilitystatement.html)

### 2. The production

The setup creates three hosts. If you build it by hand, save the classes from the appendix, compile them in an interoperability-enabled IRIS for Health namespace and add the hosts in **Interoperability → Configure → Production**.

| Host | Class | Settings |
| --- | --- | --- |
| `LabTcpIn` | `EnsLib.HL7.Service.TCPService` | **Port** = `2575`, **Stay Connected** = `-1`. **Target Config Names** = `LabTransform`. **Message Schema Category** = `2.5.1`, so the message is parsed as `ORU_R01` and `GetValueAt` resolves the fields. **Ack Mode** = **Controlled**, so the sender’s ACK reflects the outcome of the FHIR transaction. **Use Ack Commit Codes** = false (AA/AE). |
| `LabTransform` | `Demo.FHIR.LabTransform` | **TargetConfigName** = `LabFHIR`. Transforms the HL7 message into a FHIR transaction Bundle and sends each FHIR call to `LabFHIR` as a message. |
| `LabFHIR` | `Demo.FHIR.LabPublisher` | An HTTP business operation built on `EnsLib.HTTP.OutboundAdapter`. **HTTP Server** = `webgateway` and **HTTP Port** = `80`: the real nginx Web Gateway in front of IRIS, the same entry point every other client uses (the IRIS web port 52773 is not used). **Credentials** = the `FHIRWriter` entry of the Credentials table (user `fhirwriter` with its real password, stored encrypted and sent as HTTP Basic). **Archive I/O** = on, so every HTTP request and response is kept in the I/O Archive. **FHIRPath** = the FHIR base path, `/fhir/r4`. **SimulateLostReply** = false; the message marker below turns it on per message. |

The transformation is a separate host on purpose. Every FHIR search and every transaction Bundle is a message between `LabTransform` and `LabFHIR`, so **Visual Trace shows the HL7 input and the FHIR resources it was transformed into**, and the server’s `transaction-response`. [IRIS for Health HL7 TCP service](https://docs.intersystems.com/irisforhealthlatest/csp/documatic/%25CSP.Documatic.cls?CLASSNAME=EnsLib.HL7.Service.TCPService&LIBRARY=ENSLIB) · [IRIS for Health business operations](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=EGDV_busop)

The sender speaks MLLP: the message is wrapped in `0x0B` … `0x1C 0x0D` and segments end with `CR`. This client is `scripts/send_hl7.py`; it prints the ACK frames. With **Controlled** mode, expect an immediate `AA`, then a final `AA` or `AE` once the FHIR transaction has finished.

```python
import socket
from pathlib import Path

SB, EB, CR = b"\x0b", b"\x1c", b"\r"

def send(path, host="localhost", port=2575):
    segments = Path(path).read_bytes().replace(b"\r\n", b"\n").strip().split(b"\n")
    frame = SB + CR.join(segments) + CR + EB + CR
    with socket.create_connection((host, port), timeout=30) as s:
        s.sendall(frame)
        s.settimeout(2)
        buf = b""
        try:
            while chunk := s.recv(4096):
                buf += chunk
        except socket.timeout:
            pass
    return buf.replace(CR, b"\n").decode()

print(send("original.hl7"))
```

### 3. Submit the first message and simulate a lost confirmation

Send the original message with a marker segment, `NTE|1||SIMULATE-LOST-REPLY`, appended after the OBX (`(cat original.hl7; echo 'NTE|1||SIMULATE-LOST-REPLY') > original-lost.hl7`). The demo UI has a checkbox for it, and `scripts/run_demo.sh` sets the **SimulateLostReply** operation setting instead. Open **Interoperability → View → Messages**, locate the `LabTcpIn` session, and open **Visual Trace**. You see the HL7 message, the FHIR search and the transaction Bundle sent to `LabFHIR`, and the `transaction-response`. When the transaction succeeds, `LabTransform` returns an HL7 application ACK (`MSA|AA`) to `LabTcpIn`, which sends it to the lab as the final ACK. In the production Event Log, look for the transaction summary showing HTTP `200` with `201` for each entry, followed by the simulated error, and the sender receives an `AE` ACK. The operation injects that error after reading the successful transaction response. This gives you a repeatable committed-but-unconfirmed outcome without arranging a network timeout. [IRIS for Health Visual Trace](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=EMONITOR_message_trace)

Search the destination for both business identifiers. Record each resource’s `id`, `meta.versionId` and status, along with the observation value and the report’s result reference. This shell example uses `curl` and `jq`.

```bash
FHIR_BASE='http://localhost:8081/fhir/r4'  # The demo's read-only proxy (adds credentials); use your actual host, port and path.
OBS_TOKEN='urn:example:lis:lab-a:observation|F0001-2823-3-1'
REPORT_TOKEN='urn:example:lis:lab-a:report|F0001'

show_result() {
  curl -fsSG -H 'Accept: application/fhir+json' "$FHIR_BASE/$1" \
    --data-urlencode "identifier=$2" --data-urlencode '_count=2' |
    jq -e '
      if ((.entry // []) | length) != 1
        or any(.link[]?; .relation == "next")
      then error("Expected exactly one resource")
      else .entry[0].resource |
        {id, version: .meta.versionId, status,
         value: .valueQuantity.value, result: [.result[]?.reference]}
      end'
}

show_result Observation "$OBS_TOKEN"
show_result DiagnosticReport "$REPORT_TOKEN"
```

Expect one final observation at `4.2` and one final report whose result reference points to that observation’s assigned ID.

### 4. Replay the original message

Send the original file again, without the marker. Keep the original contents, including `MSH-10`. This time the sender receives `AA`.

Look for HTTP `200` on the transaction and `200` on each conditional-create entry. Run the same FHIR searches. You should still see one report and one observation with their original logical IDs and versions. The value should still be `4.2`, and the report should still reference the same observation. [FHIR R4 conditional create](https://hl7.org/fhir/R4/http.html#ccreate)

### 5. Deliver the correction

Save this as `corrected.hl7`. It changes `MSH-10`, the message and report timestamps, the result value, and the two result statuses. The patient, filler order, test code and observation sub-ID stay the same.

```hl7
MSH|^~\&|LIS|LAB-A|IRISHEALTH|DEMO|20261223110000+0000||ORU^R01^ORU_R01|MSG-002|P|2.5.1
PID|1||P1001^^^DEMO-MRN^MR||Example^Taylor
OBR|1|P0001^EHR|F0001^LIS|2823-3^Potassium^LN|||20261223101500+0000|||||||||||||||20261223110000+0000|||C
OBX|1|NM|2823-3^Potassium^LN|1|4.6|mmol/L^millimole per liter^UCUM|||||C
```

Send `corrected.hl7` the same way. `LabTransform` finds exactly one existing resource per business identifier, checks their patient and result linkage, and edits the retrieved resources. It sends a transaction with two instance-level `PUT` entries. Each entry carries the version it read in `request.ifMatch`. For example, if the server returned observation ID `obs-17` and version `v1`, that entry’s request would look like this.

```json
{
  "method": "PUT",
  "url": "Observation/obs-17",
  "ifMatch": "W/\"v1\""
}
```

The version check lets the server detect a change made between the search and the update. If either precondition fails, the transaction should reject both updates. Inspect the current resources and reconcile the change before submitting another correction. [FHIR R4 resource contention](https://hl7.org/fhir/R4/http.html#concurrency) · [FHIR R4 Bundle request fields](https://hl7.org/fhir/R4/bundle-definitions.html#Bundle.entry.request.ifMatch)

After a successful correction, rerun the searches. Expect the **same logical IDs**, **new version IDs**, both statuses set to `corrected`, and the observation value at **4.6**. The report should still point to the same observation. For one final check, replay the original after the correction, then replay the correction itself. The original’s conditional creates find the existing resources. The demo recognizes the already-applied correction before attempting another update.

| Delivery | Resources matching the two identifiers | Current statuses | Observation value |
| --- | --- | --- | --- |
| Original, with simulated loss of confirmation | One report and one observation | `final` | 4.2 |
| Original replay | Same IDs and versions | `final` | 4.2 |
| Correction | Same IDs, new versions | `corrected` | 4.6 |
| Original or same correction replayed again | Same corrected IDs and versions | `corrected` | 4.6 |

A transaction commits the report and observation together. The stable identifiers make the original message safe to replay in this scenario. The version checks protect the correction from an intervening FHIR write. If your LIS can issue several corrections for the same result, add a source revision or another agreed ordering rule so you can also detect stale events.

Which field does your LIS keep stable when a result is corrected? That is the field to verify with the sender before choosing your FHIR business identifiers.

## Try your own data: Swagger UI and the React demo

With the stack running, two small tools make the scenario easy to repeat with data of your own:

- **React demo, `http://localhost:8081/demo/`**: a form fills in a random patient (MRN and name), a random filler order and a random potassium value between 3.0 and 6.0 mmol/L. Buttons send the original, replay it, or send a correction with a new random value, and a checkbox simulates the lost confirmation. The page shows the ACK sequence the sender received (`AA` then `AA`/`AE`), the HL7 message that was sent, and the resulting Observation and DiagnosticReport (id, version, status, value) with their version history. A small server in the same container relays the message to IRIS over MLLP, because a browser cannot open a TCP connection.
- **Swagger UI, `http://localhost:8080`**: the same read-only FHIR operations, with the demo identifiers pre-filled.

The values you type are highlighted in the HL7 message that was sent, one color per segment (PID, OBR, OBX), with the same color on the form fields. Every send gets a magnifier icon in the first column of the delivery table; it opens that send’s Visual Trace embedded on the right (HL7 in, FHIR searches and transaction Bundle out, `transaction-response` back), with an **Enlarge** button for the full window. **GET**, **history** and **View Patient** in the results show the FHIR JSON in the same panel. The production traces everything: general trace events are on for the whole production and for every host, `LabTcpIn` archives the raw MLLP traffic (**Interoperability → View → I/O Archive**), `LabTransform` traces the HL7 fields it read and the FHIR Bundle it builds, and `LabFHIR` traces each HTTP request and response (trace events appear in the Event Log and as the small diamonds in Visual Trace).

## Appendix · IRIS for Health classes

### The demo, step by step

Open `http://localhost:8081/demo/`. The screenshots below come from the running demo. The Time column of **2. Send** records when each action happened.

**Step 1. A random lab result.** The form is pre-filled with a random patient, a filler order and a potassium value. The colors match the HL7 segments shown later: yellow for PID, green for OBR, blue for OBX. Tick the checkbox to simulate a lost FHIR confirmation.

![Step 1: the form](docs/screenshots/01-form.png)

**Step 2. Send the original, with a lost reply.** The ORU^R01 goes over MLLP. FHIR commits the data, but the confirmation is discarded, so the sender receives `AA` (received) and then `AE` (the outcome is unknown). This is the situation that makes replay necessary.

![Step 2: original, ACK sequence AA then AE](docs/screenshots/02-send-original-lost-reply.png)

**Step 3. Replay the original.** The same message is sent again. The ACK is `AA`, and the FHIR repository still holds one Observation and one DiagnosticReport at version 1: the business identifiers make the replay idempotent.

![Step 3: replay, same ids and versions](docs/screenshots/03-replay.png)

**Step 4. Send a correction.** The lab changes the value (final `F` becomes corrected `C`). The same resources are updated to version 2 with status `corrected`, and the history keeps version 1.

![Step 4: correction, version 2](docs/screenshots/04-correction.png)

**Step 5. If the correction ends with an AE, resend it.** When the final ACK is `AE`, a red **Resend** button appears in that row (the **Replay correction** button does the same for the last correction). The resent message returns `AA` and the Observation stays at version 2, with the same value. The demo accepts one correction per result, so once a correction is acknowledged the **Send correction** button is disabled (click **Randomize** for a new result); a different second correction would be rejected with an `AE`.

![Step 5: AE on the correction, then Resend](docs/screenshots/08-resend-correction.png)

**Step 6. Follow the message in Visual Trace.** The magnifier icon in the first column of a row opens Visual Trace inside the page. It shows the HL7 message entering `LabTcpIn`, the transformation in `LabTransform`, each FHIR request and response through `LabFHIR`, and the I/O archive columns with the raw MLLP and HTTP exchanges.

![Step 6: Visual Trace](docs/screenshots/05-visual-trace.png)

The classes handle the two fixtures and one correction (and any other potassium result with the same layout). They use positional HL7 paths because the messages use the same four-segment layout. For the correction check, the sample expects relative FHIR references such as `Observation/123` and `Patient/456` when reading the stored resources. The same files are in `src/Demo/FHIR/` in the companion repository, together with `Setup.cls` (builds the namespace, FHIR server and production) and `API.cls` (the small REST app the React demo uses to find the Visual Trace session).

### Request and response messages

```objectscript
/// A FHIR REST call sent from the transformation process to the FHIR operation.
/// Visible in Visual Trace: Method, relative Path and the JSON Body (the FHIR resource or Bundle).
Class Demo.FHIR.Request Extends Ens.Request
{

/// GET or POST
Property Method As %String(VALUELIST = ",GET,POST") [ InitialExpression = "GET" ];

/// Path relative to the FHIR base, for example Observation?identifier=... (empty = the base itself, for a transaction)
Property Path As %String(MAXLEN = 2000);

/// JSON request body (the FHIR transaction Bundle for a POST)
Property Body As %String(MAXLEN = "");

/// Demo switch set by the transformation: discard the confirmation after a successful transaction
Property SimulateLostReply As %Boolean [ InitialExpression = 0 ];

}
```

```objectscript
/// The FHIR server's JSON answer (search Bundle or transaction-response Bundle), visible in Visual Trace.
Class Demo.FHIR.Response Extends Ens.Response
{

Property StatusCode As %Integer;

Property Body As %String(MAXLEN = "");

}
```

### Business operation: FHIR over HTTP

```objectscript
/// Business operation: sends FHIR REST calls to the FHIR R4 server over HTTP.
/// The HL7 v2 to FHIR transformation happens upstream in Demo.FHIR.LabTransform, so Visual Trace shows the FHIR content.
Class Demo.FHIR.LabPublisher Extends Ens.BusinessOperation
{

Parameter ADAPTER = "EnsLib.HTTP.OutboundAdapter";

Property Adapter As EnsLib.HTTP.OutboundAdapter;

Parameter INVOCATION = "Queue";

/// The server, port and credentials are the adapter settings (HTTPServer, HTTPPort, Credentials). With Archive I/O on,
/// every HTTP request and response is also kept in the I/O Archive.
Parameter SETTINGS = "FHIRPath:Basic,SimulateLostReply:Basic";

/// FHIR base path on the web server, starting with / and without a trailing slash
Property FHIRPath As %String [ InitialExpression = "/fhir/r4" ];

/// Demo switch: after a successful FHIR transaction, return an error as if the reply were lost
Property SimulateLostReply As %Boolean [ InitialExpression = 0 ];

XData MessageMap
{
<MapItems>
  <MapItem MessageType="Demo.FHIR.Request">
    <Method>Call</Method>
  </MapItem>
</MapItems>
}

Method Call(pRequest As Demo.FHIR.Request, Output pResponse As Demo.FHIR.Response) As %Status
{
    Try {
        Set http = ##class(%Net.HttpRequest).%New()
        Do http.SetHeader("Accept","application/fhir+json")
        Set path = ..FHIRPath
        If pRequest.Path'="" {
            Set path = path_"/"_pRequest.Path
        }
        $$$TRACE("I/O out: "_pRequest.Method_" http://"_..Adapter.HTTPServer_":"_..Adapter.HTTPPort_path)
        If pRequest.Method="POST" {
            $$$TRACE("I/O out body: "_$Extract(pRequest.Body,1,2000))
            Set http.ContentType = "application/fhir+json"
            Do http.EntityBody.Write(pRequest.Body)
        }
        Set sc = ..Adapter.SendFormDataURL(path,.httpResponse,pRequest.Method,http)
        If $$$ISERR(sc) {
            Return sc
        }
        Set status = httpResponse.StatusCode
        If (status'=200) && (status'=201) {
            Return $$$ERROR($$$GeneralError,"FHIR HTTP "_status)
        }
        Set pResponse = ##class(Demo.FHIR.Response).%New()
        Set pResponse.StatusCode = status
        Set pResponse.Body = httpResponse.Data.Read(3000000)
        $$$TRACE("I/O in: HTTP "_status_" "_$Extract(pResponse.Body,1,2000))
        $$$LOGINFO("FHIR "_pRequest.Method_" "_path_" HTTP "_status)

        If (pRequest.Method="POST") && (pRequest.Path="") && (..SimulateLostReply || pRequest.SimulateLostReply) {
            Return $$$ERROR($$$GeneralError,"Demo: FHIR committed; confirmation discarded")
        }
        Return $$$OK
    } Catch ex {
        Return ex.AsStatus()
    }
}

}
```

### Business process: HL7 v2 to FHIR transformation

```objectscript
/// Business process: transforms the HL7 v2 ORU^R01 lab result into a FHIR R4 transaction Bundle and
/// sends it through the FHIR operation. Each FHIR search and the transaction itself are separate messages,
/// so Visual Trace shows the transformed FHIR resources, not only the HL7 input.
Class Demo.FHIR.LabTransform Extends Ens.BusinessProcess
{

Parameter SETTINGS = "TargetConfigName:Basic";

/// The FHIR operation that talks to the server
Property TargetConfigName As Ens.DataType.ConfigName [ InitialExpression = "LabFHIR" ];

Method OnRequest(pRequest As EnsLib.HL7.Message, Output pResponse As EnsLib.HL7.Message) As %Status
{
    Try {
        Set mrn = pRequest.GetValueAt("2:3.1")
        Set orderId = pRequest.GetValueAt("3:3.1")
        Set code = pRequest.GetValueAt("4:3.1")
        Set subId = pRequest.GetValueAt("4:4")
        Set reading = pRequest.GetValueAt("4:5")
        Set event = pRequest.GetValueAt("4:11")
        // Optional demo marker: NTE|1||SIMULATE-LOST-REPLY discards the FHIR confirmation after commit
        Set simulateLost = (pRequest.GetValueAt("5:3")="SIMULATE-LOST-REPLY")
        If (pRequest.GetValueAt("1:9.3")'="ORU_R01") || (pRequest.GetValueAt("1:4")'="LAB-A") {
            Return $$$ERROR($$$GeneralError,"Expected an ORU_R01 from LAB-A")
        }
        If (mrn="") || (orderId="") || (subId="") || (code'="2823-3") || (pRequest.GetValueAt("4:2")'="NM") || (pRequest.GetValueAt("4:6.1")'="mmol/L") {
            Return $$$ERROR($$$GeneralError,"Expected a potassium result (2823-3, NM, mmol/L) with PID-3.1, OBR-3.1 and OBX-4")
        }
        If (event'="F") && (event'="C") {
            Return $$$ERROR($$$GeneralError,"Expected OBX-11 F or C")
        }
        If (event'=pRequest.GetValueAt("3:25")) || ((reading'?1.N1"."1.N) && (reading'?1.N)) {
            Return $$$ERROR($$$GeneralError,"Expected matching statuses and a nonnegative decimal")
        }

        $$$TRACE("HL7 in: patient MRN "_mrn_", filler order "_orderId_", test "_code_", value "_reading_" mmol/L, status "_event)
        Set observationId = orderId_"-"_code_"-"_subId
        Set reportSystem = "urn:example:lis:lab-a:report"
        Set observationSystem = "urn:example:lis:lab-a:observation"
        Set reportQuery = ..IdentifierQuery(reportSystem,orderId)
        Set observationQuery = ..IdentifierQuery(observationSystem,observationId)

        If event="F" {
            Set sc = ..EnsurePatient(mrn,pRequest.GetValueAt("2:5.1"),pRequest.GetValueAt("2:5.2"),.patientId)
            If $$$ISERR(sc) {
                Return sc
            }
            Set subject = "Patient/"_patientId
            Set observationURL = "urn:uuid:25825b97-fb97-4fc7-8933-68510cd5f676"
            Set observation = {"resourceType":"Observation","status":"final"}
            Set observation.identifier = [{"system":(observationSystem),"value":(observationId)}]
            Set observation.code = {"coding":[{"system":"http://loinc.org","code":(code)}]}
            Set observation.subject = {"reference":(subject)}
            Set observation.valueQuantity = {"unit":"mmol/L","system":"http://unitsofmeasure.org","code":"mmol/L"}
            Do observation.valueQuantity.%Set("value",+reading,"number")

            Set report = {"resourceType":"DiagnosticReport","status":"final"}
            Set report.identifier = [{"system":(reportSystem),"value":(orderId)}]
            Set report.code = {"coding":[{"system":"http://loinc.org","code":(code)}]}
            Set report.subject = {"reference":(subject)}
            Set report.result = [{"reference":(observationURL)}]

            Set observationEntry = {"fullUrl":(observationURL),"resource":(observation)}
            Set observationEntry.request = {"method":"POST","url":"Observation","ifNoneExist":(observationQuery)}
            Set reportEntry = {"resource":(report)}
            Set reportEntry.request = {"method":"POST","url":"DiagnosticReport","ifNoneExist":(reportQuery)}
        } Else {
            Set sc = ..FindPatient(mrn,.patientId)
            If $$$ISERR(sc) {
                Return sc
            }
            Set subject = "Patient/"_patientId
            Set sc = ..FindOne("Observation",observationQuery,.observation)
            If $$$ISERR(sc) {
                Return sc
            }
            Set sc = ..FindOne("DiagnosticReport",reportQuery,.report)
            If $$$ISERR(sc) {
                Return sc
            }

            Set observationPath = "Observation/"_observation.id
            If (observation.subject.reference'=subject) || (report.subject.reference'=subject) || (report.result.%Get(0).reference'=observationPath) {
                Return $$$ERROR($$$GeneralError,"Patient or result reference does not match the demo")
            }
            If (observation.status="corrected") && (report.status="corrected") && (observation.valueQuantity.value=+reading) {
                Set pResponse = ..AppAck(pRequest)
                $$$LOGINFO("Correction already applied")
                Return $$$OK
            }
            If (observation.status'="final") || (report.status'="final") {
                Return $$$ERROR($$$GeneralError,"Demo accepts one correction to a final result")
            }

            Set observation.status = "corrected"
            Do observation.valueQuantity.%Set("value",+reading,"number")
            Set report.status = "corrected"
            Set observationEntry = ..UpdateEntry(observation)
            Set reportEntry = ..UpdateEntry(report)
        }

        $$$TRACE("FHIR out: transaction Bundle with "_$Select(event="F":"conditional creates (If-None-Exist)",1:"versioned updates (If-Match)")_" for "_observationId)
        Set transaction = {"resourceType":"Bundle","type":"transaction","entry":[(observationEntry),(reportEntry)]}
        Set request = ##class(Demo.FHIR.Request).%New()
        Set request.Method = "POST"
        Set request.Body = transaction.%ToJSON()
        Set request.SimulateLostReply = simulateLost
        Set sc = ..SendRequestSync(..TargetConfigName,request,.fhirResponse)
        If $$$ISERR(sc) {
            Return sc
        }
        Set reply = {}.%FromJSON(fhirResponse.Body)
        If (reply.resourceType'="Bundle") || (reply.type'="transaction-response") || (reply.entry.%Size()'=2) {
            Return $$$ERROR($$$GeneralError,"Expected a two-entry transaction-response Bundle")
        }
        Set obsStatus = reply.entry.%Get(0).response.status
        Set reportStatus = reply.entry.%Get(1).response.status
        If ($Extract(obsStatus,1)'="2") || ($Extract(reportStatus,1)'="2") {
            Return $$$ERROR($$$GeneralError,"Unexpected transaction entry status")
        }

        Set summary = "FHIR transaction HTTP 200 | Observation "_obsStatus_" | DiagnosticReport "_reportStatus
        $$$LOGINFO(summary)
        // The HL7 service needs an HL7 reply (an application ACK) from the process
        Set pResponse = ..AppAck(pRequest)
        Return $$$OK
    } Catch ex {
        Return ex.AsStatus()
    }
}

/// Find the Patient by MRN; error if there is not exactly one.
Method FindPatient(pMrn As %String, Output pPatientId As %String) As %Status
{
    Set pPatientId = ""
    Set request = ##class(Demo.FHIR.Request).%New()
    Set request.Method = "GET"
    Set request.Path = "Patient?"_..IdentifierQuery("urn:example:demo:mrn",pMrn)_"&_count=2"
    Set sc = ..SendRequestSync(..TargetConfigName,request,.fhirResponse)
    If $$$ISERR(sc) {
        Return sc
    }
    Set result = {}.%FromJSON(fhirResponse.Body)
    If '$IsObject(result.entry) || (result.entry.%Size()=0) {
        Return $$$OK
    }
    If result.entry.%Size()>1 {
        Return $$$ERROR($$$GeneralError,"Several Patients share MRN "_pMrn)
    }
    Set pPatientId = result.entry.%Get(0).resource.id
    Return $$$OK
}

/// Resolve the Patient by MRN, creating a synthetic one when it does not exist yet.
Method EnsurePatient(pMrn As %String, pFamily As %String, pGiven As %String, Output pPatientId As %String) As %Status
{
    Set sc = ..FindPatient(pMrn,.pPatientId)
    If $$$ISERR(sc) || (pPatientId'="") {
        Return sc
    }
    Set patient = {"resourceType":"Patient"}
    Set patient.identifier = [{"system":"urn:example:demo:mrn","value":(pMrn)}]
    Set patient.name = [{"family":(pFamily),"given":[(pGiven)]}]
    Set request = ##class(Demo.FHIR.Request).%New()
    Set request.Method = "POST"
    Set request.Path = "Patient"
    Set request.Body = patient.%ToJSON()
    Set sc = ..SendRequestSync(..TargetConfigName,request,.fhirResponse)
    If $$$ISERR(sc) {
        Return sc
    }
    Set sc = ..FindPatient(pMrn,.pPatientId)
    If $$$ISOK(sc) && (pPatientId="") {
        Set sc = $$$ERROR($$$GeneralError,"Patient "_pMrn_" was not created")
    }
    Return sc
}

Method IdentifierQuery(pSystem As %String, pValue As %String) As %String
{
    Return "identifier="_$ZConvert(pSystem_"|"_pValue,"O","URL")
}

/// Search the server for exactly one resource with the business identifier.
Method FindOne(pType As %String, pQuery As %String, Output pResource As %DynamicObject) As %Status
{
    Set request = ##class(Demo.FHIR.Request).%New()
    Set request.Method = "GET"
    Set request.Path = pType_"?"_pQuery_"&_count=2"
    Set sc = ..SendRequestSync(..TargetConfigName,request,.fhirResponse)
    If $$$ISERR(sc) {
        Return sc
    }
    Set result = {}.%FromJSON(fhirResponse.Body)
    If (result.resourceType'="Bundle") || (result.type'="searchset") || ('$IsObject(result.entry)) {
        Return $$$ERROR($$$GeneralError,"Expected one match for "_pType)
    }
    If result.entry.%Size()'=1 {
        Return $$$ERROR($$$GeneralError,"Expected exactly one match for "_pType)
    }
    Set hasNext = 0
    If $IsObject(result.link) {
        For index=0:1:(result.link.%Size()-1) {
            If result.link.%Get(index).relation="next" {
                Set hasNext = 1
            }
        }
    }
    If hasNext {
        Return $$$ERROR($$$GeneralError,"Additional matches possible for "_pType)
    }
    Set pResource = result.entry.%Get(0).resource
    If (pResource.resourceType'=pType) || (pResource.id="") || ('$IsObject(pResource.meta)) {
        Return $$$ERROR($$$GeneralError,"Missing identity or metadata for "_pType)
    }
    If pResource.meta.versionId="" {
        Return $$$ERROR($$$GeneralError,"Missing resource version for "_pType)
    }
    Return $$$OK
}

Method UpdateEntry(pResource As %DynamicObject) As %DynamicObject
{
    Set path = pResource.resourceType_"/"_pResource.id
    Set etag = "W/"_$Char(34)_pResource.meta.versionId_$Char(34)
    Return {"resource":(pResource),"request":{"method":"PUT","url":(path),"ifMatch":(etag)}}
}

/// Application acknowledgment (ACK with MSA|AA|<control id>) returned to LabTcpIn once the FHIR transaction is done
ClassMethod AppAck(pRequest As EnsLib.HL7.Message) As EnsLib.HL7.Message
{
    Set ack = pRequest.NewReplyDocument()
    Do ack.SetValueAt("AA","MSA:1")
    Do ack.SetValueAt(pRequest.GetValueAt("MSH:10"),"MSA:2")
    Return ack
}

}
```
