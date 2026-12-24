#!/usr/bin/env bash
# Runs the whole scenario against the running container.
set -euo pipefail
cd "$(dirname "$0")/.."
C=fhir-replay-iris
lost() { docker exec -i $C iris session IRIS -U DEMO <<<"Write ##class(Demo.FHIR.Setup).SetSimulateLostReply($1),! halt" >/dev/null; }
step() { printf '\n== %s\n' "$1"; }
send() { python3 scripts/drop.py "fixtures/$1" inbound "$2"; sleep 6; }

step "1. Original, reply lost (SimulateLostReply=1)"; lost 1; send original.hl7 01-original.hl7; scripts/show.sh
step "2. Replay of original";                          lost 0; send original.hl7 02-replay.hl7;   scripts/show.sh
step "3. Correction";                                          send corrected.hl7 03-correction.hl7; scripts/show.sh
step "4a. Replay original after correction";                   send original.hl7 04-replay-orig.hl7; scripts/show.sh
step "4b. Replay correction";                                  send corrected.hl7 05-replay-corr.hl7; scripts/show.sh
