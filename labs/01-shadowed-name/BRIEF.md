# Lab 01: the service name that points somewhere else

Time box: 15 minutes. If you pass 25, take hint 1.

## Your task

`payments-api` in namespace `lab-payments` cannot reach its backend. It is
deployed, its pod is Running, and it never becomes Ready. Make it work.

## Rules

1. The app must reach the backend **by name**. A hardcoded address is not a fix
   and the check will reject it.
2. Do not change the backend. `ledger-api` is healthy and stays as it is.
3. Everything you need is inside the cluster. Nothing outside it is broken.
4. Pin your commands to the lab cluster so you cannot touch another one:

   ```
   kubectl --context kind-dns-lab -n lab-payments get pods
   ```

## What you have

| Command | What it does |
| --- | --- |
| `make check` | Pass or fail, with the reason. Three checks, all about the outcome. |
| `make hints` | Hint 1. Then `make hints LEVEL=2`, `3`, `4`. |
| `make reset` | Puts the lab back exactly as it started, fault included. |
| `make solution` | The full walkthrough. Spoiler. |

## Where to start

The app writes one JSON line per request to stdout. Start there:

```
kubectl --context kind-dns-lab -n lab-payments logs deploy/payments-api
```

Then look at what the cluster has, not only at the app:

```
kubectl --context kind-dns-lab get pods,svc,endpoints -A
```

## What counts as done

`make check` prints three PASS lines and `Lab 01 solved.`

If you get there by a route this lab did not intend, that still counts. The
check looks at the result, not at your method. When you are done, read
`solution/SOLUTION.md` and compare the route you took with the one written
there. The difference is usually the interesting part.
