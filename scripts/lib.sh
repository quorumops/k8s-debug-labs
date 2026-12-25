# Shared settings for the lab scripts. Sourced, not executed.
#
# LAB picks the lab. Each lab declares its own names here, once, so that the
# scripts and the Makefile keep one shape for every lab in the series.
# Override the cluster by exporting LAB_CONTEXT (for example LAB_CONTEXT=minikube).

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "missing $1. Install it first: $2"
}

LAB="${LAB:-01}"

case "$LAB" in
  01)
    LAB_DIR="labs/01-shadowed-name"
    CLUSTER="${CLUSTER:-dns-lab}"
    DEFAULT_CONTEXT="kind-dns-lab"
    NS="lab-payments"
    EXTRA_NS="lab-legacy"
    APP="payments-api"
    UPSTREAM="ledger-api"
    ;;
  02)
    LAB_DIR="labs/02-silent-resolver"
    CLUSTER="${CLUSTER:-dns-upgrade-lab}"
    DEFAULT_CONTEXT="kind-dns-upgrade-lab"
    NS="lab-checkout"
    EXTRA_NS=""
    APP="checkout-api"
    UPSTREAM="cart-api"
    ;;
  *) die "unknown lab '$LAB' (known: 01, 02)" ;;
esac

LAB_CONTEXT="${LAB_CONTEXT:-$DEFAULT_CONTEXT}"
ALL_NS="$NS${EXTRA_NS:+ $EXTRA_NS}"

# Every kubectl call is pinned to the lab context. Your current context is
# never used and never changed.
k() { kubectl --context "$LAB_CONTEXT" "$@"; }
