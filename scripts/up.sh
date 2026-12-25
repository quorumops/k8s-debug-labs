#!/usr/bin/env bash
# up.sh [--deploy-only]
# Creates the lab cluster (kind) and deploys the broken lab into it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/lib.sh"

DEPLOY_ONLY=0
[ "${1:-}" = "--deploy-only" ] && DEPLOY_ONLY=1

need kubectl "https://kubernetes.io/docs/tasks/tools/"
context_exists() { kubectl config get-contexts -o name 2>/dev/null | grep -qx "$LAB_CONTEXT"; }

if ! context_exists && [ "$DEPLOY_ONLY" -eq 0 ]; then
  need kind "https://kind.sigs.k8s.io/docs/user/quick-start/#installation"
  echo "Creating kind cluster '$CLUSTER' (kubectl context $LAB_CONTEXT)"
  kind create cluster --name "$CLUSTER" --wait 120s || die "kind create cluster failed"
fi
context_exists || die "no kubectl context '$LAB_CONTEXT'. Run 'make up', or set LAB_CONTEXT to a context you own."

echo "Using context $LAB_CONTEXT"

# Namespaces first, because the app source ConfigMap lives in one of them.
k apply -f "$ROOT/$LAB_DIR/manifests/00-namespaces.yaml" >/dev/null || die "could not create namespaces"
k -n "$NS" create configmap "$APP-src" \
  --from-file=server.py="$ROOT/$LAB_DIR/app/server.py" \
  --dry-run=client -o yaml | k apply -f - >/dev/null || die "could not create the app source ConfigMap"
k apply -f "$ROOT/$LAB_DIR/manifests/" >/dev/null || die "kubectl apply failed"

echo "Waiting for the backend"
k -n "$NS" rollout status "deploy/$UPSTREAM" --timeout=180s || die "the backend did not become ready"

# The app stays NotReady while the lab is broken, so wait for the pod, not for readiness.
phase=""
for _ in $(seq 1 90); do
  phase="$(k -n "$NS" get pod -l "app=$APP" -o jsonpath='{.items[0].status.phase}' 2>/dev/null)"
  [ "$phase" = "Running" ] && break
  sleep 2
done
[ "$phase" = "Running" ] || die "the $APP pod did not start (phase: ${phase:-none})"

echo
"$HERE/check.sh" premise || die "the lab did not come up in its designed broken state"
echo
suffix=""
[ "$LAB" = "01" ] || suffix=" LAB=$LAB"
cat <<MSG
Lab $LAB is up, and broken on purpose.

  Task:  $LAB_DIR/BRIEF.md
  Check: make check$suffix
  Hints: make hints$suffix          (then: make hints$suffix LEVEL=2, 3, 4)
  Reset: make reset$suffix
  Done:  make down$suffix
MSG
