package main

import "core:fmt"
import "core:encoding/json"

Genre :: struct {
    id:             string,
    description:    string,
}

Game_Data :: struct {
    steam_appid:        int,
    name:               string,
    type:               string,
    is_free:            bool,
    description:        string `json:"short_description"`,
    header_image:       string,
    genres:             []Genre,
}

Game_Response :: struct {
    success:        bool,
    data:           Game_Data,
}

Steam_Response ::   map[string]Game_Response
STEAM_API_URL :: "https://store.steampowered.com/api/appdetails"

get_game :: proc(
    app_id: int,
    allocator := context.allocator,
) -> (Game_Data, bool){
    app_id_str := fmt.aprintf("%d", app_id)
    defer delete(app_id_str)

    url := fmt.caprintf(
        "%s?appids=%d&l=english&cc=us",
        STEAM_API_URL,
        app_id,
    )
    defer delete(url)

    body, ok := http_get(url)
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
