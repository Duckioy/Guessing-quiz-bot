"""Exercise the compiled CLI against a loopback Steam fixture."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

ROOT = Path(__file__).resolve().parents[1]
APP = {"appid": 1, "name": "Test"}
GAME = {"steam_appid": 1, "name": "Test", "type": "game",
        "short_description": "Play Test!", "genres": [{"description": "Puzzle"}]}


class Steam(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        url = urlsplit(self.path)
        args = parse_qs(url.query)
        server = self.server
        server.calls.append(url.path)
        if server.fail == url.path:
            self.send_error(503)
            return
        if url.path == "/list":
            cursor = int(args["last_appid"][0])
            page = {"apps": [APP], "have_more_results": cursor == 0,
                    "last_appid": 0 if server.stuck else 1}
            if cursor:
                page["apps"] = [{"appid": 2, "name": "Test"}]
            data = {"response": page}
        else:
            app_id = args["appids"][0]
            data = {app_id: {"success": True, "data": dict(GAME, steam_appid=int(app_id))}}
        body = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Integration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        build = tempfile.TemporaryDirectory()
        cls.addClassCleanup(build.cleanup)
        cls.exe = Path(build.name) / "game"
        cls.server = HTTPServer(("127.0.0.1", 0), Steam)
        cls.addClassCleanup(cls.server.server_close)
        base = f"http://127.0.0.1:{cls.server.server_port}"
        subprocess.run(["odin", "build", ".", f"-out:{cls.exe}",
                        f"-define:STORE_URL={base}/details",
                        f"-define:CATALOGUE_URL={base}/list"], cwd=ROOT, check=True)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.server.shutdown)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cwd = Path(tmp.name)
        self.cache = self.cwd / "game.json"
        self.server.calls = []
        self.server.fail = None
        self.server.stuck = False

    def play(self, *args, text="Test", code=0, key="fixture"):
        result = subprocess.run([self.exe, *args], cwd=self.cwd, input=text,
                                env=dict(os.environ, STEAM_API_KEY=key, NO_PROXY="*"),
                                text=True, capture_output=True, timeout=10)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, code, output)
        return output

    def test_exit_codes(self):
        self.assertIn("not set", self.play(key="", code=1))
        self.play("--difficulty=bad", code=2)
        self.play("--help", key="")
        self.assertEqual(self.server.calls, [])

    def test_download_and_cache_hit(self):
        self.assertIn("Play [REDACTED]!", self.play())
        self.assertEqual(self.server.calls, ["/list", "/list", "/details"])
        self.assertEqual([a["appid"] for a in json.loads(self.cache.read_text())], [1, 2])
        self.server.calls.clear()
        self.assertIn("Loaded games from cache", self.play())
        self.assertEqual(self.server.calls, ["/details"])

    def test_invalid_cache_refresh(self):
        for data in ("{", "[]"):
            self.cache.write_text(data)
            self.assertIn("Downloading Succeeded", self.play())
            self.assertEqual(len(json.loads(self.cache.read_text())), 2)

    def test_stale_fallback(self):
        self.cache.write_text(json.dumps([APP]))
        os.utime(self.cache, (1, 1))
        self.server.fail = "/list"
        self.assertIn("Using old cache", self.play())
        self.assertEqual(self.cache.stat().st_mtime, 1)

    def test_no_cache_and_outage(self):
        self.server.fail = "/list"
        self.assertIn("Failed to retrieve game catalogue", self.play(code=1))
        self.assertFalse(self.cache.exists())

    def test_cursor_guard(self):
        self.server.stuck = True
        self.assertIn("cursor did not advance", self.play(code=1))
        self.assertFalse(self.cache.exists())

    def test_retry_limit(self):
        self.server.fail = "/details"
        self.play(code=1)
        self.assertEqual(self.server.calls.count("/details"), 5)

    def test_progressive_hints(self):
        out = self.play("--difficulty=easy", text="a\nb\nc\nTest")
        self.assertIn("Hint: Genre: Puzzle", out)
        self.assertIn("Hint: Starts with T", out)
        self.assertIn("Hint: Title length: 4", out)
        self.assertIn("Points earned: 25", out)
        self.assertFalse((self.cwd / "leaderboard.db").exists())
        out = self.play("--difficulty=hard", text="a\nb\n")
        self.assertEqual(out.count("Hint:"), 1)
        self.assertIn("Round lost", out)

    def test_top_ten_and_tie_order(self):
        for index in reversed(range(11)):
            self.play(f"--player=P{index:02d}")
        board = self.play("--leaderboard", key="")
        self.assertIn("1. P00 ", board)
        self.assertIn("10. P09 ", board)
        self.assertNotIn("P10", board)

    def test_database_open_failure(self):
        (self.cwd / "leaderboard.db").mkdir()
        self.assertIn("Leaderboard error", self.play("--leaderboard", code=1))

    def test_personal_bests_and_offline_ranking(self):
        self.play("--player=O'Neil", text="Test\ny\nTest")
        self.play("--player=O'Neil", text="a\nTest")
        self.play("--player=Alex")
        self.server.calls.clear()
        board = self.play("--leaderboard", key="")
        self.assertIn("1. O'Neil  200 points", board)
        self.assertIn("2. Alex  100 points", board)
        self.assertIn("No scores", self.play("--leaderboard", "--difficulty=hard", key=""))
        self.assertEqual(self.server.calls, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
