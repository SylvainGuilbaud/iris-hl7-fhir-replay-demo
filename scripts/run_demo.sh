#!/usr/bin/env bash
# Runs the whole scenario against the running container.
set -euo pipefail
cd "$(dirname "$0")/.."
C=fhir-replay-iris
lost() { docker exec -i $C iris session IRIS -U DEMO <<<"Write ##class(Demo.FHIR.Setup).SetSimulateLostReply($1),! halt" >/dev/null; sleep 5; }
step() { printf '\n== %s\n' "$1"; }
# send one fixture over MLLP and show the MSA (ACK) segment returned by the production
send() { printf "   ACK: "; python3 scripts/send_hl7.py "fixtures/$1" | grep ^MSA | tr "\n" " "; echo; sleep 1; }

step "1. Original, reply lost (SimulateLostReply=1)"; lost 1; send original.hl7; scripts/show.sh
step "2. Replay of original";                          lost 0; send original.hl7;   scripts/show.sh
step "3. Correction";                                          send corrected.hl7; scripts/show.sh
step "4a. Replay original after correction";                   send original.hl7; scripts/show.sh
step "4b. Replay correction";                                  send corrected.hl7; scripts/show.sh
