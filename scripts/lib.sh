# Shared settings for the lab scripts. Sourced, not executed.
# Override the cluster by exporting LAB_CONTEXT (for example LAB_CONTEXT=minikube).
LAB_CONTEXT="${LAB_CONTEXT:-kind-dns-lab}"
CLUSTER="${CLUSTER:-dns-lab}"
LAB_DIR="labs/01-shadowed-name"

NS="lab-payments"
LEGACY_NS="lab-legacy"
APP="payments-api"
UPSTREAM="ledger-api"

# Every kubectl call is pinned to the lab context. Your current context is
# never used and never changed.
k() { kubectl --context "$LAB_CONTEXT" "$@"; }

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "missing $1. Install it first: $2"
}
