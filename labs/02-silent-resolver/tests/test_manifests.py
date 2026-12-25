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

    def test_the_fault_is_the_node_resolver(self):
        # Default means "inherit the node's resolver", so no cluster name
        # resolves. Nothing else about the pod looks wrong.
        self.assertEqual(self.app["dnsPolicy"], "Default")
        self.assertNotIn("dnsConfig", self.app)
        self.assertEqual(self.env(self.app, "UPSTREAM_HOST"), "cart-api")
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

    def test_the_fix_asks_for_the_cluster_resolver(self):
        self.assertEqual(self.fixpod["dnsPolicy"], "ClusterFirst")
        self.assertNotIn("dnsConfig", self.fixpod)
        self.assertEqual(self.env(self.fixpod, "UPSTREAM_HOST"), "cart-api")


if __name__ == "__main__":
    unittest.main(verbosity=2)
