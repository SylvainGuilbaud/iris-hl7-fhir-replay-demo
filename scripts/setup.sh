#!/usr/bin/env bash
# Manual re-run of the in-container setup (docker compose already does this automatically at start).
set -euo pipefail
docker exec fhir-replay-iris /demo/scripts/container-setup.sh
