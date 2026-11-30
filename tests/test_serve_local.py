"""Loopback HTTP contract tests, using only disposable credentials and mock data."""
import http.client
import json
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import Mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from serve_local import ATTEST, PROJECT, REFRESH, MarketUnavailable, make_server


class LocalServerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory()
        cls.config = Path(cls.directory.name) / "local-cloud.json"
        cls.web_config = {"projectId": "test-project", "appId": "test-app", "apiKey": "public-test-key"}
        cls.exchange = Mock(return_value={"token": "temporary-test-attestation", "expireTimeMillis": 1999999999999})
        cls.market = Mock(return_value={"asOf": "2026-11-28", "rows": [{"crop": "Tomato"}]})
        cls.server = make_server(0, cls.config, cls.exchange, cls.market)
        cls.worker = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.worker.start()
        cls.host = "127.0.0.1:" + str(cls.server.server_port)

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.worker.join()
        cls.directory.cleanup()

    def setUp(self):
        self.config.write_text(json.dumps({"firebaseConfig": {**self.web_config, "privateKey": "must-stay-local"},
                                          "debugAppCheck": "registered-test-secret", "cloudModel": "test-model"}))
        self.config.chmod(0o600)
        self.exchange.reset_mock()
        self.market.reset_mock()
        self.market.side_effect = None

    def query(self, method, path, *, headers=None, body=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=3)
        try:
            conn.request(method, path, body=body, headers=headers or {})
            response = conn.getresponse()
            return response.status, response.headers, response.read()
        finally:
            conn.close()

    def protected(self):
        return {"Origin": "http://" + self.host, "X-Freso-Client": "field", "Sec-Fetch-Site": "same-origin"}

    def test_only_public_fields_and_no_caching(self):
        status, headers, body = self.query("GET", PROJECT)
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"configured": True, "firebaseConfig": self.web_config, "cloudModel": "test-model"})
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertIsNone(headers["Access-Control-Allow-Origin"])
        self.exchange.assert_not_called()

    def test_bad_origin_host_header_or_body_do_not_trigger_network(self):
        good = self.protected()
        for endpoint in [ATTEST, REFRESH]:
            for headers in [
                {}, {"Origin": good["Origin"]}, {"X-Freso-Client": "field"},
                {**good, "Host": "foreign.invalid"}, {**good, "Origin": "http://foreign.invalid"},
                {**good, "Origin": "null"}, {**good, "Origin": "http://localhost:" + str(self.server.server_port)},
                {**good, "Sec-Fetch-Site": "cross-site"}, {**good, "X-Freso-Client": "other"},
            ]:
                self.assertEqual(self.query("POST", endpoint, headers=headers)[0], 403)
            self.assertEqual(self.query("POST", endpoint, headers=good, body="x")[0], 400)
            self.assertEqual(self.query("GET", endpoint)[0], 405)
        for path in ["/", PROJECT]:
            self.assertEqual(self.query("GET", path, headers={"Host": "foreign.invalid"})[0], 403)
        self.exchange.assert_not_called()
        self.market.assert_not_called()

    def test_attestation_only_returns_short_lived_response(self):
        status, headers, body = self.query("POST", ATTEST, headers=self.protected())
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), self.exchange.return_value)
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertNotIn(b"registered-test-secret", body)
        self.exchange.assert_called_once()

    def test_static_shell_and_missing_private_setup(self):
        self.assertEqual(self.server.server_address[0], "127.0.0.1")
        self.assertEqual(self.query("GET", "/")[0], 200)
        self.assertEqual(self.query("GET", "/src/assistant.js")[0], 200)
        self.assertEqual(self.query("GET", "/scripts/serve_local.py")[0], 404)
        self.config.chmod(0o644)
        self.assertEqual(json.loads(self.query("GET", PROJECT)[2]), {"configured": False})
        self.assertEqual(self.query("POST", ATTEST, headers=self.protected())[0], 503)
        self.exchange.assert_not_called()

    def test_market_refresh_returns_official_snapshot_or_public_failure(self):
        status, headers, body = self.query("POST", REFRESH, headers=self.protected())
        self.assertEqual(status, 200)
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertEqual(json.loads(body), self.market.return_value)
        self.market.side_effect = MarketUnavailable("No recent quotes for the selected districts.")
        status, _, body = self.query("POST", REFRESH, headers=self.protected())
        self.assertEqual(status, 503)
        self.assertEqual(json.loads(body)["error"], str(self.market.side_effect))
        self.market.side_effect = RuntimeError("private upstream error")
        status, _, body = self.query("POST", REFRESH, headers=self.protected())
        self.assertEqual(status, 503)
        self.assertNotIn(b"private", body)
        self.exchange.assert_not_called()


if __name__ == "__main__":
    unittest.main()
