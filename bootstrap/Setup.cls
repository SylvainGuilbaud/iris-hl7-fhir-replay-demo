Include %occStatus

Class Demo.FHIR.Setup
{
ClassMethod Run()
{
    Try {
        Set ns = "FHIRDEMO"
        If '##class(Config.Namespaces).Exists(ns) {
            Set sc = ##class(HS.Util.Installer.Foundation).Install(ns)
            If $$$ISERR(sc) {
                Do $SYSTEM.Status.DisplayError(sc)
                Return
            }
        }
        For attempt=1:1:60 {
            Quit:##class(Config.Namespaces).Exists(ns)
            Hang 1
        }
        If '##class(Config.Namespaces).Exists(ns) {
            Write !,"FHIRDEMO namespace did not become available",!
            Return
        }
        Set $Namespace = ns
        If '$Get(^DemoFHIR("installed")) {
            Do ##class(HS.FHIRServer.Installer).InstallNamespace()
            Do ##class(HS.FHIRServer.Installer).InstallInstance("/replay/fhir/r4", "HS.FHIRServer.Storage.JsonAdvSQL.InteractionsStrategy", $ListBuild("hl7.fhir.r4.core@4.0.1"))
            Set ^DemoFHIR("installed") = 1
        }
        Set sc = $SYSTEM.OBJ.Import("/opt/demo/src","ck")
        If $$$ISERR(sc) {
            Do $SYSTEM.Status.DisplayError(sc)
            Return
        }
        // Resolve classes at runtime after switching to FHIRDEMO and loading source.
        Set sc = $ClassMethod("Demo.FHIR.Store","SeedPatient")
        If $$$ISERR(sc) {
            Do $SYSTEM.Status.DisplayError(sc)
            Return
        }
        Set sc = ##class(Ens.Director).SetAutoStart("Demo.FHIR.Production")
        If $$$ISERR(sc) {
            Do $SYSTEM.Status.DisplayError(sc)
            Return
        }
        If '##class(Ens.Director).IsProductionRunning() {
            Set sc = ##class(Ens.Director).StartProduction("Demo.FHIR.Production")
            If $$$ISERR(sc) {
                Do $SYSTEM.Status.DisplayError(sc)
                Return
            }
        }
        Write !,"FHIR_DEMO_READY",!
    } Catch ex {
        Do $SYSTEM.Status.DisplayError(ex.AsStatus())
    }
}
}
