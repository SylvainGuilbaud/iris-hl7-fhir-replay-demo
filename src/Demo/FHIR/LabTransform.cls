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
