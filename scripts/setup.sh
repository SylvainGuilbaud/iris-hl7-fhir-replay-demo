#!/usr/bin/env bash
# Load the demo code and run the one-shot setup inside the running container.
set -euo pipefail
docker exec -i fhir-replay-iris iris session IRIS -U %SYS <<'IRIS'
Do $System.OBJ.Load("/demo/src/Demo/FHIR/Setup.cls","ck")
Do ##class(Demo.FHIR.Setup).Run()
halt
IRIS
