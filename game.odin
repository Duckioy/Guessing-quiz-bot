package main

import "core:math/rand"
import "base:runtime"

get_random_game :: proc(
    apps: []Steam_App,
    allocator: runtime.Allocator,
) -> (Game_Data, bool) {
    if len(apps) == 0 {
        return {}, false
    }
    index := rand.int_max(len(apps))
    app_id := apps[index].appid

    return get_game(app_id, allocator)
}
