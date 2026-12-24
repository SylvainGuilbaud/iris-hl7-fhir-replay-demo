/// Small REST API used by the demo UI: GET /api/demo/last-session returns the Visual Trace session id
/// of the most recent message received by LabTcpIn.
Class Demo.FHIR.API Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/last-session" Method="GET" Call="LastSession"/>
</Routes>
}

ClassMethod LastSession() As %Status
{
    Set sessionId = ""
    // walk back through the newest message headers until one comes from the TCP service
    Set id = $Order(^Ens.MessageHeaderD(""),-1)
    For i=1:1:200 {
        Quit:id=""
        Set header = ##class(Ens.MessageHeader).%OpenId(id)
        If $IsObject(header) && (header.SourceConfigName="LabTcpIn") {
            Set sessionId = header.SessionId
            Quit
        }
        Set id = $Order(^Ens.MessageHeaderD(id),-1)
    }
    Write {"sessionId":(sessionId)}.%ToJSON()
    Return $$$OK
}

}
