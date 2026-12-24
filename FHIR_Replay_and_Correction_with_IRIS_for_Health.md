# The FHIR Server Saved It. Your Interface Timed Out. Now What?

*A hands-on HL7 v2 to FHIR R4 lab-result demo for InterSystems Health Connect, built on IRIS for Health Community Edition*

The lab sends a final potassium result of **4.2 mmol/L**. IRIS for Health submits a FHIR transaction. The receiving server commits it, but the sending workflow loses the confirmation. The lab resends the original HL7 message. Later, it sends a correction with a value of **4.6 mmol/L**.

Both messages take the same route through the interoperability production. They need different write behavior at the destination. The replay should find the existing report and observation. The correction should update those same resources together.

In this demo, an interoperability production in InterSystems IRIS for Health Community Edition reads two synthetic HL7 v2 messages and sends them to a FHIR R4 repository. You can run both in one Community Edition instance and compare the resources after each submission. [Deploy and Explore Community Editions](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=ACLOUD)

## Health Connect, IRIS for Health and this demo

The interoperability production in this article is the kind of integration engine that [InterSystems Health Connect](https://www.intersystems.com/products/health-connect/) provides: business services, operations, message queues, Visual Trace and an Event Log, with HL7 v2 and FHIR R4 support. The same production classes (`EnsLib.HL7.Service.FileService`, `Ens.BusinessOperation`) and FHIR server run on InterSystems IRIS for Health, which includes the Health Connect interoperability capabilities.

The companion demo ([source on GitHub](https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo)) is built on **InterSystems IRIS for Health Community Edition**, for demonstration purposes only. Community Edition is free and runs in a single container, so you can reproduce everything here without a license. It is not a production deployment: the sample uses a synthetic patient, a local-only FHIR endpoint, a demo user with a published password and a developer-preview image. A real Health Connect deployment adds the controls the demo leaves out: proper authentication and TLS, mirroring or other high-availability options, and an agreed identifier policy with each sender.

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
| `PID-3.1` | `P1001` identifies the synthetic patient. In the demo, you bind this source ID to an existing FHIR `Patient` through the operation settings. |
| `OBR-3.1` | `F0001` is the filler order number. It becomes the report’s business identifier within a lab-specific identifier system. |
| `OBX-3.1` and `OBX-4` | The observation identifier is `F0001-2823-3-1`, composed of the filler order, test code, and observation sub-ID. |
| `OBX-5` and `OBX-6` | The observation value is a JSON number with a UCUM unit. |
| `OBR-25` and `OBX-11` | The fixture uses `F` for the final report and result and `C` for the correction. |

The identifier systems include `lab-a` so another lab can use the same local order number without matching this report. For a real feed, agree with the LIS team on which fields remain stable across retransmissions and corrections, especially when an order contains repeated tests or several results. This sample maps one OBR and one OBX and uses a pre-resolved patient.

## Build the FHIR transaction

The final result creates one `Observation` and one `DiagnosticReport`. The example assumes that the existing synthetic patient’s FHIR logical ID is `demo-patient`. Substitute your server’s ID in the operation settings.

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

### 1. Prepare the receiving endpoint

**Shortcut:** the [companion repository](https://github.com/SylvainGuilbaud/iris-hl7-fhir-replay-demo) contains a `docker-compose.yml`, a `merge.cpf` (keeps the `_SYSTEM` and `SuperUser` default passwords from expiring, so the Management Portal never forces a password change), the production setup, the fixtures and a `scripts/run_demo.sh` that plays the whole scenario. `docker compose up -d`, then `scripts/setup.sh`, then `scripts/run_demo.sh`. The rest of this article walks through the same steps by hand.

Pull the IRIS for Health Community Edition developer preview from the InterSystems Developer Community repository on Docker Hub. [Image tags](https://hub.docker.com/r/intersystemsdc/irishealth-community/tags)

```bash
docker pull containers.intersystems.com/intersystems/irishealth-community:latest-preview
```

Use the same image reference in Docker Compose. The `latest-preview` tag tracks developer preview builds and can change between runs. Record the image digest alongside the demo results so readers can identify the build you tested.

Start the container and open **Health → FHIR** in the Management Portal and use an existing sandbox R4 endpoint or install an R4 server with the Resource Repository. Note the endpoint path and the port used by the web server or Web Gateway. [Installing a FHIR server](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=HXFHIRINS_server_install_new)

For this demo, use a private, local-only endpoint with password authentication and a dedicated least-privilege user (`fhirdemo`, read/write on the demo namespace and FHIR repository databases only). Do not open the endpoint to unauthenticated users. If the production and the receiving web listener run inside the same container, the operation can reach that listener at `127.0.0.1` and its container port. If you use a separate Web Gateway container, use its service name and internal port. For shell requests from your laptop, use the published host port. Create a synthetic patient and note its FHIR logical ID. Submit the following payload to `POST [base]/Patient` with `Content-Type: application/fhir+json` and use the ID from the `Location` response header.

```json
{
  "resourceType": "Patient",
  "identifier": [{"system": "urn:example:demo:mrn", "value": "P1001"}],
  "name": [{"family": "Example", "given": ["Taylor"]}]
}
```

Check `GET [base]/metadata` for transaction support, conditional create and identifier search on `Observation` and `DiagnosticReport`, and version-aware updates. The demo reads full resources from a search result and needs `meta.versionId` for both. Start with a sandbox that has no report or observation with the demo identifiers. [FHIR R4 CapabilityStatement](https://hl7.org/fhir/R4/capabilitystatement.html)

### 2. Configure a two-host production

Save the operation in the appendix as `Demo.FHIR.LabPublisher.cls` and compile it in an interoperability-enabled IRIS for Health namespace. In the Management Portal, open **Interoperability → Configure → Production** for that namespace and add these two hosts.

| Host | Class | Settings |
| --- | --- | --- |
| `LabFileIn` | `EnsLib.HL7.Service.FileService` | **File Path** = a writable inbound directory inside the IRIS for Health container. **File Spec** = `*.hl7`. **Target Config Names** = `LabFHIR`. **Ack Mode** = **Never**. These fixtures use the file service’s default CRLF segment terminator. |
| `LabFHIR` | `Demo.FHIR.LabPublisher` | **FHIRHost** = the receiving web listener’s hostname from inside the IRIS container. **FHIRPort** = its internal HTTP port. **FHIRPath** = the FHIR base path, starting with `/` and without a trailing slash. **PatientId** = the synthetic patient’s FHIR ID. **FHIRUser** and **FHIRPassword** = the dedicated demo user’s credentials (sent as HTTP Basic). **SimulateLostReply** = true for the first run. |

Enable both hosts and start the production. The operation reads the HL7 message, builds the transaction and posts it directly so the FHIR request and response handling stay visible in one class. [IRIS for Health HL7 FileService class](https://docs.intersystems.com/irisforhealthlatest/csp/documatic/%25CSP.Documatic.cls?CLASSNAME=EnsLib.HL7.Service.FileService&LIBRARY=ENSLIB) · [IRIS for Health business operations](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=EGDV_busop)

Keep your original copy of each fixture outside the watched directory. If your editor saves LF line endings, normalize them before delivery. This example writes a temporary file in the inbound directory and renames it once the write is complete. Run it against the watched directory. If you run it on your laptop, use the host side of the bind mount that maps to the production’s File Path.

```python
from pathlib import Path

def drop(source, inbound, filename):
    target = Path(inbound) / filename
    staging = target.with_suffix(".tmp")
    lines = Path(source).read_bytes().splitlines()
    staging.write_bytes(b"\r\n".join(lines) + b"\r\n")
    staging.replace(target)

drop("original.hl7", "/path/to/inbound", "01-original.hl7")
```

### 3. Submit the first message and simulate a lost confirmation

With **SimulateLostReply** enabled, drop the original message once. Open **Interoperability → View → Messages**, locate the `LabFileIn` session, and open **Visual Trace** to confirm delivery to `LabFHIR`. In the production Event Log, look for the transaction summary showing HTTP `200` with `201` for each entry, followed by the simulated error. The operation injects that error after reading the successful transaction response. This gives you a repeatable committed-but-unconfirmed outcome without arranging a network timeout. [IRIS for Health Visual Trace](https://docs.intersystems.com/irisforhealthlatest/csp/docbook/DocBook.UI.Page.cls?KEY=EMONITOR_message_trace)

Search the destination for both business identifiers. Record each resource’s `id`, `meta.versionId` and status, along with the observation value and the report’s result reference. This shell example uses `curl` and `jq`.

```bash
FHIR_BASE='http://localhost:52773/fhir/r4'  # Use your actual published port and path.
OBS_TOKEN='urn:example:lis:lab-a:observation|F0001-2823-3-1'
REPORT_TOKEN='urn:example:lis:lab-a:report|F0001'

show_result() {
  curl -fsSG -u 'fhirdemo:fhirdemo-pw' -H 'Accept: application/fhir+json' "$FHIR_BASE/$1" \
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

Set **SimulateLostReply** to false and apply the operation setting before sending another file. Repeat the drop command with the original file and a new filename such as `02-replay.hl7`. Keep the original contents, including `MSH-10`.

Look for HTTP `200` on the transaction and `200` on each conditional-create entry. Run the same FHIR searches. You should still see one report and one observation with their original logical IDs and versions. The value should still be `4.2`, and the report should still reference the same observation. [FHIR R4 conditional create](https://hl7.org/fhir/R4/http.html#ccreate)

### 5. Deliver the correction

Save this as `corrected.hl7`. It changes `MSH-10`, the message and report timestamps, the result value, and the two result statuses. The patient, filler order, test code and observation sub-ID stay the same.

```hl7
MSH|^~\&|LIS|LAB-A|IRISHEALTH|DEMO|20261223110000+0000||ORU^R01^ORU_R01|MSG-002|P|2.5.1
PID|1||P1001^^^DEMO-MRN^MR||Example^Taylor
OBR|1|P0001^EHR|F0001^LIS|2823-3^Potassium^LN|||20261223101500+0000|||||||||||||||20261223110000+0000|||C
OBX|1|NM|2823-3^Potassium^LN|1|4.6|mmol/L^millimole per liter^UCUM|||||C
```

Use the same drop function with `corrected.hl7` and `03-correction.hl7`. The operation finds exactly one existing resource per business identifier, checks their patient and result linkage, and edits the retrieved resources. It sends a transaction with two instance-level `PUT` entries. Each entry carries the version it read in `request.ifMatch`. For example, if the server returned observation ID `obs-17` and version `v1`, that entry’s request would look like this.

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

## Appendix · IRIS for Health business operation

The class handles the two fixtures and one correction. It uses positional HL7 paths because both messages use the same four-segment layout. For the correction check, the sample expects relative FHIR references such as `Observation/123` and `Patient/456` when reading the stored resources.

```objectscript
Class Demo.FHIR.LabPublisher Extends Ens.BusinessOperation
{
Parameter INVOCATION = "Queue";
Parameter SETTINGS = "FHIRHost:Basic,FHIRPort:Basic,FHIRPath:Basic,PatientId:Basic,FHIRUser:Basic,FHIRPassword:Basic,SimulateLostReply:Basic";

Property FHIRHost As %String;
Property FHIRPort As %Integer [ InitialExpression = 8080 ];
Property FHIRPath As %String [ InitialExpression = "/fhir/r4" ];
Property PatientId As %String;
Property FHIRUser As %String;
Property FHIRPassword As %String;
Property SimulateLostReply As %Boolean [ InitialExpression = 0 ];

XData MessageMap
{
<MapItems>
  <MapItem MessageType="EnsLib.HL7.Message">
    <Method>Publish</Method>
  </MapItem>
</MapItems>
}

Method Publish(pHL7 As EnsLib.HL7.Message, Output pResponse As Ens.StringResponse) As %Status
{
    Try {
        Set orderId = pHL7.GetValueAt("3:3.1")
        Set code = pHL7.GetValueAt("4:3.1")
        Set subId = pHL7.GetValueAt("4:4")
        Set reading = pHL7.GetValueAt("4:5")
        Set event = pHL7.GetValueAt("4:11")
        If (pHL7.GetValueAt("1:9.3")'="ORU_R01") || (pHL7.GetValueAt("1:4")'="LAB-A") || (pHL7.GetValueAt("2:3.1")'="P1001") {
            Return $$$ERROR($$$GeneralError,"Expected the LAB-A ORU_R01 fixture for P1001")
        }
        If (orderId'="F0001") || (code'="2823-3") || (subId'="1") || (pHL7.GetValueAt("4:2")'="NM") || (pHL7.GetValueAt("4:6.1")'="mmol/L") {
            Return $$$ERROR($$$GeneralError,"Unexpected lab fixture")
        }
        If (event'="F") && (event'="C") {
            Return $$$ERROR($$$GeneralError,"Expected OBX-11 F or C")
        }
        If (event'=pHL7.GetValueAt("3:25")) || ((reading'?1.N1"."1.N) && (reading'?1.N)) {
            Return $$$ERROR($$$GeneralError,"Expected matching statuses and a nonnegative decimal")
        }
        If (..PatientId="") || (..FHIRHost="") {
            Return $$$ERROR($$$GeneralError,"Configure PatientId and FHIRHost")
        }

        Set subject = "Patient/"_..PatientId
        Set observationId = orderId_"-"_code_"-"_subId
        Set reportSystem = "urn:example:lis:lab-a:report"
        Set observationSystem = "urn:example:lis:lab-a:observation"
        Set reportQuery = ..IdentifierQuery(reportSystem,orderId)
        Set observationQuery = ..IdentifierQuery(observationSystem,observationId)

        If event="F" {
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
                Set pResponse = ##class(Ens.StringResponse).%New("Correction already applied")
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

        Set transaction = {"resourceType":"Bundle","type":"transaction","entry":[(observationEntry),(reportEntry)]}
        Set sc = ..Exchange(..FHIRPath,transaction,.reply)
        If $$$ISERR(sc) {
            Return sc
        }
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
        If ..SimulateLostReply {
            Return $$$ERROR($$$GeneralError,"Demo: FHIR committed; confirmation discarded")
        }
        Set pResponse = ##class(Ens.StringResponse).%New(summary)
        Return $$$OK
    } Catch ex {
        Return ex.AsStatus()
    }
}

Method IdentifierQuery(pSystem As %String, pValue As %String) As %String
{
    Return "identifier="_$ZConvert(pSystem_"|"_pValue,"O","URL")
}

Method FindOne(pType As %String, pQuery As %String, Output pResource As %DynamicObject) As %Status
{
    Set path = ..FHIRPath_"/"_pType_"?"_pQuery_"&_count=2"
    Set sc = ..Exchange(path,"",.result)
    If $$$ISERR(sc) { Return sc }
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

Method Exchange(pPath As %String, pBody As %DynamicObject, Output pResult As %DynamicObject) As %Status
{
    Set http = ##class(%Net.HttpRequest).%New()
    Set http.Server = ..FHIRHost
    Set http.Port = ..FHIRPort
    Set http.Timeout = 10
    If ..FHIRUser'="" {
        Set http.Username = ..FHIRUser
        Set http.Password = ..FHIRPassword
    }
    Do http.SetHeader("Accept","application/fhir+json")
    If $IsObject(pBody) {
        Set http.ContentType = "application/fhir+json"
        Do pBody.%ToJSON(http.EntityBody)
        Set sc = http.Post(pPath)
    } Else {
        Set sc = http.Get(pPath)
    }
    If $$$ISERR(sc) { Return sc }
    If http.HttpResponse.StatusCode'=200 {
        Return $$$ERROR($$$GeneralError,"FHIR HTTP "_http.HttpResponse.StatusCode)
    }
    Set pResult = {}.%FromJSON(http.HttpResponse.Data)
    Return $$$OK
}
}

```
