package main

import "vendor:curl"
import "core:os"
import "core:fmt"
import "core:mem/virtual"
import "core:bufio"

main :: proc() {
    if !run() {
        os.exit(1)
    }
}

run :: proc() -> bool {
    if curl.global_init(curl.GLOBAL_DEFAULT) != .E_OK {
        fmt.eprintln("Failed to initialize curl")
        return false
    }

    defer curl.global_cleanup()
    defer free_all(context.temp_allocator)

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

        summary := game_play_round(game, &reader)
        stats_update(&stats, summary)

        switch summary.result {
        case .Won:
            fmt.println("Round won.")
            fmt.println("Points earned:", stats_calculate_points(summary))

        case .Lost:
            fmt.println("Round lost.")

        case .Quit:
            return true

        case .Error:
            fmt.eprintln("An error occurred.")
            return false
        }

        stats_display(stats)

        if !cli_play_again(&reader) {
            return true
        }
    }
}
