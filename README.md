# Steam Guesser

Guess Steam titles from their descriptions. The game hides the title and accepts case-insensitive guesses. Blank lines cost no attempts.

## Playing in the terminal

Use an interactive UTF-8 true-color terminal at least 48 columns wide and 15 rows high. A larger window gives screenshots more detail. Type a title and press **Enter**. Wrong answers unlock these hints in order.

1. A random keyword from the title. One-word titles reveal a random fragment. A one-character title reveals only its length.
2. The first Steam screenshot that passes the gameplay filter.
3. The filtered gallery for that game. Browse with **←** and **→** without losing your typed guess.

Screenshots open enlarged. Use **Tab** to switch between the image and the clues, **↑** and **↓** to scroll the description, **Backspace** to edit and **Ctrl+U** to clear your guess. **Ctrl+C** quits the round. After a loss, the result screen reveals the title and its Steam header artwork when available. Press **Enter** or **Y** after a round to play again, or **N** to finish.

Before displaying each hint, the game runs Tesseract locally to screen for the game title, oversized lettering, menu prompts and promotional text. It skips rejected images and updates the gallery count as you browse. If no images pass, you can continue with the text clues. The cover after a loss bypasses this check. Stylized logos or text-free promotions can slip through, and some gameplay with large text may be skipped.

Images load on demand and are cached for the round. The game requests the full Steam screenshot first and falls back to a thumbnail. Ghostty and Kitty display native images using the [Kitty graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/). Other terminals use true-color blocks. If Steam has no screenshots or an image fails, you can keep guessing. Redirected input or output uses plain text without images.

| Difficulty | Guesses | Points by winning attempt |
| --- | ---: | --- |
| Easy | 6 | 100, 75, 50, 25, 15, 5 |
| Normal (default) | 5 | 100, 75, 50, 25, 15 |
| Hard | 4 | 100, 75, 50, 25 |

### Ghostty and tmux

Run directly in Ghostty for automatic native images. Inside tmux, the game checks graphics support through passthrough. If you see blocks, check `tmux show-options -gv allow-passthrough`. If disabled, run `tmux set-option -g allow-passthrough on` in a trusted tmux session before starting the game.

To override detection, set `STEAM_GUESSER_GRAPHICS` in the shell or Compose `.env` to `tmux` for a passthrough-enabled pane, `native` for direct Ghostty or Kitty, or `blocks` for text-only terminals. Leave it unset for automatic detection.

## Run locally with Docker

Install Docker with Compose and open a terminal in the project root. The client runs interactively in your terminal. It needs no web server or exposed ports.

Build and play from the project root. No Steam API key is required.

```sh
docker compose build game
docker compose run --rm game --player=Sam --difficulty=easy
```

Omit the options for a guest game on Normal. Use `docker compose run` for interactive input. Help and leaderboards also work offline.

```sh
docker compose run --rm game --help
docker compose run --rm game --leaderboard --difficulty=easy
```

The build runs the Odin unit tests. The named volume `game-data` keeps the catalogue and scores in `/data` between runs, separate from any native files. Removing the container with `--rm` keeps the volume. Avoid `docker compose down -v` unless you want to erase that data.

On Linux, if Docker reports that it cannot create a veth pair, the optional override below shares the host network for the build and game. Use it only on a trusted machine. Include both files for subsequent runs.

```sh
docker compose -f compose.yaml -f compose.host.yaml build game
docker compose -f compose.yaml -f compose.host.yaml run --rm game --player=Sam
```

## Run without Docker

On Linux, install Odin, the development libraries for libcurl, SQLite 3.24 or later and Tesseract 5, plus Tesseract’s English data. On Debian, the OCR packages are `libtesseract-dev` and `tesseract-ocr-eng`. The native game can also read a local `.tessdata/eng.traineddata` file in the working directory. Docker includes the OCR dependencies. If your Odin installation lacks compiled STB libraries, run `sh "$(odin root)/vendor/stb/src/build_stb.sh" unix` in a writable Odin installation. Build from the project root.

```sh
odin build . -out:steam-guesser
./steam-guesser
./steam-guesser --player=Sam --difficulty=easy
./steam-guesser --leaderboard --difficulty=easy
./steam-guesser --help
```

## Scores and data

Guests play without saving. Supply a case-sensitive player name of 1–24 characters to save your best session for each difficulty in `leaderboard.db`. Scores update after each completed round. Ties favor the longest winning streak, then alphabetical name order. The local top 10 works offline without a Steam key.

The game draws randomly from up to 100 games on [Steam’s US Top Sellers list](https://store.steampowered.com/search/?filter=topsellers&category1=998&cc=us). Each ID is drawn once per cycle. Bundles and packages are skipped, and game details are checked before play.

The list is cached in `top_sellers_us.json` for seven days after each successful download. If Steam cannot refresh it, the game tries the last saved bestseller list. The old full catalogue in `game.json` is ignored. Game details still require a network connection. Both files live in the current working directory.

Exit status is 0 for a normal exit, 1 for runtime failures and 2 for invalid arguments.

## Test

```sh
odin check . -vet
odin test .
python3 tests/integration.py
```

The integration suite requires Python 3.11 or later on a POSIX system and permission to bind a loopback socket. It compiles a separate executable with local HTTP endpoints and runs each test in a temporary directory with an isolated cache and isolated SQLite database.
