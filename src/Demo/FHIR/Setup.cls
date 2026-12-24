/// One-shot setup: FHIR R4 server, synthetic patient, and the two-host production.
Class Demo.FHIR.Setup
{

Parameter USER = "fhirdemo";

Parameter PASS = "fhirdemo-pw";

ClassMethod Run() As %Status
{
    Set ns = "DEMO"
    Set appKey = "/fhir/r4"
    Try {
        New $NAMESPACE
        Set $NAMESPACE = "HSLIB"
        If '##class(%SYS.Namespace).Exists(ns) {
            Do ##class(HS.Util.Installer.Foundation).Install(ns)
        }
        Set $NAMESPACE = ns
        Set sc = $System.OBJ.LoadDir("/demo/src","ck",,1)
        If $$$ISERR(sc) Return sc

        // FHIR R4 server (idempotent)
        If '##class(HS.FHIRServer.ServiceAdmin).EndpointExists(appKey) {
            Set strategyClass = "HS.FHIRServer.Storage.JsonAdvSQL.InteractionsStrategy"
            Set metadataPackages = $ListBuild("hl7.fhir.r4.core@4.0.1")
            Do ##class(HS.FHIRServer.Installer).InstallInstance(appKey, strategyClass, metadataPackages)
        }
        Set sc = ..ConfigureEndpoint(appKey)
        If $$$ISERR(sc) Return sc

        // Patient
        Set sc = ##class(Demo.FHIR.Setup).EnsurePatient(.pid)
        If $$$ISERR(sc) Return sc
        Write "Patient id: ",pid,!

        // Production
        Set sc = ..CreateProduction(pid)
    } Catch ex { Set sc = ex.AsStatus() }
    If $$$ISERR(sc) Write $System.Status.GetErrorText(sc),!
    Return sc
}

/// Allow unauthenticated local access (demo only).
ClassMethod ConfigureEndpoint(appKey As %String) As %Status
{
    New $NAMESPACE
    Set $NAMESPACE = "%SYS"
    Set props("AutheEnabled") = 32
    Set sc = ##class(Security.Applications).Modify(appKey, .props)
    If $$$ISERR(sc) Return sc
    // Dedicated least-privilege demo user: read/write on DEMO only
    If '##class(Security.Roles).Exists("DemoFHIR") {
        Set sc = ##class(Security.Roles).Create("DemoFHIR","Demo FHIR client","%DB_DEMO:RW,%DB_DEMOX0001R:RW,%DB_DEMOX0001V:RW,%DB_HSCUSTOM:R,%DB_HSLIB:R")
        If $$$ISERR(sc) Return sc
    }
    If '##class(Security.Users).Exists(..#USER) {
        Set sc = ##class(Security.Users).Create(..#USER,"DemoFHIR",..#PASS,"FHIR demo client")
    }
    If $$$ISERR(sc) Return sc
    // SQL privileges on the FHIR repository schemas
    New $NAMESPACE
    Set $NAMESPACE = "DEMO"
    For schema = "HSFHIR_X0001_S","HSFHIR_X0001_R" {
        Set rs = ##class(%SQL.Statement).%ExecDirect(,"GRANT SELECT,INSERT,UPDATE,DELETE,EXECUTE ON SCHEMA "_schema_" TO DemoFHIR")
        If rs.%SQLCODE<0 Return $$$ERROR($$$GeneralError,"GRANT failed: "_rs.%Message)
    }
    Return $$$OK
}

ClassMethod EnsurePatient(Output pId As %String) As %Status
{
    Set pId = ""
    Set http = ##class(%Net.HttpRequest).%New()
    Set http.Server = "127.0.0.1", http.Port = 52773, http.Username = ..#USER, http.Password = ..#PASS
    Do http.SetHeader("Accept","application/fhir+json")
    Set sc = http.Get("/fhir/r4/Patient?identifier="_$ZConvert("urn:example:demo:mrn|P1001","O","URL"))
    If $$$ISERR(sc) Return sc
    Set b = {}.%FromJSON(http.HttpResponse.Data)
    If $IsObject(b.entry) && (b.entry.%Size()>0) {
        Set pId = b.entry.%Get(0).resource.id
        Return $$$OK
    }
    Set p = {"resourceType":"Patient","identifier":[{"system":"urn:example:demo:mrn","value":"P1001"}],"name":[{"family":"Example","given":["Taylor"]}]}
    Set http = ##class(%Net.HttpRequest).%New()
    Set http.Server = "127.0.0.1", http.Port = 52773, http.Username = ..#USER, http.Password = ..#PASS
    Set http.ContentType = "application/fhir+json"
    Do p.%ToJSON(http.EntityBody)
    Set sc = http.Post("/fhir/r4/Patient")
    If $$$ISERR(sc) Return sc
    Set loc = http.HttpResponse.GetHeader("LOCATION")
    Set pId = $Piece($Piece(loc,"/Patient/",2),"/",1)
    If pId="" Return $$$ERROR($$$GeneralError,"Patient create failed: HTTP "_http.HttpResponse.StatusCode)
    Return $$$OK
}

ClassMethod CreateProduction(pPatientId As %String) As %Status
{
    Set name = "Demo.FHIR.Production"
    If '##class(%Dictionary.ClassDefinition).%ExistsId(name) {
        Set cd = ##class(%Dictionary.ClassDefinition).%New(name)
        Set cd.Super = "Ens.Production"
        Set xd = ##class(%Dictionary.XDataDefinition).%New()
        Set xd.Name = "ProductionDefinition"
        Set xd.parent = cd
        Do xd.Data.Write("<Production Name="""_name_""" LogGeneralTraceEvents=""false"">"_
          "<Item Name=""LabFileIn"" ClassName=""EnsLib.HL7.Service.FileService"" PoolSize=""1"" Enabled=""true"">"_
          "<Setting Target=""Adapter"" Name=""FilePath"">/inbound/</Setting>"_
          "<Setting Target=""Adapter"" Name=""FileSpec"">*.hl7</Setting>"_
          "<Setting Target=""Adapter"" Name=""ArchivePath"">/inbound/archive/</Setting>"_
          "<Setting Target=""Host"" Name=""TargetConfigNames"">LabFHIR</Setting>"_
          "<Setting Target=""Host"" Name=""AckMode"">Never</Setting>"_
          "</Item>"_
          "<Item Name=""LabFHIR"" ClassName=""Demo.FHIR.LabPublisher"" PoolSize=""1"" Enabled=""true"">"_
          "<Setting Target=""Host"" Name=""FHIRHost"">127.0.0.1</Setting>"_
          "<Setting Target=""Host"" Name=""FHIRPort"">52773</Setting>"_
          "<Setting Target=""Host"" Name=""FHIRPath"">/fhir/r4</Setting>"_
          "<Setting Target=""Host"" Name=""PatientId"">"_pPatientId_"</Setting>"_
          "<Setting Target=""Host"" Name=""FHIRUser"">"_..#USER_"</Setting>"_
          "<Setting Target=""Host"" Name=""FHIRPassword"">"_..#PASS_"</Setting>"_
          "<Setting Target=""Host"" Name=""SimulateLostReply"">0</Setting>"_
          "</Item></Production>")
        Set sc = cd.%Save()
        If $$$ISERR(sc) Return sc
        Set sc = $System.OBJ.Compile(name,"ck")
        If $$$ISERR(sc) Return sc
    }
    Set sc = ##class(Ens.Director).SetAutoStart(name)
    Return ##class(Ens.Director).StartProduction(name)
}

/// Toggle SimulateLostReply on LabFHIR and apply to the running production.
ClassMethod SetSimulateLostReply(pValue As %Boolean) As %Status
{
    Set $NAMESPACE = "DEMO"
    Set item = ##class(Ens.Config.Item).%OpenId("Demo.FHIR.Production||LabFHIR")
    If '$IsObject(item) Return $$$ERROR($$$GeneralError,"LabFHIR not found")
    Set found = 0
    For i=1:1:item.Settings.Count() {
        Set s = item.Settings.GetAt(i)
        If s.Name="SimulateLostReply" { Set s.Value = +pValue, found = 1 }
    }
    If 'found Return $$$ERROR($$$GeneralError,"Setting not found")
    Set sc = item.%Save()
    If $$$ISERR(sc) Return sc
    Return ##class(Ens.Director).UpdateProduction()
}

}
