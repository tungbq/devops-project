import unittest

from server import response_for


class ResponseTest(unittest.TestCase):
    def test_health(self):
        self.assertEqual(response_for("/healthz"), (200, {"status": "ok"}))

    def test_root_reports_version(self):
        status, body = response_for("/")
        self.assertEqual(status, 200)
        self.assertIn("version", body)

    def test_unknown_path(self):
        self.assertEqual(response_for("/nope")[0], 404)


if __name__ == "__main__":
    unittest.main()
