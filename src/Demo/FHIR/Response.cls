/// The FHIR server's JSON answer (search Bundle or transaction-response Bundle), visible in Visual Trace.
Class Demo.FHIR.Response Extends Ens.Response
{

Property StatusCode As %Integer;

Property Body As %String(MAXLEN = "");

}
