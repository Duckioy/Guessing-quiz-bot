package main

import "core:strings"
import "core:unicode/utf8"

Difficulty :: enum {Normal, Easy, Hard}

guess_limit :: proc(difficulty: Difficulty) -> int {
    limits := [Difficulty]int{.Normal = 3, .Easy = 4, .Hard = 2}
    return limits[difficulty]
}

Options :: struct {
    player: string,
    difficulty: Difficulty,
    leaderboard: bool,
    help: bool,
}

USAGE :: `Steam Guesser [--player=NAME] [--difficulty=easy|normal|hard] [--leaderboard]
  Easy gives 4 guesses, Normal 3 (default), Hard 2.
  Start at 100 points per win and lose 25 for each wrong guess.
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
