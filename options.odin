package main

import "core:strings"
import "core:unicode/utf8"

Difficulty :: enum {Normal, Easy, Hard}

guess_limit :: proc(difficulty: Difficulty) -> int {
    limits := [Difficulty]int{.Normal = 5, .Easy = 6, .Hard = 4}
    return limits[difficulty]
}

Options :: struct {
    player: string,
    difficulty: Difficulty,
    leaderboard: bool,
    help: bool,
}

USAGE :: `Steam Guesser [--player=NAME] [--difficulty=easy|normal|hard] [--leaderboard]
  Easy gives 6 guesses, Normal 5 (default), Hard 4.
  Win points by attempt: 100, 75, 50, 25, 15, 5.
  Misses unlock a title keyword, one screenshot, then the gallery.
  Use left/right to browse, Tab to enlarge, Ctrl+C to quit.
  Use --player to save a personal best. Guests play without saving.
  --leaderboard shows the top 10 for the selected difficulty offline.`

parse_options :: proc(args: []string) -> (Options, bool) {
    options: Options
    for arg in args {
        switch {
        case arg == "--help" || arg == "-h":
            options.help = true
        case arg == "--leaderboard":
            options.leaderboard = true
        case strings.has_prefix(arg, "--player="):
            name := strings.trim_space(strings.trim_prefix(arg, "--player="))
            if name == "" || utf8.rune_count(name) > 24 {
                return {}, false
            }
            for ch in name {
                if ch < 32 || (ch >= 127 && ch <= 159) {
                    return {}, false
                }
            }
            options.player = name
        case strings.has_prefix(arg, "--difficulty="):
            switch strings.trim_prefix(arg, "--difficulty=") {
            case "easy":   options.difficulty = .Easy
            case "normal": options.difficulty = .Normal
            case "hard":   options.difficulty = .Hard
            case: return {}, false
            }
        case: return {}, false
        }
    }
    return options, true
}
