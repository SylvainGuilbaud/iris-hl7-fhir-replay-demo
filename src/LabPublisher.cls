Include %occStatus

Class Demo.FHIR.LabPublisher Extends Ens.BusinessOperation
{
Parameter INVOCATION = "Queue";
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
    Set orderId = ""
    Try {
        Set orderId = pHL7.GetValueAt("3:3.1")
        Set code = pHL7.GetValueAt("4:3.1")
        Set subId = pHL7.GetValueAt("4:4")
        Set reading = pHL7.GetValueAt("4:5")
        Set event = pHL7.GetValueAt("4:11")
        If (pHL7.GetValueAt("1:9.3")'="ORU_R01") || (pHL7.GetValueAt("1:4")'="LAB-A") || (pHL7.GetValueAt("2:3.1")'="P1001") {
            Return $$$ERROR($$$GeneralError,"Expected the LAB-A ORU_R01 fixture for P1001")
        }
        If (orderId'?1"F"1.12N) || (code'="2823-3") || (subId'="1") || (pHL7.GetValueAt("4:2")'="NM") || (pHL7.GetValueAt("4:6.1")'="mmol/L") {
            Return $$$ERROR($$$GeneralError,"Unexpected lab fixture")
        }
        If (event'="F") && (event'="C") {
            Return $$$ERROR($$$GeneralError,"Expected OBX-11 F or C")
        }
        If (event'=pHL7.GetValueAt("3:25")) || ((reading'?1.N1"."1.N) && (reading'?1.N)) {
            Return $$$ERROR($$$GeneralError,"Expected matching statuses and a nonnegative decimal")
        }
        Set patientId = $Get(^DemoFHIR("patient"))
        If patientId="" {
            Return $$$ERROR($$$GeneralError,"Demo patient has not been seeded")
        }

        Set subject = "Patient/"_patientId
        Set observationId = orderId_"-"_code_"-"_subId
        Set reportSystem = "urn:example:lis:lab-a:report"
        Set observationSystem = "urn:example:lis:lab-a:observation"
        Set reportQuery = ##class(Demo.FHIR.Store).ReportQuery(orderId)
        Set observationQuery = ##class(Demo.FHIR.Store).ObservationQuery(orderId)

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
            Set sc = ##class(Demo.FHIR.Store).FindOne("Observation",observationQuery,.observation)
            If $$$ISERR(sc) {
                Return sc
            }
            Set sc = ##class(Demo.FHIR.Store).FindOne("DiagnosticReport",reportQuery,.report)
            If $$$ISERR(sc) {
                Return sc
            }

            Set observationPath = "Observation/"_observation.id
            If ('..SameReference(observation.subject.reference,subject)) || ('..SameReference(report.subject.reference,subject)) || ('..SameReference(report.result.%Get(0).reference,observationPath)) {
                Return $$$ERROR($$$GeneralError,"Patient or result reference does not match the demo")
            }
            If (observation.status="corrected") && (report.status="corrected") && (observation.valueQuantity.value=+reading) {
                Set pResponse = ##class(Ens.StringResponse).%New("Correction already applied")
                Do ..Record(orderId,"already-corrected","","")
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
        Set sc = ##class(Demo.FHIR.Store).Submit(transaction,.reply)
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
        If (event="F") && $Get(^DemoFHIR("discard",orderId)) {
            Kill ^DemoFHIR("discard",orderId)
            Do ..Record(orderId,"confirmation-discarded",obsStatus,reportStatus)
            Return $$$ERROR($$$GeneralError,"Demo: FHIR committed; confirmation discarded")
        }
        Do ..Record(orderId,"confirmed",obsStatus,reportStatus)
        Set pResponse = ##class(Ens.StringResponse).%New(summary)
        Return $$$OK
    } Catch ex {
        If orderId?1"F"1.12N { Do ..Record(orderId,"failed","","") }
        Return ex.AsStatus()
    }
}

Method UpdateEntry(pResource As %DynamicObject) As %DynamicObject
{
    Set path = pResource.resourceType_"/"_pResource.id
    Set etag = "W/"_$Char(34)_pResource.meta.versionId_$Char(34)
    Quit {"resource":(pResource),"request":{"method":"PUT","url":(path),"ifMatch":(etag)}}
}

Method SameReference(pReference As %String,pRelative As %String) As %Boolean
{
    If pReference=pRelative { Quit 1 }
    If ($Extract(pReference,1,7)'="http://") && ($Extract(pReference,1,8)'="https://") {
        Quit 0
    }
    Quit $Extract(pReference,$Length(pReference)-$Length(pRelative),*)=("/"_pRelative)
}

Method Record(pOrder As %String,pOutcome As %String,pObservationStatus As %String,pReportStatus As %String)
{
    Set serial = $Increment(^DemoFHIR("serial",pOrder))
    Set entry = {"serial":(serial),"outcome":(pOutcome),"observationStatus":(pObservationStatus),"reportStatus":(pReportStatus)}
    Set ^DemoFHIR("event",pOrder) = entry.%ToJSON()
}
}
