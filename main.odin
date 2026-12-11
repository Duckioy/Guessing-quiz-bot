package main

import "vendor:curl"
import "core:fmt"
import "core:os"

main :: proc() {
    if curl.global_init(curl.GLOBAL_DEFAULT) != .E_OK {
        fmt.eprintln("Failed to initialize curl")
        return
    }

    defer curl.global_cleanup()
    defer free_all(context.temp_allocator)

    api_key, exists := os.lookup_env(
        "STEAM_API_KEY",
        context.temp_allocator,
    )

    if !exists || len(api_key) == 0 {
        fmt.eprintln("STEAM_API_KEY is not set")
        return
    }

    apps, ok := cache_get_games(api_key)

    if !ok {
        fmt.eprintln("Failed to retrieve game catalogue")
        return
    }

    fmt.println("Total games:", len(apps))

    guess, guess_ok := cli_read_guess()

    if !guess_ok {
        fmt.eprintln("Failed to read guess")
        return
    }

    fmt.println("Your guess:", guess)

    game, found := game_get_random(
        apps[:],
        context.temp_allocator,
    )

    if !found {
        fmt.eprintln("Failed to retrieve random game")
        return
    }
    if !game_check_guess(guess, game.name) {
        fmt.println("Incorrect")
    }
    else {
        fmt.println("Correct")
    }
    fmt.println("Name:", game.name)
    // fmt.println("App ID:", game.steam_appid)
    // fmt.println("Description:", game.description)
    // fmt.println("Image:", game.header_image)
    // fmt.println("Cache valid:", cache_is_valid())
}
