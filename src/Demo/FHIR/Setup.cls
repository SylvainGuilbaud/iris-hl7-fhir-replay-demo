/// One-shot setup: FHIR R4 server, synthetic patient, and the two-host production.
Class Demo.FHIR.Setup
{

/// Writer used by the production (read-only browsing uses the fhirdemo user)
Parameter USER = "fhirwriter";

Parameter PASS = "fhirwriter-pw";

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

        // Production (patients are created on demand by Demo.FHIR.LabTransform)
        Set sc = ..CreateProduction()
    } Catch ex { Set sc = ex.AsStatus() }
    If $$$ISERR(sc) Write $System.Status.GetErrorText(sc),!
    Return sc
}

/// Replace the resource list of a role created by merge.cpf.
ClassMethod SetRole(pRole As %String, pResources As %String) As %Status
{
    If '##class(Security.Roles).Exists(pRole) Return $$$ERROR($$$GeneralError,"Role "_pRole_" missing (merge.cpf not applied?)")
    Set sc = ##class(Security.Roles).Get(pRole,.props)
    If $$$ISERR(sc) Return sc
    Set props("Resources") = pResources
    Return ##class(Security.Roles).Modify(pRole,.props)
}

/// Password authentication on the endpoint; grant the merge.cpf-created DemoFHIR role access to the FHIR databases.
ClassMethod ConfigureEndpoint(appKey As %String) As %Status
{
    New $NAMESPACE
    Set $NAMESPACE = "%SYS"
    Set props("AutheEnabled") = 32
    Set sc = ##class(Security.Applications).Modify(appKey, .props)
    If $$$ISERR(sc) Return sc
    // REST API used by the demo UI (Visual Trace session lookup)
    If '##class(Security.Applications).Exists("/api/demo") {
        Kill api
        Set api("NameSpace") = "DEMO", api("DispatchClass") = "Demo.FHIR.API", api("AutheEnabled") = 32
        Set api("Enabled") = 1, api("IsNameSpaceDefault") = 0
        Set sc = ##class(Security.Applications).Create("/api/demo",.api)
        If $$$ISERR(sc) Return sc
    }
    // The role and user are created by merge.cpf; add the databases created by the installer
    If '##class(Security.Roles).Exists("DemoFHIR") Return $$$ERROR($$$GeneralError,"Role DemoFHIR missing (merge.cpf not applied?)")
    Set sc = ##class(Security.Roles).Get("DemoFHIR",.role)
    If $$$ISERR(sc) Return sc
    // Databases created by the FHIR installer: read/write for the writer, read-only for the reader
    Set sc = ..SetRole("DemoFHIR","%DB_DEMO:RW,%DB_DEMOX0001R:RW,%DB_DEMOX0001V:RW,%DB_HSCUSTOM:R,%DB_HSLIB:R")
    If $$$ISERR(sc) Return sc
    Set sc = ..SetRole("DemoReader","%DB_DEMO:R,%DB_DEMOX0001R:R,%DB_DEMOX0001V:R,%Ens_Portal:U,%Ens_Dashboard:U,%Ens_MessageHeader:U,%Ens_MessageTrace:U,%Ens_MessageContent:U,%Ens_EventLog:U,%Ens_ProductionConfig:R,%Ens_Queues:R,%Ens_Jobs:R,%DB_HSCUSTOM:R,%DB_HSLIB:R,%DB_ENSLIB:R")
    If $$$ISERR(sc) Return sc
    // Enforce the roles of the two demo users (also on volumes created by an earlier version)
    For u = "fhirwriter:DemoFHIR","fhirdemo:DemoReader" {
        Set name = $Piece(u,":",1)
        If '##class(Security.Users).Exists(name) Return $$$ERROR($$$GeneralError,"User "_name_" missing (merge.cpf not applied?)")
        Set sc = ##class(Security.Users).Get(name,.user)
        If $$$ISERR(sc) Return sc
        Set user("Roles") = $Piece(u,":",2)
        Set sc = ##class(Security.Users).Modify(name,.user)
        If $$$ISERR(sc) Return sc
    }
    // SQL privileges on the FHIR repository schemas
    New $NAMESPACE
    Set $NAMESPACE = "DEMO"
    For schema = "HSFHIR_X0001_S","HSFHIR_X0001_R" {
        Set rs = ##class(%SQL.Statement).%ExecDirect(,"GRANT SELECT,INSERT,UPDATE,DELETE,EXECUTE ON SCHEMA "_schema_" TO DemoFHIR")
        If rs.%SQLCODE<0 Return $$$ERROR($$$GeneralError,"GRANT failed: "_rs.%Message)
        Set rs = ##class(%SQL.Statement).%ExecDirect(,"GRANT SELECT,EXECUTE ON SCHEMA "_schema_" TO DemoReader")
        If rs.%SQLCODE<0 Return $$$ERROR($$$GeneralError,"GRANT failed: "_rs.%Message)
    }
    Return $$$OK
}

ClassMethod CreateProduction() As %Status
{
    Set name = "Demo.FHIR.Production"
    If '##class(%Dictionary.ClassDefinition).%ExistsId(name) {
        Set cd = ##class(%Dictionary.ClassDefinition).%New(name)
        Set cd.Super = "Ens.Production"
        Set xd = ##class(%Dictionary.XDataDefinition).%New()
        Set xd.Name = "ProductionDefinition"
        Set xd.parent = cd
        Do xd.Data.Write("<Production Name="""_name_""" TestingEnabled=""true"" LogGeneralTraceEvents=""true"">"_
          "<Item Name=""LabTcpIn"" ClassName=""EnsLib.HL7.Service.TCPService"" PoolSize=""4"" Enabled=""true"" LogTraceEvents=""true"">"_
          "<Setting Target=""Adapter"" Name=""Port"">2575</Setting>"_
          "<Setting Target=""Adapter"" Name=""StayConnected"">-1</Setting>"_
          "<Setting Target=""Host"" Name=""ArchiveIO"">1</Setting>"_
          "<Setting Target=""Host"" Name=""TargetConfigNames"">LabTransform</Setting>"_
          "<Setting Target=""Host"" Name=""AckMode"">Controlled</Setting>"_
          "<Setting Target=""Host"" Name=""UseAckCommitCodes"">0</Setting>"_
          "<Setting Target=""Host"" Name=""MessageSchemaCategory"">2.5.1</Setting>"_
          "</Item>"_
          "<Item Name=""LabTransform"" ClassName=""Demo.FHIR.LabTransform"" PoolSize=""1"" Enabled=""true"" LogTraceEvents=""true"">"_
          "<Setting Target=""Host"" Name=""TargetConfigName"">LabFHIR</Setting>"_
          "</Item>"_
          "<Item Name=""LabFHIR"" ClassName=""Demo.FHIR.LabPublisher"" PoolSize=""1"" Enabled=""true"" LogTraceEvents=""true"">"_
          "<Setting Target=""Adapter"" Name=""HTTPServer"">webgateway</Setting>"_
          "<Setting Target=""Adapter"" Name=""HTTPPort"">80</Setting>"_
          "<Setting Target=""Adapter"" Name=""Credentials"">FHIRWriter</Setting>"_
          "<Setting Target=""Host"" Name=""ArchiveIO"">1</Setting>"_
          "<Setting Target=""Host"" Name=""FHIRPath"">/fhir/r4</Setting>"_
          "<Setting Target=""Host"" Name=""SimulateLostReply"">0</Setting>"_
          "</Item></Production>")
        Set sc = cd.%Save()
        If $$$ISERR(sc) Return sc
        Set sc = $System.OBJ.Compile(name,"ck")
        If $$$ISERR(sc) Return sc
    }
    // Credentials used by the FHIR operation's HTTP adapter (Interoperability > Configure > Credentials)
    Set sc = ##class(Ens.Config.Credentials).SetCredential("FHIRWriter",..#USER,..#PASS,1)
    If $$$ISERR(sc) Return sc
    Set sc = ##class(Ens.Director).SetAutoStart(name)
    // Auto-start may already have started it after a restart
    Do ##class(Ens.Director).GetProductionStatus(.running, .state)
    If (running=name) && (state=1) Return $$$OK
    Return ##class(Ens.Director).StartProduction(name)
}

/// Toggle SimulateLostReply on LabFHIR and apply to the running production.
ClassMethod SetSimulateLostReply(pValue As %Boolean) As %Status
{
    Set $NAMESPACE = "DEMO"
    Set production = ##class(Ens.Config.Production).%OpenId("Demo.FHIR.Production")
    Set item = $Select($IsObject(production):production.FindItemByConfigName("LabFHIR"),1:"")
    If '$IsObject(item) Return $$$ERROR($$$GeneralError,"LabFHIR not found")
    Set found = 0
    For i=1:1:item.Settings.Count() {
        Set s = item.Settings.GetAt(i)
        If s.Name="SimulateLostReply" { Set s.Value = +pValue, found = 1 }
    }
    If 'found Return $$$ERROR($$$GeneralError,"Setting not found")
    Set sc = production.%Save()
    If $$$ISERR(sc) Return sc
    Return ##class(Ens.Director).UpdateProduction()
}

}
