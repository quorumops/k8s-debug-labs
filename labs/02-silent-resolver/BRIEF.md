# Lab 02: the pod that resolves nothing

Time box: 20 minutes. If you pass 30, take hint 1.

## Your task

`checkout-api` in namespace `lab-checkout` cannot reach its backend. It has
been failing since a node upgrade. Its pod is Running, it never becomes Ready,
and nothing in it is crashing. Make it work.

## Rules

1. The app must reach the backend **by name**. A hardcoded address is not a fix
   and the check will reject it.
2. Do not change the backend. `cart-api` is healthy and stays as it is.
3. Everything you need is inside the cluster. Nothing outside it is broken.
4. Pin your commands to the lab cluster so you cannot touch another one:

   ```
   kubectl --context kind-dns-upgrade-lab -n lab-checkout get pods
   ```

## What you have

| Command | What it does |
| --- | --- |
| `make check LAB=02` | Pass or fail, with the reason. Three checks, all about the outcome. |
| `make hints LAB=02` | Hint 1. Then `make hints LAB=02 LEVEL=2`, `3`, `4`. |
| `make reset LAB=02` | Puts the lab back exactly as it started, fault included. |
| `make solution LAB=02` | The full walkthrough. Spoiler. |

## Where to start

The app writes one JSON line per request to stdout. Start there:

```
kubectl --context kind-dns-upgrade-lab -n lab-checkout logs deploy/checkout-api
```

Then look at what the cluster has, not only at the app:

```
kubectl --context kind-dns-upgrade-lab get pods,svc,endpoints -A
```

## What counts as done

`make check LAB=02` prints three PASS lines and `Lab 02 solved.`

If you get there by a route this lab did not intend, that still counts. The
check looks at the result, not at your method. When you are done, read
`solution/SOLUTION.md` and compare the route you took with the one written
there. The difference is usually the interesting part.
