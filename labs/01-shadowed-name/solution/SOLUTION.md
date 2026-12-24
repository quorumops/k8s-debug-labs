# Solution: lab 01, the service name that points somewhere else

Spoilers below. Read the brief first, run the checks, and only open this when
you are done or truly stuck.

## The failure in one line

The app asks for `ledger`. The cluster answers with the address of a Service
that has no pods behind it, because a leftover search domain sends the short
name to the old namespace.

## The diagnosis, in the order a good engineer does it

Your addresses will differ from the ones below. The shape is what matters.

### 1. Read what the app already told you

```
$ kubectl -n lab-payments logs deploy/payments-api
payments-api on :8080, upstream ledger:8080
{"path":"/readyz","result":{"upstream":"error","upstream_host":"ledger","upstream_ip":"10.96.183.4","stage":"connect","error":"URLError: <urlopen error [Errno 111] Connection refused>"}}
```

Two things matter in that line. `stage` is `connect`, not `resolve`, so the
name lookup succeeded. And the app printed the address it got: `10.96.183.4`.
A refused connection to a name that resolved is a different failure from a name
that does not resolve.

### 2. Check that the backend is healthy before you touch anything

```
$ kubectl -n lab-payments get pods
NAME                           READY   STATUS    RESTARTS
ledger-api-6b9d7f5c4d-2xk8p    1/1     Running   0
payments-api-5f7c9d8b6d-q4l2m  0/1     Running   0

$ kubectl -n lab-payments get endpoints ledger-api
NAME         ENDPOINTS        AGE
ledger-api   10.244.0.7:8080  4m
```

The backend is Ready and has an endpoint. The app is Running but never Ready,
because its readiness probe is the backend call itself. Nothing is crashing,
so this is not a crash loop and not a scheduling problem.

### 3. Find out where the address came from

```
$ kubectl get svc -A | grep ledger
lab-payments   ledger-api   ClusterIP   10.96.201.33   <none>   8080/TCP
lab-legacy     ledger       ClusterIP   10.96.183.4    <none>   8080/TCP
```

There it is. The app connected to `10.96.183.4`, which is `ledger` in
`lab-legacy`, not `ledger-api` in its own namespace.

```
$ kubectl -n lab-legacy get deploy,pods
NAME                     READY   UP-TO-DATE   AVAILABLE
deployment.apps/ledger   0/0     0            0
```

The old Deployment is scaled to zero. The Service was never deleted, so the
name still exists and still hands out a ClusterIP with no endpoints behind it.
Kubernetes rejects the connection immediately, which is why the error says
"refused" and not "timed out". On some cluster proxy modes the same failure
turns up as a timeout instead. Either way the tell is the same: the address in
the error is not the backend's.

### 4. Ask why the short name went there

```
$ kubectl -n lab-payments exec deploy/payments-api -- cat /etc/resolv.conf
search lab-payments.svc.cluster.local svc.cluster.local cluster.local lab-legacy.svc.cluster.local
nameserver 10.96.0.10
options ndots:5
```

The last entry in the search list does not belong to this app. `ledger` has no
dots, so the resolver tries every search domain in order: `lab-payments` has no
`ledger`, `svc` has no `ledger`, `cluster.local` has no `ledger`, and then
`lab-legacy` does. First match wins, and the first match is the dead one.

```
$ kubectl -n lab-payments get deploy payments-api -o yaml | grep -A4 dnsConfig
      dnsConfig:
        searches:
        - lab-legacy.svc.cluster.local
```

That is a migration leftover: a bridge to the old namespace that was supposed
to be temporary.

### 5. Prove it before you change it

```
$ kubectl -n lab-payments exec deploy/payments-api -- \
    python3 -c 'import socket; print(socket.gethostbyname("ledger-api.lab-payments.svc.cluster.local"))'
10.96.201.33
```

The full name resolves to the right Service. The short name does not. That
difference is the whole bug, and now you can state it in one sentence.

## Root cause

The app Deployment carries `dnsConfig.searches: [lab-legacy.svc.cluster.local]`,
a leftover from the migration. The app calls the backend by the short name
`ledger`, which matches the old `ledger` Service in `lab-legacy` before it can
ever match anything in its own namespace. That old Service has no endpoints, so
every call is refused.

DNS did its job. It answered the question it was asked. The question was wrong.

## The fix

```
kubectl --context kind-dns-lab apply -f labs/01-shadowed-name/solution/fix.yaml
make check
```

The patch does two things: it sets `UPSTREAM_HOST` to the full name
`ledger-api.lab-payments.svc.cluster.local`, and it removes the leftover search
domain from the Deployment. A rollout replaces the pod, the readiness probe
passes, and `make check` turns green.

Doing the same by hand:

```
kubectl --context kind-dns-lab -n lab-payments edit deploy/payments-api
```

Change `UPSTREAM_HOST` to `ledger-api.lab-payments.svc.cluster.local`, delete
the `dnsConfig` block, save, then `kubectl rollout status deploy/payments-api`.

## Other fixes that work, and what they cost

**Create a `ledger` Service in `lab-payments` that selects the `ledger-api`
pods.** The check passes, because the name now resolves to an address with the
backend behind it. It is the least invasive change for a live system and a
reasonable emergency move. It also leaves a second name for one thing, and the
next person has to learn which name is real.

**Delete the old `ledger` Service in `lab-legacy`.** The short name then falls
through the search list to nothing, the app fails with `stage: resolve`, and
you have traded a wrong answer for a missing one. Good cleanup, not a fix.

**Point the app at the ClusterIP.** It works until the Service is recreated,
and it fails the check on purpose: the lab asks you to reach the backend by
name.

## What to remember

- A DNS answer that arrives is not a DNS answer that is right. Check the
  address, not just whether the lookup succeeded.
- `stage: resolve` and `stage: connect` are different failures. Read the error
  before you form a theory.
- Short names are resolved through a search list. Anything appended to that
  list can capture a name that belongs to another namespace.
- Deleting a Deployment is not deleting a Service. A name with no endpoints
  behind it still resolves, and that is how a dead service keeps taking
  traffic.
