package main

import "core:strings"

Difficulty :: enum {Normal, Easy, Hard}

guess_limit :: proc(difficulty: Difficulty) -> int {
    limits := [Difficulty]int{.Normal = 3, .Easy = 4, .Hard = 2}
    return limits[difficulty]
}

Options :: struct {
    difficulty: Difficulty,
    help: bool,
}

USAGE :: `Steam Guesser [--difficulty=easy|normal|hard]
  Easy gives 4 guesses, Normal 3 (default), Hard 2.
  Start at 100 points per win and lose 25 for each wrong guess.`

parse_options :: proc(args: []string) -> (Options, bool) {
    options: Options
    for arg in args {
        switch {
        case arg == "--help" || arg == "-h":
            options.help = true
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
