/// A FHIR REST call sent from the transformation process to the FHIR operation.
/// Visible in Visual Trace: Method, relative Path and the JSON Body (the FHIR resource or Bundle).
Class Demo.FHIR.Request Extends Ens.Request
{

/// GET or POST
Property Method As %String(VALUELIST = ",GET,POST") [ InitialExpression = "GET" ];

/// Path relative to the FHIR base, for example Observation?identifier=... (empty = the base itself, for a transaction)
Property Path As %String(MAXLEN = 2000);

/// JSON request body (the FHIR transaction Bundle for a POST)
Property Body As %String(MAXLEN = "");

/// Demo switch set by the transformation: discard the confirmation after a successful transaction
Property SimulateLostReply As %Boolean [ InitialExpression = 0 ];

}
