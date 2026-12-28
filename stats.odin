package main

import "core:fmt"

POINTS_PER_WIN :: 100
POINTS_PER_EXTRA_GUESS :: 25

Player_Stats :: struct {
    round_played:   int,
    wins:           int,
    losses:         int,
    score:         int,
    streak:         int,
    best_streak:    int,
}

stats_update :: proc(
    stats: ^Player_Stats,
    summary: Game_Round_Summary,
    difficulty: Difficulty = .Normal,
) {
    switch summary.result {
    case .Won:
        stats.round_played += 1
        stats.wins += 1
        stats.score += stats_calculate_points(summary, difficulty)
        stats.streak += 1
        if stats.streak > stats.best_streak {
            stats.best_streak = stats.streak
        }

    case .Lost:
        stats.round_played += 1
        stats.losses += 1
        stats.streak = 0

    case .Quit, .Error:
        return
    }
}

stats_display :: proc(stats: Player_Stats) {
    fmt.println("\n===== PLAYER STATISTICS =====")
    fmt.println("Rounds played:", stats.round_played)
    fmt.println("Wins:", stats.wins)
    fmt.println("Losses:", stats.losses)
    fmt.println("Score:", stats.score)
    fmt.println("Current streak:", stats.streak)
    fmt.println("Best streak:", stats.best_streak)
    fmt.printf("Win rate: %.2f%%\n", stats_win_rate(stats))
}

stats_win_rate :: proc(stats: Player_Stats) -> f64 {
    if stats.round_played == 0 {
        return 0
    }

    return (f64(stats.wins)/f64(stats.round_played)) * 100
}

stats_calculate_points :: proc(
    summary: Game_Round_Summary,
    difficulty: Difficulty = .Normal,
) -> int {
    if summary.result != .Won ||
       summary.attempt_used < 1 ||
       summary.attempt_used > guess_limit(difficulty) {
        return 0
    }
    
    points := POINTS_PER_WIN - (summary.attempt_used - 1) * POINTS_PER_EXTRA_GUESS

    return max(0, points)
}
