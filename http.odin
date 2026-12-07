package main

import "vendor:curl"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:strings"
import "core:encoding/json"

Genre :: struct {
    id:             string,
    description:    string,
}

Game_Data :: struct {
    steam_appid: int,
    name: string,
    type: string,
    is_free: bool,
    short_description: string,
    header_image: string,
    genres: []Genre,
}

Game_Response :: struct {
    success: bool,
    data: Game_Data,
}

Steam_Response :: map[string]Game_Response

Response :: struct {
    body: [dynamic]byte,
    ctx:  runtime.Context,
}

write_callback :: proc "c" (
    data: [^]byte,
    size: uint,
    nmemb: uint,
    userdata: rawptr,
) -> uint{
    response := (^Response)(userdata) 
    context = response.ctx

    total := size * nmemb

    chunk := data[:total]

    written := append(&response.body, ..chunk)

    return uint(written)
}

http_get :: proc(url: cstring) -> ([dynamic]byte, bool) {
    handle := curl.easy_init()

    if handle == nil {
        fmt.println("Failed to initialize curl")
        return nil, false
    }

    defer curl.easy_cleanup(handle)

    response := Response {
        ctx = context,
    }
    
    curl.easy_setopt(handle, .URL, url)
    curl.easy_setopt(handle, .WRITEFUNCTION, write_callback)
    curl.easy_setopt(handle, .WRITEDATA, &response)

    curl.easy_setopt(handle, .TIMEOUT, c.long(10))
    curl.easy_setopt(handle, .CONNECTTIMEOUT, c.long(5))
    curl.easy_setopt(handle, .FAILONERROR, c.long(1))

    result := curl.easy_perform(handle)

    if result != .E_OK {
        fmt.println("Request Failed:", curl.easy_strerror(result))
        delete(response.body)
        return nil,false
    }

    return response.body, true
}

get_game :: proc(
    app_id: int,
    allocator := context.allocator,
) -> (Game_Data, bool){
    app_id_str := fmt.aprintf("%d", app_id)
    defer delete(app_id_str)

    url := fmt.aprintf(
        "https://store.steampowered.com/api/appdetails?appids=%d&l=english&cc=us",
        app_id,
    )
    defer delete(url)

    c_url := strings.clone_to_cstring(url)
    defer delete(c_url)

    body, ok := http_get(c_url)
    if !ok {
        return {}, false
    }
    defer delete(body)

    steam_response : Steam_Response
    err := json.unmarshal(
        body[:], 
        &steam_response,
        allocator = allocator,
    )

    if err != nil {
        fmt.println("Failed to parse JSON:", err)
        return {}, false
    }
    game, exists := steam_response[app_id_str]

    if !exists || !game.success {
        return {}, false
    }

    return game.data, true
}
