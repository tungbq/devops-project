#!/usr/bin/env bash
# All tests. Needs Terraform, jq and bash, but no Azure account, no Azure DevOps and no Docker.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$*"; }
step "Format, validate and test the infrastructure (mocked providers)"
./pipeline/run.sh check
step "Run the pipeline steps with a stand-in for Terraform"
./test/pipeline.sh
step "Run verify.sh with a stand-in for the Azure CLI: one correct landing zone, then one fault at a time"
./test/verify.sh
step "Make one mistake at a time, and expect the right check to notice it"
./test/mistakes.sh
step "All tests passed"
