"""Exercise the terminal game against a loopback Steam fixture."""
import json
import os
import time
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

ROOT = Path(__file__).resolve().parents[1]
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
            server.search = args
            data = {"success": 1, "results_html": server.results}
        else:
            app_id = args["appids"][0]
            server.picks.append(int(app_id))
            game = dict(GAME, steam_appid=int(app_id))
            data = {app_id: {"success": True, "data": game}}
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
                        f"-define:TOP_SELLERS_URL={base}/list"], cwd=ROOT, check=True)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.server.shutdown)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cwd = Path(tmp.name)
        self.cache = self.cwd / "top_sellers_us.json"
        self.server.calls = []
        self.server.fail = None
        self.server.picks = []
        self.server.search = {}
        self.server.results = ('<a data-ds-itemkey="App_11"></a>'
                               '<a data-ds-itemkey="Bundle_8"></a>'
                               '<a data-ds-itemkey="App_11"></a>'
                               '<a data-ds-itemkey="App_42"></a>')

    def play(self, *args, text="Test", code=0):
        result = subprocess.run([self.exe, *args], cwd=self.cwd, input=text,
                                env=dict(os.environ, NO_PROXY="*"),
                                text=True, capture_output=True, timeout=10)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, code, output)
        return output

    def test_exit_codes(self):
        self.play("--difficulty=bad", code=2)
        self.play("--help")
        self.assertEqual(self.server.calls, [])

    def test_download_and_cache_hit(self):
        self.assertIn("Play [REDACTED]!", self.play())
        self.assertEqual(self.server.calls, ["/list", "/details"])
        self.assertEqual(self.server.search["filter"], ["topsellers"])
        self.assertEqual(self.server.search["category1"], ["998"])
        self.assertEqual(self.server.search["count"], ["100"])
        self.assertEqual(self.server.search["cc"], ["us"])
        self.assertEqual(json.loads(self.cache.read_text()), [11, 42])
        self.server.calls.clear()
        self.assertIn("Round won", self.play())
        self.assertEqual(self.server.calls, ["/details"])

    def test_invalid_cache_refresh(self):
        for data in ("{", "[]", "[0]", "[11,11]", '[{"appid": 99}]'):
            self.cache.write_text(data)
            self.assertIn("Round won", self.play())
            self.assertEqual(len(json.loads(self.cache.read_text())), 2)

    def test_weekly_cache_expiry(self):
        self.cache.write_text("[77]")
        week = 7 * 24 * 60 * 60
        timestamp = time.time() - week + 60
        os.utime(self.cache, (timestamp, timestamp))
        self.play()
        self.assertEqual(self.server.calls, ["/details"])
        self.assertEqual(self.server.picks, [77])
        self.assertAlmostEqual(self.cache.stat().st_mtime, timestamp, places=3)
        timestamp = time.time() - week
        os.utime(self.cache, (timestamp, timestamp))
        self.server.calls.clear()
        self.play()
        self.assertEqual(self.server.calls, ["/list", "/details"])
        self.assertIn(self.server.picks[-1], (11, 42))
        self.assertEqual(json.loads(self.cache.read_text()), [11, 42])

    def test_stale_fallback(self):
        self.cache.write_text(json.dumps([11]))
        os.utime(self.cache, (1, 1))
        self.server.fail = "/list"
        self.assertIn("Round won", self.play())
        self.assertEqual(self.server.calls, ["/list", "/details"])
        self.assertEqual(self.cache.stat().st_mtime, 1)

    def test_no_cache_and_outage(self):
        self.server.fail = "/list"
        (self.cwd / "game.json").write_text('[{"appid": 999}]')
        self.assertIn("Steam Top Sellers is unavailable", self.play(code=1))
        self.assertEqual(self.server.calls, ["/list"])
        self.assertFalse(self.cache.exists())

    def test_no_individual_games(self):
        self.server.results = '<a data-ds-itemkey="Bundle_8" data-ds-appid="999"></a>'
        self.assertIn("Steam Top Sellers is unavailable", self.play(code=1))
        self.assertFalse(self.cache.exists())

    def test_bestseller_cycle(self):
        (self.cwd / "game.json").write_text('[{"appid": 999}]')
        self.play(text="Test\ny\n" * 5 + "Test")
        self.assertEqual(set(self.server.picks), {11, 42})
        self.assertEqual(len(self.server.picks), 6)
        for previous, current in zip(self.server.picks, self.server.picks[1:]):
            self.assertNotEqual(previous, current)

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
        board = self.play("--leaderboard")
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
        board = self.play("--leaderboard")
        self.assertIn("1. O'Neil  200 points", board)
        self.assertIn("2. Alex  100 points", board)
        self.assertIn("No scores", self.play("--leaderboard", "--difficulty=hard"))
        self.assertEqual(self.server.calls, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
