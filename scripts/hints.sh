#!/usr/bin/env bash
# hints.sh [1-4]: one hint at a time. No hint names the fix.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"

LEVEL="${1:-1}"

case "$LAB" in
  01)
    case "$LEVEL" in
      1) cat <<'H'

Hint 1 of 4: which layer.

The app says it cannot reach the backend. The backend itself is healthy: it
answers on its own address. So the failure is in the step between the name the
app uses and the address it connects to.

Start inside the app pod, not in the app code.
H
         ;;
      2) cat <<'H'

Hint 2 of 4: the three commands.

  kubectl -n lab-payments logs deploy/payments-api
  kubectl -n lab-payments exec deploy/payments-api -- cat /etc/resolv.conf
  kubectl -n lab-payments exec deploy/payments-api -- \
    python3 -c 'import socket; print(socket.gethostbyname("ledger"))'

The first line of output from the app gives you the address it tried. Compare
that address with every Service in the cluster:

  kubectl get svc -A

Then ask why the name "ledger" produced that address and not another one.
H
         ;;
      3) cat <<'H'

Hint 3 of 4: the mechanism.

A short name with no dots is not looked up as-is. The resolver walks the search
list in /etc/resolv.conf and returns the first name that exists. One entry in
that list does not belong to the app's own namespace.

There is more than one object called "ledger" in this cluster, and the app is
reaching the one you are not looking at.
H
         ;;
      4) cat <<'H'

Hint 4 of 4: almost the answer.

The search list carries a leftover bridge to lab-legacy.svc.cluster.local, from
the migration. The Service "ledger" there still exists, but its Deployment is
scaled to zero, so the address it hands out has nothing behind it.

Point the app at the real Service using its full name, and remove the leftover
bridge from the Deployment. Then make the app pick up the change.
H
         ;;
      *) printf 'usage: %s [1-4]\n' "$0"; exit 2 ;;
    esac
    ;;
  02)
    case "$LEVEL" in
      1) cat <<'H'

Hint 1 of 4: which layer.

The app cannot get an address for the backend, and it cannot get one for
anything else either. That is a resolver problem inside this pod, not a network
problem and not an app problem.

Start inside the app pod, and compare it with a pod that works.
H
         ;;
      2) cat <<'H'

Hint 2 of 4: the commands.

  kubectl -n lab-checkout logs deploy/checkout-api
  kubectl -n lab-checkout exec deploy/checkout-api -- cat /etc/resolv.conf
  kubectl -n lab-checkout exec deploy/cart-api -- cat /etc/resolv.conf

The first line of the app's log tells you which stage failed. The two files
below it are the resolver configuration of a pod that fails and a pod that
works, in the same namespace. The difference between them is the bug.

  kubectl -n kube-system get svc kube-dns
H
         ;;
      3) cat <<'H'

Hint 3 of 4: the mechanism.

A pod does not have to use the cluster's resolver. One field in the pod spec
decides where its /etc/resolv.conf comes from: the cluster's DNS, or the node's
own. A pod that inherits the node's resolver can reach the internet and cannot
reach anything inside the cluster, because the node has never heard of
svc.cluster.local.

That is why "restart the cluster DNS" does nothing here. The pod never asks it.
H
         ;;
      4) cat <<'H'

Hint 4 of 4: almost the answer.

The app Deployment sets dnsPolicy: Default. That means "copy the node's
resolver", so the pod asks the machine's DNS server, which answers "no such
name" for everything in the cluster. It was set during the node upgrade, to rule
out CoreDNS, and never removed.

Ask for the cluster's resolver instead (dnsPolicy: ClusterFirst, which is what
every other pod gets by default), then make the app pick up the change.
H
         ;;
      *) printf 'usage: %s [1-4]\n' "$0"; exit 2 ;;
    esac
    ;;
esac
