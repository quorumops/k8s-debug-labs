# Solution: lab 02, the pod that resolves nothing

Spoilers below. Read the brief first, run the checks, and only open this when
you are done or truly stuck.

## The failure in one line

The app asks for `cart-api` and the lookup fails, because the Deployment tells the
pod to use the node's resolver instead of the cluster's, and the node's
resolver has never heard of a cluster name.

## The diagnosis, in the order a good engineer does it

Your addresses will differ from the ones below. The shape is what matters.

### 1. Read what the app already told you

```
$ kubectl -n lab-checkout logs deploy/checkout-api
checkout-api on :8080, upstream cart:8080
{"path":"/readyz","result":{"upstream":"error","upstream_host":"cart-api","stage":"resolve","error":"gaierror: [Errno -2] Name or service not known"}}
```

Three things matter in that line. `stage` is `resolve`, so the lookup failed
before any connection was attempted. There is no `upstream_ip`, because there
was no address to report. And the error is `Errno -2`, which means something
answered and said the name does not exist. (`Errno -3`, "temporary failure",
would mean nobody answered at all. Those are different bugs.)

### 2. Check that the backend is healthy before you touch anything

```
$ kubectl -n lab-checkout get pods
NAME                           READY   STATUS    RESTARTS
cart-api-6b9d7f5c4d-2xk8p      1/1     Running   0
checkout-api-5f7c9d8b6d-q4l2m  0/1     Running   0

$ kubectl -n lab-checkout get endpoints cart-api
NAME       ENDPOINTS        AGE
cart-api   10.244.0.9:8080  4m
```

The backend is Ready and has an endpoint. The app is Running and never Ready,
because its readiness probe is the backend call itself. Nothing is crashing, so
this is not a crash loop and not a scheduling problem.

### 3. Notice that it is only this pod

The reflex is to say "DNS is broken" and restart CoreDNS. Test that instead of
believing it. The backend pod is in the same namespace and resolves the same
name:

```
$ kubectl -n lab-checkout exec deploy/cart-api -- nslookup cart-api
Server:    10.96.0.10
Address:   10.96.0.10:53

Name:      cart-api.lab-checkout.svc.cluster.local
Address:   10.96.187.42
```

Resolution works from one pod and fails from the other, in the same namespace,
at the same moment. Whatever is wrong is inside the pod that fails.

### 4. Read the failing pod's resolver, not the cluster's

```
$ kubectl -n lab-checkout exec deploy/checkout-api -- cat /etc/resolv.conf
nameserver 10.206.0.2
options edns0 trust-ad
search .
```

Now the healthy pod's:

```
$ kubectl -n lab-checkout exec deploy/cart-api -- cat /etc/resolv.conf
search lab-checkout.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.96.0.10
options ndots:5
```

These are not the same kind of file. The healthy pod has the cluster's search
list and the DNS service. The failing pod has the node's resolver: one
nameserver from the machine's own network, no cluster search domains, and
`search .` instead of a domain list. That is a pod asking a resolver that knows
nothing about the cluster, so every cluster name comes back as "does not
exist".

```
$ kubectl -n kube-system get svc kube-dns
NAME       TYPE        CLUSTER-IP   PORT(S)
kube-dns   ClusterIP   10.96.0.10   53/UDP,53/TCP
```

The cluster's resolver is there, healthy, and being used by every other pod.

### 5. Find where the resolver came from

```
$ kubectl -n lab-checkout get deploy checkout-api -o jsonpath='{.spec.template.spec.dnsPolicy}'
Default
```

`dnsPolicy` is the field that decides which `/etc/resolv.conf` a pod gets.
`Default` means "copy the node's", which is a valid choice for a pod that only
talks to the internet. Every normal workload in a cluster uses `ClusterFirst`,
which is also the default when the field is absent. This Deployment asks for the
node's resolver, and nothing else in it looks unusual, which is why it survived
review.

That line was added during the node upgrade, when someone was ruling out
CoreDNS by pointing the app at the machine's resolver, and it was never removed.

### 6. Prove it before you change it

```
$ kubectl -n lab-checkout exec deploy/checkout-api -- \
    python3 -c 'import socket; print(socket.gethostbyname("cart-api.lab-checkout.svc.cluster.local"))'
socket.gaierror: [Errno -2] Name or service not known
```

The full name fails too, and so would `kubernetes.default`. That is the tell:
this is not a name that resolves wrongly, it is a pod that cannot resolve any
cluster name at all, because it is not talking to the cluster resolver.

## Root cause

The app Deployment sets `dnsPolicy: Default`, which makes the kubelet copy the
node's resolver configuration into the pod instead of the cluster's. The node's
resolver knows the internet and nothing about `svc.cluster.local`, so every
cluster name fails, the app never gets an address, and it stays NotReady.

The cluster's DNS is healthy. This pod never asked it.

## The fix

```
kubectl --context kind-dns-upgrade-lab apply -f labs/02-silent-resolver/solution/fix.yaml
make check LAB=02
```

The patch sets `dnsPolicy: ClusterFirst`, so the pod gets the cluster resolver
the way every other pod gets it. A rollout replaces the pod, the readiness probe
passes, and `make check` turns green.

Doing the same by hand:

```
kubectl --context kind-dns-upgrade-lab -n lab-checkout edit deploy/checkout-api
```

Change `dnsPolicy: Default` to `ClusterFirst` (or delete the line, which means
the same thing), save, then `kubectl rollout status deploy/checkout-api`.

## Other fixes that work, and what they cost

**Point the pod at the cluster's resolver with `dnsConfig`.** Add
`dnsConfig.nameservers: [<kube-dns ClusterIP>]` and the pod resolves again, and
the check passes. You have now copied a cluster address into a workload
manifest, so the next cluster rebuild breaks it the same way this one did.

**Add `hostAliases` for `cart-api`.** The name resolves, the app works, the check
passes. It freezes one address into the pod, so a Service recreation breaks it,
and it hides the real cause from the next person who reads the manifest.

**Restart CoreDNS.** Nothing happens. It was never asked anything. This is the
most common wrong turn in this lab, and it is worth feeling the cost of it once:
you restart a shared component in a live cluster and the symptom does not move.

**Put the ClusterIP in `UPSTREAM_HOST`.** It works until the Service is
recreated, and it fails the check on purpose: the lab asks you to reach the
backend by name.

## What to remember

- `dnsPolicy` decides which resolver file a pod gets. `Default` is the node's,
  `ClusterFirst` is the cluster's, and the difference is invisible from inside
  the app.
- A pod that resolves nothing at all is not evidence that cluster DNS is down.
  Compare it with a pod that works: one lookup from each settles it in seconds.
- `stage: resolve` with no `upstream_ip` means the lookup failed. `Errno -2`
  means something answered and said no; `Errno -3` means nobody answered.
- "DNS is broken" is a hypothesis, not an observation. One pod failing while
  another pod in the same namespace resolves the same name kills it.
- Anything pinned or overridden by hand during an incident outlives the
  incident. Read the fields that decide how a pod talks to the cluster, not only
  the ones that describe what it runs.
