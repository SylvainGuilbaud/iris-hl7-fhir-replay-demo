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
