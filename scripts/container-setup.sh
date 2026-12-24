#!/bin/bash
# Runs inside the IRIS container via `iris-main --after` (see docker-compose.yml). Safe to run on every start.
iris session IRIS -U %SYS <<'IRIS'
Do $System.OBJ.Load("/demo/src/Demo/FHIR/Setup.cls","ck")
Do ##class(Demo.FHIR.Setup).Run()
halt
IRIS
