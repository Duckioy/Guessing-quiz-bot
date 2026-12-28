# Steam Guesser

Guess Steam titles from their descriptions. The game hides the title and accepts case-insensitive guesses. Blank lines cost no attempts.

## Run locally with Docker

Install Docker with Compose and open a terminal in the project root. The client runs interactively in your terminal. It needs no web server or exposed ports.

1. Run `cp .env.example .env` once and put your Steam Web API key after `STEAM_API_KEY=` in `.env`. You can also export the variable in your shell. Keep the key private.
2. Build and play with the following commands.

```sh
docker compose build game
docker compose run --rm game --player=Sam --difficulty=easy
```

Omit the options for a guest game on Normal. Use `docker compose run` for interactive input. These commands also work without an API key after building.

```sh
docker compose run --rm game --help
docker compose run --rm game --leaderboard --difficulty=easy
```

The build runs the Odin unit tests. Compose passes the API key at runtime. The named volume `game-data` keeps the catalogue and scores in `/data` between runs, separate from any native files. Removing the container with `--rm` keeps the volume. Avoid `docker compose down -v` unless you want to erase that data.

On Linux, if Docker reports that it cannot create a veth pair, the optional override below shares the host network for the build and game. Use it only on a trusted machine. Include both files for subsequent runs.

```sh
docker compose -f compose.yaml -f compose.host.yaml build game
docker compose -f compose.yaml -f compose.host.yaml run --rm game --player=Sam
```

## Run without Docker

Install Odin and the development libraries for libcurl and SQLite 3.24 or later. Build from the project root. Set `STEAM_API_KEY` in your environment before playing.

```sh
odin build . -out:steam-guesser
./steam-guesser
./steam-guesser --player=Sam --difficulty=easy
./steam-guesser --leaderboard --difficulty=easy
./steam-guesser --help
```

| Difficulty | Guesses | Hints after misses | Points by winning attempt |
| --- | ---: | --- | --- |
| Easy | 4 | Genre, first character, title length | 100, 75, 50, 25 |
| Normal (default) | 3 | Genre, first character | 100, 75, 50 |
| Hard | 2 | Genre | 100, 75 |

Hints appear only while guesses remain. A free-to-play hint substitutes for missing genre text or a title hint that could give away a single-character answer.

Choose Y to keep playing and add to your session score. Choose N to finish. Guests play without saving. Supply a case-sensitive player name of 1–24 characters to save your best session for each difficulty in `leaderboard.db`. Scores update after each completed round. Ties favor the longest winning streak, then alphabetical name order. The local top 10 works offline without a Steam key.

The game caches the catalogue in `game.json` for 24 hours and tries an older copy if refreshing fails. Game details still require a network connection. Both files live in the current working directory.

Exit status is 0 for a normal exit, 1 for runtime failures and 2 for invalid arguments.

## Test

```sh
odin check . -vet
odin test .
python3 tests/integration.py
```

The integration suite requires Python 3 and permission to bind a loopback socket. It compiles a separate executable with local HTTP endpoints and runs each test in a temporary directory with a dummy key, isolated cache and isolated SQLite database.
