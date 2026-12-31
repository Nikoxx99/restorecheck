#!/bin/bash
# Builds the website into dist/ and its worker into target/edge.wasm.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p target
bash scripts/blood.sh build rc_edge --release --opt z --emit cdylib --target wasm32-unknown-unknown -o target/edge.wasm
bash scripts/blood.sh run rc_site.main -- dist
