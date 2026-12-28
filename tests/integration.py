"""Exercise the terminal game against a loopback Steam fixture."""
import json
import os
import pty
import select
import termios
import time
from pathlib import Path
import struct
import subprocess
import zlib
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

ROOT = Path(__file__).resolve().parents[1]
GAME = {"steam_appid": 1, "name": "Test", "type": "game",
        "short_description": "Play Test!", "genres": [{"description": "Puzzle"}]}


def title_card(small=False):
    # A black and white test banner that reads "THE CAT".
    text = [
        "11111 10001 11111   01111 01110 11111",
        "00100 10001 10000   10000 10001 00100",
        "00100 10001 10000   10000 10001 00100",
        "00100 11111 11110   10000 11111 00100",
        "00100 10001 10000   10000 10001 00100",
        "00100 10001 10000   10000 10001 00100",
        "00100 10001 11111   01111 10001 00100",
    ]
    pixels = bytearray()
    for row in [" " * 37] * 8 + text + [" " * 37] * 8:
        pixels.extend(bytes(0 if c == "1" else 255 for c in "  " + row + "  " for _ in range(10)) * 10)
    if small:
        # The title occupies less than 1/8 of the frame height, so detection
        # must use the recognized words, not the large-letter heuristic.
        rows = [b"\xff" * 1024] * 192
        rows += [b"\xff" * 307 + pixels[i:i+410] + b"\xff" * 307
                 for i in range(0, len(pixels), 410)]
        return b"P5\n1024 614\n255\n" + b"".join(rows + rows[:192])
    return b"P5\n410 230\n255\n" + pixels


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
        if url.path.startswith("/details/thumb/") and not server.thumbnails:
            self.send_error(404)
            return
        if url.path.startswith("/details/"):
            # The larger fixture exercises resizing and multi-chunk transmission.
            color = b"\xff\x00\x00" if url.path.endswith("1") else b"\x00\xff\x00"
            if url.path in server.title_cards:
                body = title_card(small=url.path == "/details/2")
            elif server.large:
                def chunk(kind, data):
                    return (struct.pack(">I", len(data)) + kind + data +
                            struct.pack(">I", zlib.crc32(kind + data)))
                header = struct.pack(">IIBBBBB", 1920, 1080, 8, 2, 0, 0, 0)
                rows = (b"\x00" + color * 1920) * 1080
                body = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                        chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
            else:
                body = b"P6\n4 2\n255\n" + color * 8
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if url.path == "/list":
            server.search = args
            data = {"success": 1, "results_html": server.results}
        else:
            app_id = args["appids"][0]
            server.picks.append(int(app_id))
            game = dict(GAME, steam_appid=int(app_id))
            base = f"http://127.0.0.1:{server.server_port}/details"
            game["header_image"] = f"{base}/header"
            if server.gallery:
                game.update(name="The Cat", screenshots=[
                    {"path_full": f"{base}/{i}", "path_thumbnail": f"{base}/thumb/{i}"} for i in (1, 2)])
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
        self.server.gallery = False
        self.server.thumbnails = False
        self.server.large = False
        self.server.title_cards = set()
        if (ROOT / ".tessdata/eng.traineddata").exists():
            (self.cwd / ".tessdata").symlink_to(ROOT / ".tessdata", target_is_directory=True)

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
        self.assertIn("Hint: Keyword:", out)
        self.assertIn("No Steam screenshots", out)
        self.assertIn("Points earned: 25", out)
        self.assertFalse((self.cwd / "leaderboard.db").exists())
        out = self.play("--difficulty=hard", text="a\nb\nc\nd\n")
        self.assertEqual(out.count("Hint:"), 3)
        self.assertIn("Round lost", out)

    def terminal_game(self, term="xterm-256color", size=(24, 80)):
        master, slave = pty.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        termios.tcsetwinsize(slave, size)
        saved = termios.tcgetattr(slave)
        proc = subprocess.Popen([self.exe, "--difficulty=hard"], cwd=self.cwd,
                                stdin=slave, stdout=slave, stderr=slave,
                                env=dict(os.environ, TERM=term, TERM_PROGRAM="", STEAM_GUESSER_GRAPHICS="", NO_PROXY="*"))
        self.addCleanup(proc.wait)
        self.addCleanup(proc.kill)

        def expect(keys, marker):
            if keys:
                os.write(master, keys)
            deadline = time.monotonic() + 5
            data = bytearray()
            start = 0
            while data.find(marker, start) < 0:
                if not select.select([master], [], [], max(0, deadline-time.monotonic()))[0]:
                    self.fail(f"Missing {marker!r}, received {data[-500:]!r}")
                start = max(0, len(data)-len(marker)+1)
                data.extend(os.read(master, 65536))
            return data

        def finish(key):
            tail = expect(key, b"\x1b[?1049l")
            self.assertEqual(proc.wait(timeout=5), 0)
            self.assertEqual(termios.tcgetattr(slave), saved)
            self.assertTrue(tail.endswith(b"\x1b[?1049l"))
            self.assertFalse(select.select([master], [], [], 0)[0])

        initial = expect(b"", b"GUESS THE TITLE")
        self.assertTrue(initial.startswith((b"\x1b[?1049h", b"\x1bPtmux;")), initial[:120])
        if term == "tmux-256color":
            self.assertIn(b"\x1bPtmux;\x1b\x1b_Ga=q,i=9173", initial)
        return expect, finish

    def test_cached_session_has_no_shell_output(self):
        self.cache.write_text(json.dumps([11]))
        expect, finish = self.terminal_game()
        expect(b"Test\r", b"\x1b[0m Quit")
        replay = expect(b"y", b"GUESS THE TITLE")
        self.assertIn(b"\x1b[?1049l\x1b[?1049h", replay)
        finish(b"\x03")

    def test_loss_reveals_header_and_replay_controls(self):
        expect, finish = self.terminal_game("xterm-ghostty")
        expect(b"a\rb\rc\r", b"Miss 3")
        self.assertNotIn("/details/header", self.server.calls)
        frame = expect(b"d\r", b"\x1b[0m Quit")
        self.assertIn(b"The answer was", frame)
        self.assertIn(b"Test", frame)
        self.assertIn(b"\x1b_Ga=T,f=24", frame)
        self.assertEqual(frame.count(b"48;2;94;234;212m"), 3)
        self.assertEqual(self.server.calls.count("/details/header"), 1)
        expect(b"y", b"GUESS THE TITLE")
        finish(b"\x03")

    def test_loss_with_broken_header(self):
        self.server.fail = "/details/header"
        expect, finish = self.terminal_game(size=(15, 48))
        frame = expect(b"a\rb\rc\rd\r", b"\x1b[0m Quit")
        self.assertIn(b"The answer was", frame)
        self.assertIn(b"Test", frame)
        self.assertIn(b"Next round", frame)
        self.assertIn("/details/header", self.server.calls)
        finish(b"n")

    def test_win_does_not_load_header(self):
        expect, finish = self.terminal_game()
        frame = expect(b"Test\r", b"\x1b[0m Quit")
        self.assertIn(b"+100 points", frame)
        self.assertEqual(frame.count(b"48;2;94;234;212m"), 3)
        self.assertNotIn("/details/header", self.server.calls)
        expect(b"\r", b"GUESS THE TITLE")
        finish(b"\x03")

    def test_interactive_gallery(self):
        self.server.gallery = True
        expect, finish = self.terminal_game()
        expect(b"x\r", b"Cat")
        self.assertNotIn("/details/1", self.server.calls)
        expect(b"y\r", b"38;2;255;0;0m")
        expect(b"\x1b[Cz\r", b"Gallery  1 / 2")
        self.assertNotIn("/details/2", self.server.calls)
        expect(b"The \x1b[C", b"38;2;0;255;0m")
        expect(b"\t", b"Gallery  2 / 2")
        expect(b"\x1b[D", b"Gallery  1 / 2")
        expect(b"Cax\x7ft\r", b"+25 points")
        self.assertEqual(self.server.calls.count("/details/1"), 1)
        self.assertEqual(self.server.calls.count("/details/2"), 1)
        finish(b"n")

    def test_kitty_image(self):
        self.server.gallery = True
        expect, finish = self.terminal_game("xterm-kitty")
        frame = expect(b"a\rb\r", b"m=0;/wAA")
        self.assertIn(b"\x1b_Ga=T,f=24", frame)
        finish(b"\x03")

    def test_ghostty_full_size_first(self):
        self.server.gallery = True
        self.server.thumbnails = True
        expect, finish = self.terminal_game("xterm-ghostty", (33, 137))
        frame = expect(b"a\rb\r", b"m=0;/wAA")
        self.assertIn(b"\x1b_Ga=T,f=24", frame)
        self.assertIn(b"c=116,r=29,", frame)
        self.assertNotIn("/details/thumb/1", self.server.calls)
        finish(b"\x03")

    def test_ghostty_multi_chunk(self):
        self.server.gallery = True
        self.server.large = True
        expect, finish = self.terminal_game("xterm-ghostty")
        frame = expect(b"a\rb\r", b"Tab Clues")
        self.assertIn(b"s=1136,v=639,c=71,r=19,", frame)
        self.assertIn(b"m=1;", frame)
        self.assertIn(b"\x1b_Gm=0;", frame)
        finish(b"\x03")

    def test_tmux_graphics(self):
        self.server.gallery = True
        expect, finish = self.terminal_game("tmux-256color", (90, 240))
        frame = expect(b"The \x1b_Gi=9173;OK\x1b\\x\ry\r", "\U0010eeee\u0305\u0305".encode())
        self.assertIn(b"\x1bPtmux;\x1b\x1b_Ga=T", frame)
        self.assertIn(b"U=1,", frame)
        expect(b"The Cat\r", b"+50 points")
        finish(b"n")

    def test_tmux_fallback_and_thumbnail(self):
        self.server.gallery = True
        self.server.thumbnails = True
        self.server.fail = "/details/1"
        expect, finish = self.terminal_game("tmux-256color", (15, 48))
        expect(b"a\rb\r", b"38;2;255;0;0m")
        self.assertEqual(self.server.calls[-2:], ["/details/1", "/details/thumb/1"])
        finish(b"\x03")

    def test_terminal_quit_and_missing_screenshots(self):
        expect, finish = self.terminal_game()
        expect(b"x\ry\r", b"No Steam screenshots")
        finish(b"\x03")

    def test_title_card_is_skipped_before_first_image(self):
        self.server.gallery = True
        self.server.title_cards = {"/details/1"}
        expect, finish = self.terminal_game("xterm-ghostty")
        frame = expect(b"x\ry\r", b"Tab Clues")
        self.assertIn(b"s=4,v=2,", frame)
        self.assertNotIn(b"s=410,v=230,", frame)
        self.assertEqual(self.server.calls[-2:], ["/details/1", "/details/2"])
        expect(b"z\r", b"Gallery  1 / 1")
        finish(b"\x04")

    def test_title_card_removed_when_browsing(self):
        self.server.gallery = True
        self.server.title_cards = {"/details/2"}
        expect, finish = self.terminal_game("xterm-ghostty")
        expect(b"x\ry\rz\r", b"Gallery  1 / 2")
        frame = expect(b"\x1b[C", b"Gallery  1 / 1")
        self.assertNotIn(b"s=410,v=230,", frame)
        self.assertEqual(self.server.calls.count("/details/2"), 1)
        finish(b"\x04")

    def test_no_safe_scene_still_allows_guesses_and_loss_cover(self):
        self.server.gallery = True
        self.server.title_cards = {"/details/1", "/details/2", "/details/header"}
        expect, finish = self.terminal_game("xterm-ghostty")
        frame = expect(b"x\ry\r", b"No gameplay screenshots")
        self.assertNotIn(b"a=T,f=24", frame)
        frame = expect(b"z\rw\r", b"\x1b[0m Quit")
        self.assertIn(b"The answer was", frame)
        self.assertIn(b"s=410,v=230,", frame)
        finish(b"n")

    def test_failed_screenshot_keeps_gallery_usable(self):
        self.server.gallery = True
        self.server.fail = "/details/1"
        expect, finish = self.terminal_game()
        expect(b"x\ry\r", b"38;2;0;255;0m")
        expect(b"z\r", b"Gallery  1 / 1")
        finish(b"\x04")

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
