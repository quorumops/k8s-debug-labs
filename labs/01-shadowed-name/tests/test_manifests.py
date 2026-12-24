#!/usr/bin/env python3
"""Invariants the lab depends on, checked without a cluster.

    python3 labs/01-shadowed-name/tests/test_manifests.py

These are not Kubernetes validators. They assert the specific things the lab
would stop teaching if someone edited them by accident: the fault, the healthy
backend, the dead legacy Service, and the fix.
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
        self.app = self.obj[("Deployment", "payments-api")]["spec"]["template"]["spec"]
        self.fix = load(os.path.join(LAB, "solution", "fix.yaml"))[0]
        self.fixpod = self.fix["spec"]["template"]["spec"]

    def env(self, pod, name):
        for item in pod["containers"][0].get("env", []):
            if item["name"] == name:
                return item["value"]
        return None

    def test_namespaces(self):
        for ns in ("lab-payments", "lab-legacy"):
            self.assertIn(("Namespace", ns), self.obj)

    def test_backend_is_healthy_and_named(self):
        deploy = self.obj[("Deployment", "ledger-api")]["spec"]
        self.assertEqual(deploy["replicas"], 1)
        svc = self.obj[("Service", "ledger-api")]["spec"]
        self.assertEqual(svc["selector"], {"app": "ledger-api"})

    def test_legacy_name_exists_with_nothing_behind_it(self):
        self.assertEqual(self.obj[("Deployment", "ledger")]["spec"]["replicas"], 0)
        svc = self.obj[("Service", "ledger")]["spec"]
        self.assertEqual(svc["selector"], {"app": "ledger"})

    def test_the_fault_is_a_search_domain_and_a_short_name(self):
        self.assertEqual(self.app["dnsConfig"]["searches"],
                         ["lab-legacy.svc.cluster.local"])
        self.assertEqual(self.env(self.app, "UPSTREAM_HOST"), "ledger")
        self.assertNotIn(".", self.env(self.app, "UPSTREAM_HOST"))

    def test_the_app_has_no_pods_behind_its_service_until_it_is_ready(self):
        self.assertEqual(self.obj[("Service", "payments-api")]["spec"]["selector"],
                         {"app": "payments-api"})
        probe = self.app["containers"][0]["readinessProbe"]["httpGet"]
        self.assertEqual(probe["path"], "/readyz")

    def test_the_fix_uses_a_full_name_and_drops_the_bridge(self):
        host = self.env(self.fixpod, "UPSTREAM_HOST")
        self.assertEqual(host, "ledger-api.lab-payments.svc.cluster.local")
        self.assertNotIn("dnsConfig", self.fixpod)


if __name__ == "__main__":
    unittest.main(verbosity=2)
