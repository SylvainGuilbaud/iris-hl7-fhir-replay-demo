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
