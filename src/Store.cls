Include %occStatus

Class Demo.FHIR.Store
{
ClassMethod Client() As HS.FHIRServer.RestClient.FHIRService
{
    Set client = ##class(HS.FHIRServer.RestClient.FHIRService).CreateInstance("/replay/fhir/r4")
    Do client.SetRequestFormat("JSON")
    Do client.SetResponseFormat("JSON")
    Quit client
}

ClassMethod SeedPatient() As %Status
{
    Set patient = {"resourceType":"Patient","identifier":[{"system":"urn:example:demo:mrn","value":"P1001"}],"name":[{"family":"Example","given":["Taylor"]}]}
    Set client = ..Client()
    Set response = client.ConditionalCreate("Patient",patient,..Token("urn:example:demo:mrn","P1001"))
    If ((+response.Status)'=200) && ((+response.Status)'=201) {
        Quit $$$ERROR($$$GeneralError,"Seed patient: "_response.Status)
    }
    Set sc = ..Find("Patient",..Token("urn:example:demo:mrn","P1001"),.matches)
    If $$$ISERR(sc) { Quit sc }
    If matches.%Size()'=1 { Quit $$$ERROR($$$GeneralError,"Expected one demo patient") }
    Set ^DemoFHIR("patient") = matches.%Get(0).id
    Quit $$$OK
}

ClassMethod Token(pSystem As %String,pValue As %String) As %String
{
    Quit "identifier="_$ZConvert(pSystem_"|"_pValue,"O","URL")
}

ClassMethod ReportQuery(pOrder As %String) As %String
{
    Quit ..Token("urn:example:lis:lab-a:report",pOrder)
}

ClassMethod ObservationQuery(pOrder As %String) As %String
{
    Quit ..Token("urn:example:lis:lab-a:observation",pOrder_"-2823-3-1")
}

ClassMethod Find(pType As %String,pQuery As %String,Output pMatches As %DynamicArray) As %Status
{
    Set client = ..Client()
    Set response = client.Search("GET",pType,"","",pQuery_"&_count=2")
    If (+response.Status)'=200 { Quit $$$ERROR($$$GeneralError,"FHIR search: "_response.Status) }
    Set result = response.Json
    If result.type'="searchset" { Quit $$$ERROR($$$GeneralError,"Expected a searchset") }
    Set pMatches = []
    If $IsObject(result.link) {
        For index=0:1:(result.link.%Size()-1) {
            If result.link.%Get(index).relation="next" {
                Return $$$ERROR($$$GeneralError,"Search has another page")
            }
        }
    }
    If $IsObject(result.entry) {
        For index=0:1:(result.entry.%Size()-1) {
            Set entry = result.entry.%Get(index)
            If entry.resource.resourceType=pType { Do pMatches.%Push(entry.resource) }
        }
    }
    Quit $$$OK
}

ClassMethod FindOne(pType As %String,pQuery As %String,Output pResource As %DynamicObject) As %Status
{
    Set sc = ..Find(pType,pQuery,.matches)
    If $$$ISERR(sc) { Quit sc }
    If matches.%Size()'=1 { Quit $$$ERROR($$$GeneralError,"Expected exactly one "_pType) }
    Set pResource = matches.%Get(0)
    If (pResource.id="") || ('$IsObject(pResource.meta)) {
        Quit $$$ERROR($$$GeneralError,"Missing identity or metadata for "_pType)
    }
    If pResource.meta.versionId="" {
        Quit $$$ERROR($$$GeneralError,"Missing version for "_pType)
    }
    Quit $$$OK
}

ClassMethod Submit(pBundle As %DynamicObject,Output pResult As %DynamicObject) As %Status
{
    Set client = ..Client()
    Set response = client.Batch(pBundle)
    If (+response.Status)'=200 {
        Quit $$$ERROR($$$GeneralError,"FHIR transaction: "_response.Status)
    }
    Set pResult = response.Json
    If '$IsObject(pResult) { Quit $$$ERROR($$$GeneralError,"Missing transaction response") }
    Quit $$$OK
}
}
