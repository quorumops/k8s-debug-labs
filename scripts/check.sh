#!/usr/bin/env bash
# check.sh [premise]
#
# No argument: has the lab been fixed? The checks are about the outcome, so any
# fix that actually works passes, not only the one in solution/.
#
# "premise": did the lab come up broken, the way it is designed to? Used by
# make up to prove the environment is what the brief says it is.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/lib.sh"
need kubectl "https://kubernetes.io/docs/tasks/tools/"
need jq "https://jqlang.github.io/jq/download/"

fail=0
pass() { printf '  PASS  %s\n' "$1"; }
flunk() { printf '  FAIL  %s\n' "$1"; fail=1; }

# The newest pod that is not being deleted. During a rollout the old pod is
# still around for a moment, and grading it would grade the state the lab is
# leaving, not the state the fix produced.
pod="$(k -n "$NS" get pod -l "app=$APP" -o json 2>/dev/null \
  | jq -r '[.items[] | select(.metadata.deletionTimestamp == null)]
           | sort_by(.metadata.creationTimestamp) | last | .metadata.name // empty')"
[ -n "$pod" ] || { printf '  FAIL  no %s pod in namespace %s. Run: make up\n' "$APP" "$NS"; exit 1; }

# The name the app is configured to use, read from the Deployment rather than
# assumed, so a fix that changes the name is still checked properly.
host="$(k -n "$NS" get deploy "$APP" -o json 2>/dev/null \
  | jq -r '[.spec.template.spec.containers[].env[]? | select(.name=="UPSTREAM_HOST") | .value] | first // empty')"
upstream_ip="$(k -n "$NS" get svc "$UPSTREAM" -o json 2>/dev/null | jq -r '.spec.clusterIP // empty')"
upstream_pod_ip="$(k -n "$NS" get pod -l "app=$UPSTREAM" -o json 2>/dev/null | jq -r '.items[0].status.podIP // empty')"
[ -n "$upstream_ip" ] || { printf '  FAIL  Service %s/%s not found. Run: make up\n' "$NS" "$UPSTREAM"; exit 1; }

in_pod() { k -n "$NS" exec "$pod" -- "$@" 2>/dev/null; }
py() { local code="$1"; shift; in_pod python3 -c "$code" "$@"; }

# A lookup inside the app pod. Slow on purpose: a pod pointed at a resolver
# that never answers spends its whole retry budget before it gives up.
resolve() {
  py 'import socket, sys
try:
    print(socket.gethostbyname(sys.argv[1]))
except OSError:
    raise SystemExit(1)' "$1"
}
status() {
  py 'import sys, urllib.error, urllib.request
try:
    print(urllib.request.urlopen("http://127.0.0.1:8080" + sys.argv[1], timeout=25).status)
except urllib.error.HTTPError as exc:
    print(exc.code)
except Exception:
    print("000")' "$1"
}
# The JSON the app reported, whether it answered 200 or 502.
report() {
  py 'import urllib.error, urllib.request
try:
    print(urllib.request.urlopen("http://127.0.0.1:8080/", timeout=25).read().decode().strip())
except urllib.error.HTTPError as exc:
    print(exc.read().decode().strip())
except Exception:
    print("")'
}
is_ip() { printf '%s' "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$'; }
svc_for_ip() {
  k -n "$NS" get svc -o json 2>/dev/null \
    | jq -r --arg ip "$1" '.items[] | select(.spec.clusterIP == $ip) | .metadata.name' | head -1
}
service_backed() {  # service, pod ip -> is that pod behind that service?
  local hit=""
  hit="$(k -n "$NS" get endpointslices -l "kubernetes.io/service-name=$1" -o json 2>/dev/null \
    | jq -r --arg ip "$2" '[.items[]?.endpoints[]?.addresses[]?] | index($ip) // empty' 2>/dev/null)"
  if [ -z "$hit" ]; then
    hit="$(k -n "$NS" get endpoints "$1" -o json 2>/dev/null \
      | jq -r --arg ip "$2" '[.subsets[]?.addresses[]?.ip] | index($ip) // empty' 2>/dev/null)"
  fi
  [ -n "$hit" ]
}

resolved="$(resolve "$host")"
app_status="$(status /)"

premise_01() {
  local by_ip
  by_ip="$(py 'import sys, urllib.request
print(urllib.request.urlopen("http://%s:8080/healthz" % sys.argv[1], timeout=5).read().decode().strip())' "$upstream_ip")"
  if [ "$by_ip" = "$UPSTREAM-ok" ]; then
    pass "the backend answers on its own address ($upstream_ip)"
  else
    flunk "the backend does not answer on $upstream_ip, so the lab is not deployed properly"
  fi
  if [ -z "$resolved" ]; then
    pass "the name \"$host\" does not resolve from the app pod"
  elif [ "$resolved" = "$upstream_ip" ]; then
    flunk "the name \"$host\" already resolves to the backend, so the fault is not in place"
  else
    pass "the name \"$host\" resolves to $resolved, which is not the backend ($upstream_ip)"
  fi
  if [ "$app_status" = "502" ]; then
    pass "the app reports a failed call (GET / returns 502)"
  else
    flunk "GET / returned $app_status, expected 502"
  fi
}

premise_02() {
  local by_ip stage other
  by_ip="$(py 'import sys, urllib.request
print(urllib.request.urlopen("http://%s:8080/healthz" % sys.argv[1], timeout=5).read().decode().strip())' "$upstream_ip")"
  if [ "$by_ip" = "$UPSTREAM-ok" ]; then
    pass "the backend answers on its own address ($upstream_ip)"
  else
    flunk "the backend does not answer on $upstream_ip, so the lab is not deployed properly"
  fi
  if [ -z "$resolved" ]; then
    pass "the name \"$host\" does not resolve from the app pod"
  else
    flunk "the name \"$host\" resolves to $resolved, so the fault is not in place"
  fi
  other="$(resolve kubernetes.default.svc.cluster.local)"
  if [ -z "$other" ]; then
    pass "the pod resolves nothing at all, not even the cluster's own name (kubernetes.default)"
  else
    flunk "the pod still resolves kubernetes.default to $other, so it is not resolving nothing"
  fi
  if [ "$app_status" = "502" ]; then
    pass "the app reports a failed call (GET / returns 502)"
  else
    flunk "GET / returned $app_status, expected 502"
  fi
  stage="$(report | jq -r '.stage // empty' 2>/dev/null)"
  if [ "$stage" = "resolve" ]; then
    pass "the app fails at the lookup, not at the connection (stage: resolve)"
  else
    flunk "the app reports stage \"${stage:-none}\", expected resolve"
  fi
}

if [ "${1:-}" = "premise" ]; then
  case "$LAB" in
    01) echo "Lab premise: the backend answers by address, and the app cannot reach it by name."
        premise_01 ;;
    02) echo "Lab premise: the backend answers by address, and the app resolves nothing at all."
        premise_02 ;;
  esac
  [ "$fail" -eq 0 ] && echo "The lab is in its designed broken state." || echo "The lab is NOT in its designed broken state."
  exit "$fail"
fi

echo "Checking lab $LAB: can $APP reach its backend by name?"

ready="$(k -n "$NS" get pod "$pod" -o json 2>/dev/null \
  | jq -r '[.status.conditions[]? | select(.type=="Ready") | .status] | first // "False"')"
[ "$ready" = "True" ] && pass "$APP pod is Ready" || flunk "$APP pod is not Ready"

if is_ip "$host"; then
  flunk "the app uses a fixed address ($host) instead of a name"
elif [ -z "$resolved" ]; then
  flunk "the name \"$host\" does not resolve from inside the app pod"
else
  svc="$(svc_for_ip "$resolved")"
  if [ -n "$svc" ] && service_backed "$svc" "$upstream_pod_ip"; then
    pass "the name \"$host\" resolves to $resolved, the $svc Service, with the backend behind it"
  else
    flunk "the name \"$host\" resolves to $resolved, which has no backend behind it"
  fi
fi

body="$(report)"
if [ "$app_status" = "200" ] && printf '%s' "$body" | grep -q '"upstream":"ok"'; then
  pass "the app reaches the backend (GET / returns 200, upstream ok)"
else
  flunk "the app does not reach the backend (GET / returns $app_status)"
fi

echo
suffix=""
[ "$LAB" = "01" ] || suffix=" LAB=$LAB"
if [ "$fail" -eq 0 ]; then
  echo "Lab $LAB solved. Compare with: make solution$suffix   Then: make reset$suffix to run it again."
else
  echo "Not solved yet. Try: make hints$suffix"
fi
exit "$fail"
