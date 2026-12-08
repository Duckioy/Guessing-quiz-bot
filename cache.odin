package main

import "core:fmt"
import "core:os"
import "core:encoding/json"

CACHE_PATH :: "game.json"

save_game_list :: proc(apps: []Steam_App) -> bool {
    data, err := json.marshal(
        apps,
        allocator = context.temp_allocator,
    )
    
    if err != nil {
        fmt.eprintln("Failed to serialized games:", err)
        return false
    }

    write_err := os.write_entire_file(CACHE_PATH, data)
    if write_err != nil {
        fmt.eprintln("Failed:", write_err)
        return false
    }

    return true
}

load_game_list :: proc(
    allocator := context.temp_allocator
) -> ([]Steam_App, bool) {
    read, read_err := os.read_entire_file(
        CACHE_PATH,
        allocator = allocator,
    )
    if read_err != nil {
        fmt.eprintln("Failed to read game file:", read_err)
        return nil, false
    }

    apps : []Steam_App

    data_err := json.unmarshal(
        read,
        &apps,
        allocator = allocator,
    )
    if data_err != nil {
        fmt.eprintln("Failed to parse JSON:", data_err)
        return nil, false
    }

    if len(apps) == 0 {
        fmt.eprintln("Cache catalogue is empty.")
        return nil, false
    }

    return apps, true
}
