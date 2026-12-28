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

        again, round_ok := play_and_save(game, &reader, &stats, options, db)
        if !round_ok {
            fmt.eprintln("Round could not be completed.")
            return false
        }
        if !again {
            return db == nil || leaderboard_show(db, options.difficulty)
        }
    }
}

play_and_save :: proc(game: Steam_Game_Data, reader: ^bufio.Reader, stats: ^Player_Stats,
                      options: Options, db: Database) -> (again, ok: bool) {
    screen: Round_UI
    ui := tui_open(&screen, len(game.screenshots), stats^)
    defer tui_close(ui)
    summary := game_play_round(game, reader, options.difficulty, ui)
    if summary.result == .Quit {return false, true}
    if summary.result == .Error {return false, false}

    stats_update(stats, summary, options.difficulty)
    if db != nil && !leaderboard_save(db, options, stats^) {
        return false, false
    }
    if ui != nil {
        return tui_result(ui, reader, game, stats^, summary, options.difficulty)
    }
    if summary.result == .Won {
        fmt.println("Round won.")
        fmt.println("Points earned:", stats_calculate_points(summary, options.difficulty))
    } else {
        fmt.println("Round lost.")
    }
    stats_display(stats^)
    return cli_play_again(reader)
}
