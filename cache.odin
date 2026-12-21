package main

import "core:os"
import "core:fmt"
import "core:time"
import "core:encoding/json"

CACHE_PATH :: "game.json"
CACHE_TTL :: 24 * time.Hour

game_save_list :: proc(apps: []Steam_App) -> bool {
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

game_load_list :: proc(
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

cache_get_games :: proc(
    api_key: string,
    allocator := context.temp_allocator,
) -> ([]Steam_App, bool) {
    if cache_is_valid() {
        apps, apps_ok := game_load_list(allocator)
        if apps_ok {
            fmt.println("Loaded games from cache")
            return apps, true
        }
    }
    fmt.println("Cache unavailable. Downloading games...")

    games, games_ok := steam_get_all_games(
        api_key,
        allocator,
    )

    if !games_ok {
        fmt.println("Failed to download games.")

        apps, ok := game_load_list(allocator)

        if ok {
            fmt.println("Using old cache as fallback.")
            return apps, true
        }

        return nil, false
    }
    fmt.println("Downloading Succeeded.")

    if !game_save_list(games[:]) {
        fmt.eprintln("Warning: Failed to save cache")
    }
    return games[:], true
}

cache_is_valid :: proc() -> bool {
    info, err := os.stat(CACHE_PATH, context.temp_allocator)
    if err != nil {
        fmt.eprintln("Failed to retrieve metadata:", err)
        return false
    }
    defer os.file_info_delete(info, context.temp_allocator)

    age := time.diff(info.modification_time, time.now())
    if age < 0 || age >= CACHE_TTL {
        return false
    }
    return true
}
