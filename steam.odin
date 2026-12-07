package main

import "base:runtime"
import "core:fmt"
import "core:encoding/json"

Steam_App :: struct {
    appid:  int,
    name:   string,
}

App_List :: struct {
    apps:               []Steam_App,
    have_more_results:  bool,
    last_appid:         int,
}

App_List_Response :: struct {
    response:   App_List,
}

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

get_game_list :: proc(
    api_key: string,
    allocator: runtime.Allocator,
) -> ([]Steam_App, bool) {
    url := fmt.caprintf(
        "https://api.steampowered.com/IStoreService/GetAppList/v1/?key=%s&include_games=true&max_results=100",
        api_key,
    )
    defer delete(url)

    body, ok := http_get(url)
    if !ok {
        return {}, false
    }
    defer delete(body)

    app_list_response : App_List_Response
    err := json.unmarshal(
        body[:], 
        &app_list_response,
        allocator = allocator,
    )

    if err != nil {
        fmt.println("Failed to parse JSON:", err)
        return {}, false
    }

    apps := app_list_response.response.apps

    if len(apps) == 0 {
        fmt.println("No games found")
        return nil, false
    }

    return apps, true
}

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
