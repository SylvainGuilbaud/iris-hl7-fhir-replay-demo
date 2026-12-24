# HL7 to FHIR Replay and Correction on IRIS for Health

A synthetic laboratory interface for InterSystems Open Exchange. A final HL7 v2 ORU message reports potassium at **4.2 mmol/L**. The IRIS for Health FHIR repository commits the transaction, then the demo business operation discards the confirmation. An identical resend exercises conditional create. A corrected ORU changes the value to **4.6 mmol/L** using version-aware updates to the existing observation and report.

## Start the demo

You need Docker with Compose v2 and Python 3.9 or later. Clone [the GitHub repository](https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo) or unpack the source archive, then run these commands from the repository root.

```bash
docker compose build --pull
docker compose up -d --wait --wait-timeout 300
python3 tests/e2e.py
```

The build pulls `intersystemsdc/irishealth-community:latest-preview`. The app creates an interoperability-enabled `FHIRDEMO` namespace, a FHIR R4 repository at `/replay/fhir/r4`, and one synthetic patient. The production starts automatically and reads fixtures from its local inbox. The test drives it through Docker Compose and queries the repository from inside IRIS.

The Management Portal is published on [localhost:52773](http://127.0.0.1:52773/csp/sys/UtilHome.csp) if the selected image includes the local web listener. Use your instance credentials and select namespace `FHIRDEMO`. Open **Interoperability → View → Messages** and use **Visual Trace** to follow `LabFileIn` → `LabFHIR`. The Event Log shows the injected loss and subsequent transaction outcomes. The test uses the documented local FHIR REST client, so it can also run without an HTTP listener or changes to the endpoint's authentication.

The developer preview tag moves. To use a resolved image, set `IRIS_IMAGE` to an image reference with the digest before building. The test prints the installed IRIS version.

```bash
docker buildx imagetools inspect intersystemsdc/irishealth-community:latest-preview
```

## Expected test results

| Delivery | FHIR behavior | Result after delivery |
| --- | --- | --- |
| Original | Two conditional creates commit. The operation discards confirmation after commit. | One report and one observation, both final, value 4.2 |
| Identical replay | Both conditional creates match. | Same IDs and versions, value 4.2 |
| Corrected ORU | Two instance `PUT` entries carry `ifMatch` and commit together. | Same IDs, new versions, both corrected, value 4.6 |
| Original replay after correction | Both conditional creates match. | Corrected state and versions preserved |
| Identical correction replay | The operation detects the correction already applied. | Corrected state and versions preserved |

The test chooses a new filler order each run. Its two original replays have the same HL7 bytes as the first submission. It verifies the business operation outcome, resource counts, logical IDs, version IDs, observation value and report reference.

## How it works

- `EnsLib.HL7.Service.FileService` reads each CRLF-delimited fixture and sends the parsed HL7 message to `Demo.FHIR.LabPublisher`.
- `LabPublisher` derives report and observation identifiers from the lab, filler order, test code and observation sub-ID. The original creates a FHIR transaction Bundle with `ifNoneExist` and a temporary observation reference. The correction looks up the current resources and submits a second transaction.
- `Demo.FHIR.Store` sends the bundles through the in-process FHIR REST client to the installed IRIS FHIR repository. The article uses an HTTP hop to illustrate the same FHIR interactions. The demo injects a post-commit confirmation loss inside the business operation.
- The demo targets a single OBR and OBX and one correction. It uses synthetic data and a lab-specific identifier system.

To inspect the startup log, run `docker compose logs iris`. To stop and remove the demo container, run `docker compose down`. The repository data lives in the demo container and is removed with it.

[IRIS for Health FHIR server installation](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=HXFHIRINS_server_install_new) · [FHIR R4 HTTP API](https://hl7.org/fhir/R4/http.html) · [Community Edition preview image](https://hub.docker.com/r/intersystemsdc/irishealth-community/tags)
