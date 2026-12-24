# Debug Kubernetes without a walkthrough

Broken clusters you diagnose yourself. Each lab is a small Kubernetes cluster on
your laptop, a real failure, four hints if you get stuck, and a check that tells
you when it is actually fixed. No step-by-step walkthrough, no copy-paste fix.

**Lab 01: the service name that points somewhere else.**
An app calls its backend as `ledger`. The name resolves. The connection is
refused. The backend is healthy and answers fine when you call it by address.

```
make up      # a kind cluster called dns-lab, with the lab deployed and broken
make check   # are you done?
```

## The scenario

`payments-api` in `lab-payments` reaches `ledger-api` by name. It has been
failing since a migration that moved the backend into a new namespace, and
nobody can see why: the Service exists, the pods are up, and a request to the
backend's address works.

What you see:

```
$ kubectl -n lab-payments get pods
NAME                           READY   STATUS    RESTARTS
ledger-api-6b9d7f5c4d-2xk8p    1/1     Running   0
payments-api-5f7c9d8b6d-q4l2m  0/1     Running   0

$ kubectl -n lab-payments logs deploy/payments-api
{"path":"/","result":{"upstream":"error","upstream_host":"ledger","upstream_ip":"10.96.183.4","stage":"connect","error":"URLError: <urlopen error [Errno 111] Connection refused>"}}
```

The backend is Ready. The app is Running and never Ready. Nothing crashes.

## Why this one is hard

- **The name resolves.** Anyone who checks "does DNS work" with a lookup gets an
  answer and closes the ticket. The answer is the bug.
- **The error is not a DNS error.** The app reports a refused connection, which
  reads like a network or a port problem, not a naming problem.
- **There are two objects called `ledger`.** One is the backend. The other is a
  Service left over from before the migration, with nothing behind it. You find
  the second one only if you look across namespaces.
- **The mechanism is a search domain.** Short names are resolved through a list
  in `/etc/resolv.conf`, and one entry in that list does not belong to this
  namespace. Nothing in the app's own manifest looks wrong at a glance.

## What a good engineer does that a bad one does not

| | Good | Bad |
| --- | --- | --- |
| First move | Reads the error and the address in it | Restarts the pod, then CoreDNS |
| The lookup | Checks what the name resolved to | Checks that the name resolved |
| Scope | Lists every Service named `ledger` in every namespace | Looks only in the app's namespace |
| The resolver | Reads `/etc/resolv.conf` in the failing pod | Assumes the cluster resolver is broken |
| The theory | Can state the cause in one sentence before changing anything | Changes things until the symptom moves |
| The fix | Removes the thing that made the wrong answer possible | Pins the address, or adds an alias and leaves the trap |

Restarting CoreDNS is the classic wrong turn here. CoreDNS is fine. It answered
exactly what it was asked, for the namespace it was told to search.

## Hints, checks, solution

| Command | What it does |
| --- | --- |
| `make hints` | Hint 1 of 4, then `make hints LEVEL=2`, `3`, `4` |
| `make check` | Three checks, all about the outcome, with the reason for each failure |
| `make solution` | The full walkthrough, root cause, and two other fixes with their trade-offs |
| `make reset` | Back to the broken state, so you can run it again |

The check is outcome-based on purpose: any fix that makes the app reach its
backend by name passes, not only the one in `solution/`. A hardcoded address
fails, because reaching a service by name is the skill this lab tests.

## Requirements

- Docker (Docker Desktop, OrbStack, colima, or any engine `kind` can use)
- `kind` 0.20 or later, `kubectl` 1.27 or later, `make`, `jq`
- About 2 GB of RAM for the cluster, and a one-time pull of the node image
- No cloud account, no cost

Using minikube or an existing cluster instead of kind:

```
make deploy LAB_CONTEXT=minikube
```

Every script is pinned to the context you name. Your current context is never
used and never changed. `make down` only deletes the `dns-lab` kind cluster.

## Cleanup

```
make down
```

## Repo layout

```
Makefile
scripts/                    up, check, hints, reset, down; all pinned to one context
labs/01-shadowed-name/
  BRIEF.md                  the task sheet, no spoilers
  manifests/                the cluster, including the fault
  app/server.py             the app under test, standard library only
  tests/test_server.py      behaviour tests for the app, no cluster needed
  tests/test_manifests.py   the invariants the lab depends on, no cluster needed
  solution/SOLUTION.md      the walkthrough
  solution/fix.yaml         one working fix, as a patch
```

`make test` runs both test files without a cluster: the app's behaviour, and the
manifest invariants the lab would stop teaching if they drifted.

## The series

The labs share one shape: a failure that looks like something else, a
diagnosable path through it, hints that give away the layer but not the answer,
and a check that only passes when the thing actually works. Next in the queue:
a pod that resolves nothing at all after a node upgrade, and a rollout that
serves stale traffic because of an endpoint that never went away.
