# Solution: lab 02, the pod that resolves nothing

Spoilers below. Read the brief first, run the checks, and only open this when
you are done or truly stuck.

## The failure in one line

The app asks for `cart`, and the lookup itself fails, because the Deployment
tells the pod to use one nameserver and that address belongs to the cluster
this app came from, not to this one.

## The diagnosis, in the order a good engineer does it

Your addresses will differ from the ones below. The shape is what matters.

### 1. Read what the app already told you

```
$ kubectl -n lab-checkout logs deploy/checkout-api
checkout-api on :8080, upstream cart:8080
{"path":"/readyz","result":{"upstream":"error","upstream_host":"cart","stage":"resolve","error":"gaierror: [Errno -3] Temporary failure in name resolution"}}
```

Three things matter in that line. `stage` is `resolve`, so the lookup failed
before any connection was attempted. There is no `upstream_ip`, because there
was no address to report. And the error is `Errno -3`, which means nobody
answered the question, as opposed to `Errno -2`, which would mean something
answered and said the name does not exist.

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
believing it. The backend pod sits in the same namespace and resolves the same
name:

```
$ kubectl -n lab-checkout exec deploy/cart-api -- nslookup cart
Server:    10.96.0.10
Address:   10.96.0.10:53

Name:      cart.lab-checkout.svc.cluster.local
Address:   10.96.187.42
```

Resolution works from one pod and fails from the other, in the same namespace,
at the same moment. Whatever is wrong is inside the pod that fails, not in the
cluster's DNS.

### 4. Read the failing pod's resolver, not the cluster's

```
$ kubectl -n lab-checkout exec deploy/checkout-api -- cat /etc/resolv.conf
nameserver 10.96.0.53
search lab-checkout.svc.cluster.local svc.cluster.local cluster.local
options ndots:5
```

Now the healthy pod's, for comparison:

```
$ kubectl -n lab-checkout exec deploy/cart-api -- cat /etc/resolv.conf
nameserver 10.96.0.10
search lab-checkout.svc.cluster.local svc.cluster.local cluster.local
options ndots:5
```

Same search list. Same options. One different number: the nameserver. Every
pod in the cluster is pointed at the DNS service, and this one is pointed at
`10.96.0.53`, where nothing is listening.

```
$ kubectl -n kube-system get svc kube-dns
NAME       TYPE        CLUSTER-IP   PORT(S)
kube-dns   ClusterIP   10.96.0.10   53/UDP,53/TCP
```

### 5. Find where that number came from

```
$ kubectl -n lab-checkout get deploy checkout-api -o yaml | grep -A10 dnsPolicy
      dnsPolicy: None
      dnsConfig:
        nameservers:
        - 10.96.0.53
        searches:
        - lab-checkout.svc.cluster.local
        - svc.cluster.local
        - cluster.local
        options:
        - name: ndots
          value: "5"
```

`dnsPolicy: None` means "do not build me a resolver config, I brought my own".
The config that follows is a hand-written copy of the normal cluster one, with
one difference: the address. That is a DNS service address copied from the
previous cluster during the node upgrade, when someone was ruling out CoreDNS
by pointing the app straight at it, and it was never removed.

### 6. Prove it before you change it

```
$ kubectl -n lab-checkout exec deploy/checkout-api -- \
    python3 -c 'import socket; print(socket.gethostbyname("cart-api.lab-checkout.svc.cluster.local"))'
socket.gaierror: [Errno -3] Temporary failure in name resolution
```

The full name fails too, and so would `kubernetes.default`. That is the tell:
this is not a name that resolves wrongly, it is a pod that cannot resolve
anything at all, including names that are not the backend's.

## Root cause

The app Deployment carries `dnsPolicy: None` with a hand-written
`dnsConfig` whose only nameserver is `10.96.0.53`, the DNS service address of
the cluster this workload was migrated from. In this cluster nothing answers
that address, so every lookup in the pod fails after the retry budget, cluster
names included. The app reports a failed lookup, never gets an address, and
stays NotReady.

The cluster's DNS is healthy. It was never asked.

## The fix

```
kubectl --context kind-dns-upgrade-lab apply -f labs/02-silent-resolver/solution/fix.yaml
make check LAB=02
```

The patch deletes `dnsPolicy` and `dnsConfig` from the Deployment, so the pod
gets the cluster resolver the same way every other pod gets it. A rollout
replaces the pod, the readiness probe passes, and `make check` turns green.

Doing the same by hand:

```
kubectl --context kind-dns-upgrade-lab -n lab-checkout edit deploy/checkout-api
```

Delete the `dnsPolicy` and `dnsConfig` blocks, save, then
`kubectl rollout status deploy/checkout-api`.

## Other fixes that work, and what they cost

**Point the pinned nameserver at this cluster's DNS service.** Read
`kubectl -n kube-system get svc kube-dns -o jsonpath='{.spec.clusterIP}'` and
put that in `dnsConfig.nameservers`. The check passes, because the pod resolves
again. It also leaves a hand-maintained copy of cluster configuration in a
workload manifest, and the next cluster rebuild breaks it in exactly the same
way. If you keep the pin, you have to own it.

**Add `hostAliases` for `cart`.** The name resolves, the app works, the check
passes. It freezes one address into the pod, so a Service recreation breaks it,
and it hides the real cause from the next person who reads the manifest.

**Restart CoreDNS.** Nothing happens. It was never asked anything. This is the
most common wrong turn in this lab, and it is worth feeling the cost of it
once: you restart a shared component in a live cluster and the symptom does not
move.

**Put the ClusterIP in `UPSTREAM_HOST`.** It works until the Service is
recreated, and it fails the check on purpose: the lab asks you to reach the
backend by name.

## What to remember

- A pod can carry its own resolver config, and nothing in the app, the Service
  or the namespace shows it. Read `/etc/resolv.conf` inside the pod that fails.
- `stage: resolve` with no `upstream_ip` means the lookup failed. `Errno -3`
  means nobody answered; `Errno -2` means something answered and said no. Those
  are different bugs with different fixes.
- Compare a failing pod with a healthy one in the same namespace. The
  difference between two working-looking manifests is the diagnosis.
- "DNS is broken" is a hypothesis, not an observation. One pod failing while
  another pod in the same namespace resolves the same name is the observation
  that kills it.
- Anything pinned by hand during an incident outlives the incident. When a
  manifest carries a copy of cluster configuration, ask what happens when the
  cluster changes.
