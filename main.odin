package main

import "vendor:curl"
import "core:os"
import "core:fmt"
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

    sellers := cached_top_sellers()
    if sellers.count == 0 {
        fmt.eprintln("Steam Top Sellers is unavailable and no saved bestseller list could be loaded.")
        return false
    }

    // Initialize reader once
    reader: bufio.Reader

    bufio.reader_init(&reader, os.to_stream(os.stdin))
    defer bufio.reader_destroy(&reader)

    stats: Player_Stats

    // Game loop
    for {
        defer free_all(context.temp_allocator)

        game, found := game_get_random(
            &sellers,
            context.temp_allocator,
        )

        if !found {
            fmt.eprintln("Failed to retrieve a playable Steam Top Seller")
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
