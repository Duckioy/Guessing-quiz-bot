package main

import "base:runtime"
import "core:fmt"
import "core:encoding/json"

Steam_App :: struct {
    appid:  int,
    name:   string,
}

Steam_App_List :: struct {
    apps:               []Steam_App,
    have_more_results:  bool,
    last_appid:         int,
}

Steam_App_List_Response :: struct {
    response:   Steam_App_List,
}

Steam_Genre :: struct {
    id:             string,
    description:    string,
}

Steam_Game_Data :: struct {
    steam_appid:        int,
    name:               string,
    type:               string,
    is_free:            bool,
    description:        string `json:"short_description"`,
    header_image:       string,
    genres:             []Steam_Genre,
}

Steam_Game_Response :: struct {
    success:        bool,
    data:           Steam_Game_Data,
}

Steam_Response ::   map[string]Steam_Game_Response
STEAM_API_URL :: #config(STORE_URL, "https://store.steampowered.com/api/appdetails")
CATALOGUE_URL :: #config(CATALOGUE_URL, "https://api.steampowered.com/IStoreService/GetAppList/v1/")

steam_get_game_page :: proc(
    api_key: string,
    last_appid: int,
    allocator: runtime.Allocator,
) -> (Steam_App_List, bool) {
    url := fmt.caprintf(
        "%s?key=%s&include_games=true&max_results=10000&last_appid=%d&l=en",
        CATALOGUE_URL, api_key,
        last_appid,
    )
    defer delete(url)

    body, ok := http_get(url)
    if !ok {
        return {}, false
    }
    defer delete(body)

    steam_app_list_response : Steam_App_List_Response
    err := json.unmarshal(
        body[:], 
        &steam_app_list_response,
        allocator = allocator,
    )

    if err != nil {
        fmt.println("Failed to parse JSON:", err)
        return {}, false
    }

    page := steam_app_list_response.response

    if len(page.apps) == 0 {
        fmt.println("No games found")
        return {}, false
    }

    return page, true
}

steam_get_all_games :: proc(
    api_key: string,
    allocator := context.temp_allocator,
) -> ([dynamic]Steam_App, bool) {
    all_apps,err := make([dynamic]Steam_App, allocator)
    if err != .None {
        fmt.eprintln("Failed to allocate the apps:", err)
        return nil, false
    }
    last_appid := 0

    for {
        page, ok := steam_get_game_page(api_key, last_appid, allocator)
        if !ok {
            fmt.eprintln("Failed to get the page.")
            return {}, false
        }

        written := append(&all_apps, ..page.apps)

        if written != len(page.apps) {
            fmt.eprintln("Failed to append all games.")
            return nil, false
        }

        fmt.println("Games retrieved:", len(all_apps))

        if !page.have_more_results {
            break
        }

        if page.last_appid <= last_appid {
            fmt.eprintln("Pagination cursor did not advance.")
            return nil, false
        }
        last_appid = page.last_appid
    }

    return all_apps, true
}

steam_get_game :: proc(
    app_id: int,
    allocator := context.allocator,
) -> (Steam_Game_Data, bool){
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
