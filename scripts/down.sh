#!/usr/bin/env bash
# down.sh: deletes the lab cluster. Nothing else is touched.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"

if command -v kind >/dev/null 2>&1 && kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  kind delete cluster --name "$CLUSTER"
else
  echo "No kind cluster named '$CLUSTER'."
  echo "If you deployed into another context, remove the lab namespaces yourself:"
  echo "  kubectl --context $LAB_CONTEXT delete namespace $NS $LEGACY_NS"
fi
