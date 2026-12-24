#!/usr/bin/env bash
# Print the current Observation and DiagnosticReport for the demo identifiers.
FHIR_BASE="${FHIR_BASE:-http://localhost:8081/fhir/r4}"   # read-only nginx proxy, adds credentials
show() {
  curl -fsSG -H 'Accept: application/fhir+json' "$FHIR_BASE/$1" \
    --data-urlencode "identifier=$2" --data-urlencode '_count=2' |
    jq -c 'if ((.entry // []) | length) != 1 or any(.link[]?; .relation == "next")
           then {error:"expected exactly one resource", found:((.entry // [])|length)}
           else .entry[0].resource |
             {type:.resourceType, id, version:.meta.versionId, status, value:.valueQuantity.value, result:[.result[]?.reference]} end'
}
show Observation 'urn:example:lis:lab-a:observation|F0001-2823-3-1'
show DiagnosticReport 'urn:example:lis:lab-a:report|F0001'
