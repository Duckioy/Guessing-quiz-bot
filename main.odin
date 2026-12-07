package main

import "vendor:curl"
import "core:fmt"
import "core:os"

main :: proc() {
    if curl.global_init(curl.GLOBAL_DEFAULT) != .E_OK {
        fmt.println("Failed to initialize curl")
        return
    }

    defer curl.global_cleanup()
    defer free_all(context.temp_allocator)

    api_key, exists := os.lookup_env (
        "STEAM_API_KEY",
        context.allocator
    )

    if !exists || len(api_key) == 0 {
        fmt.println("STEAM_API_KEY is not set")
        return
    }

    defer delete(api_key)

    apps, ok := get_game_list(
        api_key,
        context.temp_allocator,
    )

    if !ok {
        fmt.println("Failed to retrieve game list")
        return
    }

    fmt.println("Total games:", len(apps))

    for app in apps {
        fmt.printf("%d: %s\n", app.appid, app.name)
    }
}
