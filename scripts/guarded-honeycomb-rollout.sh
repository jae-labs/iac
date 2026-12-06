#!/usr/bin/env bash
# Invoked only for the first addition of reviewed CI observation definitions.
set -euo pipefail
expected=${1:?expected create count required}
shift
if [[ "$expected" == 'diagnose-preview-sample' ]]; then
  [[ "$#" == '0' ]]
  set -- --diagnose-preview-sample
elif [[ "$expected" == 'exclude-preview-sample' ]]; then
  [[ "$#" == '0' ]]
  set -- --exclude-preview-sample
elif [[ "$expected" == 'resume-preview-schema' ]]; then
  [[ "$#" == '0' ]]
  set -- --preview --preview-retry --preview-resume --preview-schema-resume
elif [[ "$expected" == 'resume-preview' ]]; then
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
if [[ "$expected" == 'diagnose-preview-sample' ]]; then
  python3 ../scripts/guard-honeycomb-plan.py summary "$@" < "$scratch/plan.json"
  exit 0
elif [[ "$expected" == 'resume-preview' || "$expected" == 'resume-preview-schema' || "$expected" == 'exclude-preview-sample' ]]; then
  python3 ../scripts/guard-honeycomb-plan.py summary "$@" < "$scratch/plan.json"
else
  python3 ../scripts/guard-honeycomb-plan.py summary --expect-create "$expected" "$@" < "$scratch/plan.json"
fi
if ! terraform apply -lock-timeout=5m -input=false -no-color "$scratch/plan" > "$scratch/apply.log" 2>&1; then
  if [[ "$expected" == 'resume-preview' || "$expected" == 'resume-preview-schema' ]]; then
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
    for component in derived_column slo postgres provider; do
      case "$component" in
        derived_column) pattern='(^|[[:space:]])with honeycombio_derived_column[.]' ;;
        slo) pattern='(^|[[:space:]])with honeycombio_slo[.]|Error: Creating Honeycomb SLO' ;;
        postgres) pattern='(^|[[:space:]])(Error: .*state|pq:|SQLSTATE|advisory lock)' ;;
        provider) pattern='(^|[[:space:]])Error: (Provider|Plugin|Invalid provider)' ;;
      esac
      if grep -Eiq "$pattern" "$scratch/apply.log"; then
        printf 'Honeycomb apply diagnostic component: %s\n' "$component"
      fi
    done
    for reason in invalid_field scope access forbidden_feature response_size conflict timeout; do
      case "$reason" in
        invalid_field) pattern='(invalid|unrecognized|unknown|missing|required|unsupported).{0,80}(expression|field|column|alias|sli)|(expression|field|column|alias|sli).{0,80}(invalid|unknown|required|does not exist|not found|must)' ;;
        scope) pattern='(dataset|environment).{0,80}(scope|wide|same|different|match)|(scope|wide|same|different|match).{0,80}(dataset|environment)' ;;
        access) pattern='(unknown API key|not authori[sz]ed|does not have access|not permitted|permission)' ;;
        forbidden_feature) pattern='(not enabled|not available|not supported|entitlement|plan tier|upgrade your plan)' ;;
        response_size) pattern='(too (long|large|many)|maximum (length|size|number)|exceeds.{0,30}limit)' ;;
        conflict) pattern='(already in use|already exists|duplicate|conflict)' ;;
        timeout) pattern='(context canceled|context deadline exceeded|unexpected EOF|connection reset|broken pipe)' ;;
      esac
      if grep -Eiq "$pattern" "$scratch/apply.log"; then
        printf 'Honeycomb apply diagnostic signal: %s\n' "$reason"
      fi
    done
    printf '::error::Honeycomb preview apply failed (%s). No raw diagnostics were published.\n' "$kind"
  else
    echo '::error::Honeycomb rollout apply failed. No raw diagnostics were published.'
  fi
  exit 1
fi
if [[ "$expected" == 'resume-preview' || "$expected" == 'resume-preview-schema' ]]; then
  echo 'Honeycomb preview apply succeeded: all scoped resources reconciled.'
elif [[ "$expected" == 'exclude-preview-sample' ]]; then
  echo 'Honeycomb preview sample exclusion succeeded: exactly two SLIs updated.'
else
  echo "Honeycomb rollout apply succeeded with $expected expected additions."
fi
