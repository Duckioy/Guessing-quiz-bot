package main

import "vendor:curl"
import "core:os"
import "core:fmt"
import "core:mem/virtual"
import "core:bufio"

main :: proc() {
    options, valid := parse_options(os.args[1:])
    if !valid {
        fmt.eprintln("Invalid arguments. Player names must be 1–24 printable characters.")
        fmt.eprintln(USAGE)
        os.exit(2)
    }
    if options.help {
        fmt.println(USAGE)
        return
    }
    if !run(options) {
        os.exit(1)
    }
}

run :: proc(options: Options) -> bool {
    defer free_all(context.temp_allocator)
    db: Database
    if options.leaderboard || options.player != "" {
        ok: bool
        db, ok = leaderboard_open()
        if !ok {
            return false
        }
    }
    defer sqlite3_close(db)
    if options.leaderboard {
        return leaderboard_show(db, options.difficulty)
    }

    if curl.global_init(curl.GLOBAL_DEFAULT) != .E_OK {
        fmt.eprintln("Failed to initialize curl")
        return false
    }

    defer curl.global_cleanup()

    // Initialize persistent arena
    persistent_arena: virtual.Arena

    arena_err := virtual.arena_init_growing(&persistent_arena)

    if arena_err != nil {
        fmt.eprintln("Failed to initialize arena:", arena_err)
        return false
    }

    defer virtual.arena_destroy(&persistent_arena)

    persistent_allocator := virtual.arena_allocator(
        &persistent_arena,
    )

    // Retrieve API key once
    api_key, exists := os.lookup_env(
        "STEAM_API_KEY",
        persistent_allocator,
    )

    if !exists || len(api_key) == 0 {
        fmt.eprintln("STEAM_API_KEY is not set")
        return false
    }

    // Load catalogue once
    apps, ok := cache_get_games(
        api_key,
        persistent_allocator,
    )

    if !ok {
        fmt.eprintln("Failed to retrieve game catalogue")
        return false
    }

    fmt.println("Total games:", len(apps))

    // Initialize reader once
    reader: bufio.Reader

    bufio.reader_init(&reader, os.to_stream(os.stdin))
    defer bufio.reader_destroy(&reader)

    fmt.println("\n===== STEAM GUESSER =====")
    
    fmt.printf("Difficulty: %v (%d guesses)\n", options.difficulty, guess_limit(options.difficulty))
    stats: Player_Stats

    // Game loop
    defer fmt.println("Thanks for playing!")
    for {
        defer free_all(context.temp_allocator)

        game, found := game_get_random(
            apps[:],
            context.temp_allocator,
        )

        if !found {
            fmt.eprintln("Failed to retrieve random game")
            return false
        }

        summary := game_play_round(game, &reader, options.difficulty)
        stats_update(&stats, summary, options.difficulty)

        switch summary.result {
        case .Won:
            fmt.println("Round won.")
            fmt.println("Points earned:", stats_calculate_points(summary, options.difficulty))

        case .Lost:
            fmt.println("Round lost.")

        case .Quit:
            return true

        case .Error:
            fmt.eprintln("An error occurred.")
            return false
        }

        stats_display(stats)

        if db != nil && !leaderboard_save(db, options, stats) {
            return false
        }
        again, read_ok := cli_play_again(&reader)
        if !read_ok {
            fmt.eprintln("Failed to read replay choice.")
            return false
        }
        if !again {
            return db == nil || leaderboard_show(db, options.difficulty)
        }
    }
}
