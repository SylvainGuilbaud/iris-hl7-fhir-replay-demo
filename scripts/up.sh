#!/usr/bin/env bash
# Start the demo and drop the one-shot volume-permission container once it has finished.
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose up -d --build
docker compose rm -f init-volumes >/dev/null
