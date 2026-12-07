package main

import "core:fmt"
import "vendor:curl"

main :: proc() {
    if curl.global_init(curl.GLOBAL_DEFAULT) != .E_OK {
        fmt.println("Failed to initialize libcurl")
        return
    }

    defer curl.global_cleanup()
    defer free_all(context.temp_allocator)

    game, err := get_random_game(context.temp_allocator)

    if !err {
        fmt.println("Failed to retrieve random game")
        return
    }

    fmt.println("Game:", game.name)
    fmt.println("App ID:", game.steam_appid)
    fmt.println("Description:", game.description)

    for genre in game.genres {
        fmt.println("Genre:", genre.description)
    }
}
