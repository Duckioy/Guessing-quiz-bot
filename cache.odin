package main

import "core:os"
import "core:fmt"
import "core:time"
import "core:encoding/json"

CACHE_PATH :: "top_sellers_us.json"
CACHE_TTL :: 7 * 24 * time.Hour

load_top_sellers :: proc() -> Top_Sellers {
    data, err := os.read_entire_file(CACHE_PATH, allocator = context.temp_allocator)
    if err != nil {return {}}
    ids: []int
    if json.unmarshal(data, &ids, allocator = context.temp_allocator) != nil {return {}}

    saved: Top_Sellers
    for id in ids {
        if !add_seller(&saved, id) {return {}}
    }
    return saved
}

cached_top_sellers :: proc() -> Top_Sellers {
    saved := load_top_sellers()
    if saved.count > 0 {
        info, err := os.stat(CACHE_PATH, context.temp_allocator)
        if err == nil {
            defer os.file_info_delete(info, context.temp_allocator)
            age := time.diff(info.modification_time, time.now())
            if age >= 0 && age < CACHE_TTL {return saved}
        }
    }

    fresh := steam_top_sellers()
    if fresh.count == 0 {
        if saved.count > 0 {
            fmt.eprintln("Steam Top Sellers refresh failed. Using the previous bestseller list.")
        }
        return saved
    }
    data, err := json.marshal(fresh.ids[:fresh.count], allocator = context.temp_allocator)
    if err != nil || os.write_entire_file(CACHE_PATH, data) != nil {
        fmt.eprintln("Could not save the Steam Top Sellers list.")
    }
    return fresh
}
