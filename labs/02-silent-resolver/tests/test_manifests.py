#!/usr/bin/env python3
"""Invariants the lab depends on, checked without a cluster.

    python3 labs/02-silent-resolver/tests/test_manifests.py

These are not Kubernetes validators. They assert the specific things the lab
would stop teaching if someone edited them by accident: the fault, the healthy
backend, the isolation from the cluster's own resolver, and the fix.
"""
import glob
import os
import unittest

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
LAB = os.path.dirname(HERE)


def load(path):
    with open(path) as handle:
        return [d for d in yaml.safe_load_all(handle) if d]


def objects():
    found = {}
    for path in sorted(glob.glob(os.path.join(LAB, "manifests", "*.yaml"))):
        for doc in load(path):
            found[(doc["kind"], doc["metadata"]["name"])] = doc
    return found


class ManifestTest(unittest.TestCase):
    def setUp(self):
        self.obj = objects()
        self.app = self.obj[("Deployment", "checkout-api")]["spec"]["template"]["spec"]
        self.fix = load(os.path.join(LAB, "solution", "fix.yaml"))[0]
        self.fixpod = self.fix["spec"]["template"]["spec"]

    def env(self, pod, name):
        for item in pod["containers"][0].get("env", []):
            if item["name"] == name:
                return item["value"]
        return None

    def test_namespace(self):
        self.assertIn(("Namespace", "lab-checkout"), self.obj)

    def test_backend_is_healthy_and_named(self):
        deploy = self.obj[("Deployment", "cart-api")]["spec"]
        self.assertEqual(deploy["replicas"], 1)
        svc = self.obj[("Service", "cart-api")]["spec"]
        self.assertEqual(svc["selector"], {"app": "cart-api"})

    def test_the_fault_is_a_pinned_resolver(self):
        # The pod is told to use one nameserver, and it is not the cluster's.
        self.assertEqual(self.app["dnsPolicy"], "None")
        self.assertEqual(self.app["dnsConfig"]["nameservers"], ["10.96.0.53"])
        # Everything else about the config looks like normal cluster DNS, which
        # is what makes it hard to see.
        self.assertIn("svc.cluster.local", self.app["dnsConfig"]["searches"])
        self.assertEqual(self.env(self.app, "UPSTREAM_HOST"), "cart")
        self.assertNotIn(".", self.env(self.app, "UPSTREAM_HOST"))

    def test_the_lab_does_not_touch_the_cluster_resolver(self):
        # A broken CoreDNS would break every namespace, including the ones the
        # learner is not looking at. This lab stays inside lab-checkout.
        for (kind, name), doc in self.obj.items():
            self.assertNotEqual(doc["metadata"].get("namespace"), "kube-system",
                                "%s/%s lives in kube-system" % (kind, name))

    def test_the_app_has_no_pods_behind_its_service_until_it_is_ready(self):
        self.assertEqual(self.obj[("Service", "checkout-api")]["spec"]["selector"],
                         {"app": "checkout-api"})
        probe = self.app["containers"][0]["readinessProbe"]["httpGet"]
        self.assertEqual(probe["path"], "/readyz")

    def test_the_fix_stops_pinning_and_keeps_the_name(self):
        self.assertNotIn("dnsPolicy", self.fixpod)
        self.assertNotIn("dnsConfig", self.fixpod)
        self.assertEqual(self.env(self.fixpod, "UPSTREAM_HOST"), "cart")


if __name__ == "__main__":
    unittest.main(verbosity=2)
