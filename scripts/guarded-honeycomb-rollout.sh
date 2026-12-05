#!/usr/bin/env bash
# Invoked only for the first addition of reviewed CI observation definitions.
set -euo pipefail
expected=${1:?expected create count required}
shift
if [[ "$expected" == 'resume-preview' ]]; then
  [[ "$#" == '0' ]]
  set -- --preview --preview-retry --preview-resume
elif [[ "$expected" == '5' ]]; then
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
if [[ "$expected" == 'resume-preview' ]]; then
  python3 ../scripts/guard-honeycomb-plan.py summary "$@" < "$scratch/plan.json"
else
  python3 ../scripts/guard-honeycomb-plan.py summary --expect-create "$expected" "$@" < "$scratch/plan.json"
fi
if ! terraform apply -lock-timeout=5m -input=false -no-color "$scratch/plan" > "$scratch/apply.log" 2>&1; then
  if [[ "$expected" == 'resume-preview' ]]; then
    kind=unclassified
    if grep -Eiq 'status( code)?:?[[:space:]]*(401|403)|unauthorized|forbidden|permission denied' "$scratch/apply.log"; then
      kind=authorization
    elif grep -Eiq 'already exists|conflict|status( code)?:?[[:space:]]*409' "$scratch/apply.log"; then
      kind=already_exists_or_conflict
    elif grep -Eiq 'syntax error|invalid expression|invalid formula|invalid calculated field' "$scratch/apply.log"; then
      kind=invalid_calculated_field
    elif grep -Eiq 'required field|invalid request|validation error|status( code)?:?[[:space:]]*(400|422)' "$scratch/apply.log"; then
      kind=request_validation
    elif grep -Eiq 'not found|status( code)?:?[[:space:]]*404' "$scratch/apply.log"; then
      kind=not_found
    elif grep -Eiq 'rate limit|status( code)?:?[[:space:]]*429' "$scratch/apply.log"; then
      kind=rate_limit
    elif grep -Eiq 'timeout|deadline exceeded|service unavailable|status( code)?:?[[:space:]]*50[0234]' "$scratch/apply.log"; then
      kind=timeout_or_service
    elif grep -Eiq 'state snapshot|failed to persist|state lock' "$scratch/apply.log"; then
      kind=state_backend
    fi
    printf '::error::Honeycomb preview apply failed (%s). No raw diagnostics were published.\n' "$kind"
  else
    echo '::error::Honeycomb rollout apply failed. No raw diagnostics were published.'
  fi
  exit 1
fi
if [[ "$expected" == 'resume-preview' ]]; then
  echo 'Honeycomb preview apply succeeded: all five resources reconciled.'
else
  echo "Honeycomb rollout apply succeeded with $expected expected additions."
fi
