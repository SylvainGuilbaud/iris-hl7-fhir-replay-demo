Include %occStatus

Class Demo.FHIR.Demo
{
ClassMethod Arm(pOrder As %String)
{
    Set ^DemoFHIR("discard",pOrder) = 1
    Write !,"FHIR_DEMO_JSON {}",!
}

ClassMethod Snapshot(pOrder As %String)
{
    Try {
        Set sc = ##class(Demo.FHIR.Store).Find("Observation",##class(Demo.FHIR.Store).ObservationQuery(pOrder),.observations)
        If $$$ISERR(sc) {
            Do $SYSTEM.Status.DisplayError(sc)
            Return
        }
        Set sc = ##class(Demo.FHIR.Store).Find("DiagnosticReport",##class(Demo.FHIR.Store).ReportQuery(pOrder),.reports)
        If $$$ISERR(sc) {
            Do $SYSTEM.Status.DisplayError(sc)
            Return
        }
        Set rawEvent = $Get(^DemoFHIR("event",pOrder))
        Set result = {"observations":(observations),"reports":(reports),"event":{}}
        If rawEvent'="" { Set result.event = {}.%FromJSON(rawEvent) }
        Write !,"FHIR_DEMO_JSON ",result.%ToJSON(),!
    } Catch ex {
        Do $SYSTEM.Status.DisplayError(ex.AsStatus())
    }
}
}
