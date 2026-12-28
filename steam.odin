package main

import "core:fmt"
import "core:encoding/json"

import "core:strings"
import "core:strconv"

TOP_SELLER_LIMIT :: 100
Top_Sellers :: struct {
    ids: [TOP_SELLER_LIMIT]int,
    count: int,
    remaining: int,
}

add_seller :: proc(pool: ^Top_Sellers, id: int) -> bool {
    if id <= 0 || id > 0xffffffff || pool.count >= len(pool.ids) {return false}
    for existing in pool.ids[:pool.count] {
        if existing == id {return false}
    }
    pool.ids[pool.count] = id
    pool.count += 1
    pool.remaining = pool.count
    return true
}

Steam_Genre :: struct {
    id:             string,
    description:    string,
}

Steam_Screenshot :: struct {
    path_thumbnail: string,
    path_full: string,
}

Steam_Game_Data :: struct {
    screenshots: []Steam_Screenshot,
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
TOP_SELLERS_URL :: #config(TOP_SELLERS_URL, "https://store.steampowered.com/search/results/")

// Steam wraps search rows in JSON. Only App keys identify individual titles.
// Bundles and packages may have multiple app IDs and must not enter the pool.
parse_top_sellers :: proc(html: string) -> Top_Sellers {
    pool: Top_Sellers
    marker :: `data-ds-itemkey="App_`
    rest := html
    for pool.count < TOP_SELLER_LIMIT {
        start := strings.index(rest, marker)
        if start < 0 {break}
        rest = rest[start+len(marker):]
        end := strings.index(rest, `"`)
        if end < 0 {break}
        raw := rest[:end]
        if len(raw) == 0 || len(raw) > 10 {continue}
        digits := true
        for c in raw {
            if c < '0' || c > '9' {digits = false; break}
        }
        if digits {
            id, ok := strconv.parse_int(raw, 10)
            if ok {add_seller(&pool, id)}
        }
    }
    return pool
}

steam_top_sellers :: proc() -> Top_Sellers {
    url := fmt.caprintf(
        "%s?filter=topsellers&category1=998&infinite=1&count=%d&cc=us&l=english",
        TOP_SELLERS_URL, TOP_SELLER_LIMIT,
    )
    defer delete(url)
    body, ok := http_get(url, 4*1024*1024)
    if !ok {return {}}
    defer delete(body)

    response: struct {success: int, results_html: string}
    err := json.unmarshal(body[:], &response, allocator = context.temp_allocator)
    if err != nil || response.success != 1 {return {}}
    return parse_top_sellers(response.results_html)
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

    body, ok := http_get(url, quiet = true)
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
        return {}, false
    }
    game, exists := steam_response[app_id_str]

    if !exists || !game.success || game.data.steam_appid != app_id {
        return {}, false
    }

    return game.data, true
}
