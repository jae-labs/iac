#!/usr/bin/env bash
# Invoked only for the first addition of reviewed CI observation definitions.
set -euo pipefail
expected=${1:?expected create count required}
shift
if [[ "$expected" == '5' ]]; then
  [[ "$#" == '1' && "$1" == '--preview' || "$#" == '2' && "$1" == '--preview' && "$2" == '--preview-retry' ]]
elif [[ "$expected" != '7' && "$expected" != '0' ]]; then
  exit 2
elif (( $# > 0 )); then
  [[ "$expected" == '7' && "$#" == '1' && "$1" == '--allow-update-drift' ]]
fi
umask 077
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
if ! terraform plan -lock-timeout=5m -input=false -no-color -out="$scratch/plan" > "$scratch/plan.log" 2>&1; then
  echo '::error::Honeycomb rollout plan failed. No raw diagnostics were published.'
  exit 1
fi
if ! terraform show -json "$scratch/plan" > "$scratch/plan.json" 2>"$scratch/show.log"; then
  echo '::error::Terraform could not export the saved Honeycomb plan as JSON. No raw diagnostics were published.'
  exit 1
fi
python3 ../scripts/guard-honeycomb-plan.py summary --expect-create "$expected" "$@" < "$scratch/plan.json"
if ! terraform apply -lock-timeout=5m -input=false -no-color "$scratch/plan" > "$scratch/apply.log" 2>&1; then
  echo '::error::Honeycomb rollout apply failed. No raw diagnostics were published.'
  exit 1
fi
echo "Honeycomb rollout apply succeeded with $expected expected additions."
