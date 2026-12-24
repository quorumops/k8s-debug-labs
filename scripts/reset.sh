#!/usr/bin/env bash
# reset.sh: puts the lab back exactly as it started, faults included.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"
need kubectl "https://kubernetes.io/docs/tasks/tools/"

echo "Removing the lab namespaces in context $LAB_CONTEXT"
k delete namespace "$NS" "$LEGACY_NS" --ignore-not-found --wait=true >/dev/null || die "namespace deletion failed"
exec "$HERE/up.sh" --deploy-only
