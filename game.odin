package main

import "core:math/rand"
import "base:runtime"

GAME_IDS := [?]int{
    730,
    570,
    440,
    1245620,
    413150,
    105600,
    1172470,
    1091500,
    292030,
    367520,
}

get_random_game :: proc(
    allocator: runtime.Allocator,
) -> (Game_Data, bool) {
    index := rand.int_max(len(GAME_IDS))
    app_id := GAME_IDS[index]

    return get_game(app_id, allocator)
}
