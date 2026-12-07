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

    game, ok := get_game(1245620, context.temp_allocator)

    if !ok {
        fmt.println("Failed to retrieve game")
        return
    }

    fmt.println("Name:", game.name)
    fmt.println("App ID:", game.steam_appid)
    fmt.println("Description:", game.short_description)
    fmt.println("Image:", game.header_image)
    fmt.println("Free to play:", game.is_free)

    for genre in game.genres {
        fmt.println("Genre:", genre.description)
    }
}
