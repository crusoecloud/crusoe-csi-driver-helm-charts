#!/usr/bin/env bash
# Render assertions for the Crusoe IAM service account env vars.
#
# A driver with service account support reads CRUSOE_CLIENT_ID, CRUSOE_CLIENT_SECRET,
# CRUSOE_TOKEN_URL and CRUSOE_AUDIENCE, uses the service account first, and falls
# back to the HMAC keys. The chart passes the four keys from the same Secret as the
# HMAC keys. All six references are optional: true, so the pods start with whichever
# credentials the Secret holds: HMAC keys only (clusters today), service account keys
# only (after the HMAC keys are removed), or both. These checks keep every driver pod
# wired, keep the references optional, and keep overrides, opt-outs and old values
# files working.
#
# Usage: hack/test-iam-service-account-render.sh [chart-dir]
set -euo pipefail

CHART="${1:-charts/crusoe-csi-driver}"
FAILED=0
SA_VARS=(CRUSOE_CLIENT_ID CRUSOE_CLIENT_SECRET CRUSOE_TOKEN_URL CRUSOE_AUDIENCE)
KEYS=crusoe.secrets.crusoeApiKeys

pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; FAILED=1; }

render() { helm template t "$CHART" "$@"; }

# Number of driver workloads (controller Deployments and node DaemonSets).
workloads() { render "$@" | grep -c -E '^kind: (Deployment|DaemonSet)$'; }

# Print "<secret>/<key>/<optional>" for every env var named $1, one line per container.
refs() {
  local name="$1"; shift
  render "$@" | awk -v n="$name" '
    function flush() { if (inref) print s "/" k "/" o; inref = 0 }
    {
      pos = match($0, /[^ ]/)
      if (inref && pos > 0 && pos <= ind) flush()
    }
    $0 ~ ("- name: " n "$") { inref = 1; ind = pos; s = ""; k = ""; o = "false"; next }
    inref && $1 == "name:"     { s = $2 }
    inref && $1 == "key:"      { k = $2 }
    inref && $1 == "optional:" { o = $2 }
    END { flush() }
  '
}

count() { refs "$@" | grep -c . || true; }

check_eq() {
  local desc="$1" want="$2" got="$3"
  if [[ "$want" == "$got" ]]; then pass "$desc"; else fail "$desc (want '$want', got '$got')"; fi
}

echo "==> IAM service account render assertions ($CHART)"

PODS="$(workloads)"

# 1. Defaults: every driver workload gets all four vars, optional, from crusoe-secrets.
for v in "${SA_VARS[@]}"; do
  check_eq "$v is set in all $PODS driver workloads" "$PODS" "$(count "$v")"
  check_eq "$v reads crusoe-secrets/$v with optional: true" "crusoe-secrets/$v/true" \
    "$(refs "$v" | sort -u)"
done

# 2. The HMAC keys are optional too, in every driver workload: a Secret that holds only the
#    service account keys must still start the pods. The driver itself refuses to start
#    with no credentials at all.
for v in CRUSOE_ACCESS_KEY CRUSOE_SECRET_KEY; do
  check_eq "$v is set in all $PODS driver workloads" "$PODS" "$(count "$v")"
  check_eq "$v reads crusoe-secrets/$v with optional: true" "crusoe-secrets/$v/true" \
    "$(refs "$v" | sort -u)"
done

# 3. A custom secret name applies to the service account keys too.
check_eq "secretName override applies to CRUSOE_CLIENT_ID" "other-secret/CRUSOE_CLIENT_ID/true" \
  "$(refs CRUSOE_CLIENT_ID --set "$KEYS.secretName=other-secret" | sort -u)"

# 4. A custom key path is used as the Secret key.
check_eq "clientIdPath override is used as the key" "crusoe-secrets/MY_CLIENT_ID/true" \
  "$(refs CRUSOE_CLIENT_ID --set "$KEYS.clientIdPath=MY_CLIENT_ID" | sort -u)"

# 5. A path set to "" leaves only that var out.
check_eq 'tokenUrlPath="" omits CRUSOE_TOKEN_URL' 0 \
  "$(count CRUSOE_TOKEN_URL --set "$KEYS.tokenUrlPath=")"
check_eq 'tokenUrlPath="" keeps CRUSOE_AUDIENCE' "$PODS" \
  "$(count CRUSOE_AUDIENCE --set "$KEYS.tokenUrlPath=")"

# 6. Values that predate these keys (as stored by --reuse-values) still render, with
#    no service account vars and the HMAC keys unchanged.
OLD=(--set "$KEYS.clientIdPath=null" --set "$KEYS.clientSecretPath=null"
     --set "$KEYS.tokenUrlPath=null" --set "$KEYS.audiencePath=null")
for v in "${SA_VARS[@]}"; do
  check_eq "values without the keys render no $v" 0 "$(count "$v" "${OLD[@]}")"
done
check_eq "values without the keys keep CRUSOE_ACCESS_KEY" "$PODS" \
  "$(count CRUSOE_ACCESS_KEY "${OLD[@]}")"

echo
if [[ "$FAILED" -ne 0 ]]; then
  echo "==> FAILED"
  exit 1
fi
echo "==> all assertions passed"
