import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import gateway


class GatewayTests(unittest.TestCase):
    def setUp(self):
        self.listener = {"type": "direct", "tag": "dns", "listen_port": 5353}
        self.tun = {
            "type": "tun",
            "auto_route": True,
            "route_exclude_address": ["192.0.2.0/24", "198.51.100.0/24"],
        }
        self.rule = {"type": "local", "path": "example.srs"}
        self.profile = {
            "redirect": {"inbound": "dns", "bypass": ["203.0.113.1"]},
            "config": {
                "inbounds": [self.listener, self.tun],
                "route": {"rule_set": [self.rule]},
                "outbounds": [
                    {"$ref": "node", "tag": "one"},
                    {"$ref": "node", "tag": "two", "bind_interface": "test0"},
                    {"password": {"$ref": "token"}},
                ],
            },
        }
        self.proxies = {"node": {"server_port": 443}, "token": 'dummy"\n'}

    def render(self):
        return gateway.render(self.profile, self.proxies, Path("/catalog"))

    def test_render(self):
        config, nft, plan = self.render()
        first, second, third = config["outbounds"]
        self.assertEqual(first, {"tag": "one", "server_port": 443})
        self.assertEqual(second["bind_interface"], "test0")
        self.assertEqual(third["password"], self.proxies["token"])
        self.assertEqual(config["route"]["rule_set"][0]["path"], "/catalog/example.srs")
        self.assertEqual(plan["routes"], self.tun["route_exclude_address"])
        self.assertEqual(plan["table"], "2022")
        self.assertIn("meta skuid 0 accept", nft)
        self.assertIn("ip daddr 203.0.113.1 accept", nft)
        self.assertEqual(nft.count("redirect to :5353"), 2)

    def test_invalid_inputs(self):
        for obj, key, invalid in [
            (self.profile["redirect"], "bypass", ["192.0.2.1; bad"]),
            (self.listener, "listen_port", True),
            (self.listener, "listen_port", 65536),
            (self.tun, "route_exclude_address", ["192.0.2.0/24\nbad"]),
            (self.rule, "path", "../other.srs"),
        ]:
            with self.subTest(key=key), patch.dict(obj, {key: invalid}):
                with self.assertRaises(ValueError):
                    self.render()

    def test_rule_priorities(self):
        self.tun["iproute2_table_index"] = 1234
        _, _, plan = self.render()
        installed = [
            {"priority": 103, "table": 1234},
            {"priority": 100, "table": "1234"},
            {"priority": 99, "table": "main"},
        ]
        self.assertEqual(
            list(gateway.route_rules(plan, installed)),
            [
                "pref 98 to 192.0.2.0/24 lookup main",
                "pref 97 to 198.51.100.0/24 lookup main",
            ],
        )

    def prepare(self, text):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        profile = Path(tmp.name, "profile")
        proxies = Path(tmp.name, "proxies")
        profile.write_text(text)
        proxies.write_text(json.dumps(self.proxies))
        result = subprocess.run(
            [sys.executable, gateway.__file__, "prepare", profile, proxies, "/catalog"],
            env={**os.environ, "RUNTIME_DIRECTORY": tmp.name},
            capture_output=True,
        )
        return result, Path(tmp.name, "config.json")

    def test_json5_profile_produces_plain_json(self):
        self.listener["tag"] = self.profile["redirect"]["inbound"] = "test://x/*y*/"
        text = "// private note\n{config: %s, /* another note */ redirect: %s,}" % (
            json.dumps(self.profile["config"]),
            json.dumps(self.profile["redirect"]),
        )
        result, path = self.prepare(text)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(path.read_text()), self.render()[0])

    def test_invalid_profile_fails_without_leaking_input(self):
        self.profile["config"]["outbounds"][0]["$ref"] = "sensitive-name"
        for text in (
            json.dumps(self.profile),
            "{a:1, a:'sensitive-name'}",
            "{sensitive-name",
        ):
            result, path = self.prepare(text)
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn(b"sensitive-name", result.stderr + result.stdout)
            self.assertFalse(path.exists())


if __name__ == "__main__":
    unittest.main()
