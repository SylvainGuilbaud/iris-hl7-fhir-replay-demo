#!/bin/sh
set -eu
rm -f /tmp/fhir-demo-ready
mkdir -p /tmp/fhir-demo-inbox
/usr/irissys/dev/Cloud/ICM/waitReady.sh
output=$(printf '%s\n' \
    'set sc=$SYSTEM.OBJ.Import("/opt/demo/bootstrap/Setup.cls","ck") if $SYSTEM.Status.IsError(sc) do $SYSTEM.Status.DisplayError(sc)' \
    'if $SYSTEM.Status.IsOK(sc) do ##class(Demo.FHIR.Setup).Run()' \
    'halt' | iris session IRIS -U USER)
printf '%s\n' "$output"
printf '%s\n' "$output" | grep -q '^FHIR_DEMO_READY'
touch /tmp/fhir-demo-ready
