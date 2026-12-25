# Debug Kubernetes without a walkthrough

Broken clusters you diagnose yourself. Each lab is a small kind cluster on your
laptop, one real failure, four hints if you get stuck, and a check that tells
you when it is actually fixed. No step-by-step walkthrough, no copy-paste fix.

| Lab | The failure | What it teaches |
| --- | --- | --- |
| [01 shadowed-name](labs/01-shadowed-name/BRIEF.md) | An app calls its backend as `ledger`. The name resolves, the connection is refused, and the backend is healthy when you call it by address. | A DNS answer that arrives is not an answer that is right. |
| [02 silent-resolver](labs/02-silent-resolver/BRIEF.md) | After a node upgrade, an app resolves nothing at all: not its backend, not any name in the cluster. | "DNS is broken" and "this pod never asked the cluster's DNS" look identical from inside the app. |

```
make up            # lab 01: a kind cluster called dns-lab, deployed and broken
make check         # are you done?

make up LAB=02     # lab 02: its own cluster, dns-upgrade-lab
make check LAB=02
```

## Why these are hard

**Lab 01.** The name resolves, so anyone who checks "does DNS work" with a
lookup gets an answer and closes the ticket. The answer is the bug. The error
the app reports is a refused connection, which reads like a network or a port
problem. There are two objects called `ledger` in the cluster, and you find the
second one only if you look across namespaces. The mechanism is a search
domain: one entry in `/etc/resolv.conf` that does not belong to the app's own
namespace.

**Lab 02.** Nothing resolves, so the obvious conclusion is that cluster DNS is
down. It is not: the pod never asks it. One pod fails while another pod in the
same namespace resolves the same name at the same moment, and nothing in the
app, the Service or the namespace shows why. One field in the pod spec decides
which resolver the pod gets, and it is the field nobody reads. The trigger is a
node upgrade, which nobody thinks of as a DNS change.

## What a good engineer does that a bad one does not

| | Good | Bad |
| --- | --- | --- |
| First move | Reads the error, and the address in it | Restarts the pod, then CoreDNS |
| The lookup | Checks what the name resolved to, and whether it resolved at all | Checks that DNS is running |
| Scope | Compares the failing pod with a working one | Looks only at the app's namespace, or only at the cluster |
| The resolver | Reads `/etc/resolv.conf` inside the failing pod | Assumes the cluster resolver is broken |
| The theory | Can state the cause in one sentence before changing anything | Changes things until the symptom moves |
| The fix | Removes the thing that made the wrong answer possible | Pins the address, or adds an alias and leaves the trap |

Restarting CoreDNS is the classic wrong turn in both labs. In 01 it answered
exactly what it was asked, for the namespace it was told to search. In 02 it
was never asked anything.

## What every lab gives you

| Command | What it does |
| --- | --- |
| `make hints` | Hint 1 of 4, then `make hints LEVEL=2`, `3`, `4` |
| `make check` | Three checks, all about the outcome, with the reason for each failure |
| `make solution` | The full walkthrough, root cause, and other fixes with their trade-offs |
| `make reset` | Back to the broken state, so you can run it again |

Add `LAB=02` to any of them for the second lab. The check is outcome-based on
purpose: any fix that makes the app reach its backend by name passes, not only
the one in `solution/`. A hardcoded address fails, because reaching a service
by name is the skill these labs test.

## The shape every lab follows

One real fault, in the lab's own namespace, and nothing else broken. Four hints
that name the layer and not the answer. No walkthrough in the brief. A check
that grades the outcome. A reset that puts it back exactly as it started.

Every lab also proves itself before it is published: in CI the cluster comes up,
the lab deploys, the premise is checked, the check must fail, the documented fix
is applied, and the check must pass. A lab that stops being broken fails its own
build.

## Requirements

- Docker (Docker Desktop, OrbStack, colima, or any engine `kind` can use)
- `kind` 0.20 or later, `kubectl` 1.27 or later, `make`, `jq`
- About 2 GB of RAM per cluster, and a one-time pull of the node image
- No cloud account, no cost

Using minikube or an existing cluster instead of kind:

```
make deploy LAB=02 LAB_CONTEXT=minikube
```

Every script is pinned to the context you name. Your current context is never
used and never changed. `make down` only deletes the lab's own kind cluster.

## Cleanup

```
make down            # lab 01
make down LAB=02     # lab 02
```

## Repo layout

```
Makefile                    up, check, hints, reset, down; LAB picks the lab
scripts/                    one set of scripts for every lab, pinned to one context
  lib.sh                    each lab's names, in one place
labs/01-shadowed-name/
labs/02-silent-resolver/
  BRIEF.md                  the task sheet, no spoilers
  manifests/                the cluster, including the fault
  app/server.py             the app under test, standard library only
  tests/test_server.py      behaviour tests for the app, no cluster needed
  tests/test_manifests.py   the invariants the lab depends on, no cluster needed
  solution/SOLUTION.md      the walkthrough
  solution/fix.yaml         one working fix, as a patch
```

`make test` runs both test files for the current lab without a cluster: the
app's behaviour, and the manifest invariants the lab would stop teaching if
they drifted.

## The series

The labs share one shape: a failure that looks like something else, a
diagnosable path through it, hints that give away the layer but not the answer,
and a check that only passes when the thing actually works. Next in the queue:
a rollout that serves stale traffic because of an endpoint that never went away.
