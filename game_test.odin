package main

import "core:testing"

@(test)
difficulty_limits :: proc(t: ^testing.T) {
    input := "a\nb\nc\nd\ne\nTest"
    testing.expect(t, play_test_round(input, .Easy) == Game_Round_Summary{.Won, 6})
    testing.expect(t, play_test_round(input) == Game_Round_Summary{.Lost, 5})
    testing.expect(t, play_test_round(input, .Hard) == Game_Round_Summary{.Lost, 4})
}

@(test)
points_per_attempt :: proc(t: ^testing.T) {
    expected := [7]int{0, 100, 75, 50, 25, 15, 0}
    for points, attempt in expected {
        testing.expect(t, stats_calculate_points({.Won, attempt}) == points)
    }
    testing.expect(t, stats_calculate_points({.Won, 6}, .Easy) == 5)
    testing.expect(t, stats_calculate_points({.Won, 5}, .Hard) == 0)
    testing.expect(t, stats_calculate_points({.Lost, 2}, .Hard) == 0)
}

@(test)
streak_and_win_rate :: proc(t: ^testing.T) {
    stats: Player_Stats
    testing.expect(t, stats_win_rate(stats) == 0)
    stats_update(&stats, {.Won, 1})
    stats_update(&stats, {.Won, 2})
    stats_update(&stats, {.Lost, 5})
    stats_update(&stats, {.Quit, 0})
    stats_update(&stats, {.Error, 0})
    stats_update(&stats, {.Won, 4}, .Easy)
    testing.expect(t, stats.round_played == 4 && stats.wins == 3 && stats.losses == 1)
    testing.expect(t, stats.streak == 1 && stats.best_streak == 2)
    testing.expect(t, stats.score == 200 && stats_win_rate(stats) == 75)
}

@(test)
title_redaction :: proc(t: ^testing.T) {
    result := game_sanitize_description("🎮TestTEST!", "test")
    testing.expect(t, result == "🎮[REDACTED][REDACTED]!")
    testing.expect(t, game_sanitize_description("unchanged", "") == "unchanged")
}

@(test)
keyword_and_gallery :: proc(t: ^testing.T) {
    testing.expect(t, title_keyword("The Cat") == "Cat")
    clue := title_keyword("猫島")
    testing.expect(t, clue == "猫…" || clue == "…島")
    testing.expect(t, title_keyword("猫") != "猫")
    testing.expect(t, unlocked_images(1, 5) == 0)
    testing.expect(t, unlocked_images(2, 5) == 1)
    testing.expect(t, unlocked_images(3, 5) == 5)
    testing.expect(t, unlocked_images(4, 0) == 0)
}

@(test)
safe_gallery :: proc(t: ^testing.T) {
    testing.expect(t, screenshot_url_allowed("https://shared.fastly.steamstatic.com/a.jpg"))
    testing.expect(t, !screenshot_url_allowed("https://example.com/a.jpg"))
    testing.expect(t, !screenshot_url_allowed("file:///etc/hosts"))
    testing.expect(t, !image_dimensions([]byte{1, 2, 3}))
    testing.expect(t, screen_text("abc\x1b[2J") == "abc [2J")
}

@(test)
game_validation :: proc(t: ^testing.T) {
    game := Steam_Game_Data{
        steam_appid = 1, name = "Test", description = "Play", type = "game",
        genres = []Steam_Genre{{"1", "Action"}},
    }
    testing.expect(t, game_is_valid(game))
    game.type = "dlc"
    testing.expect(t, !game_is_valid(game))
    game.type = "game"
    game.genres = nil
    testing.expect(t, !game_is_valid(game))
    empty: Top_Sellers
    _, ok := game_get_random(&empty, context.temp_allocator)
    testing.expect(t, !ok)
}

@(test)
command_line_options :: proc(t: ^testing.T) {
    defaults, valid := parse_options(nil)
    testing.expect(t, valid && defaults.difficulty == .Normal && defaults.player == "")
    args, ok := parse_options([]string{"--player= Sam ", "--difficulty=hard", "--leaderboard"})
    testing.expect(t, ok && args.player == "Sam" && args.difficulty == .Hard && args.leaderboard)
    invalid := []string{"--player= ", "--player=a\nb", "--difficulty=extreme", "--unknown"}
    for arg in invalid {
        _, accepted := parse_options([]string{arg})
        testing.expect(t, !accepted)
    }
}

@(test)
top_seller_ids :: proc(t: ^testing.T) {
    pool := parse_top_sellers(`
        <a data-ds-itemkey="App_100"></a>
        <a data-ds-itemkey="App_0"></a>
        <a data-ds-itemkey="App_100"></a>
        <a data-ds-itemkey="App_12x"></a>
        <a data-ds-itemkey="Bundle_33"></a>
        <a data-ds-itemkey="App_200"></a>
    `)
    testing.expect(t, pool.count == 2 && pool.ids[0] == 100 && pool.ids[1] == 200)
}

@(test)
top_seller_draws :: proc(t: ^testing.T) {
    pool: Top_Sellers
    testing.expect(t, draw_seller(&pool) == 0)
    for i in 1..=TOP_SELLER_LIMIT {
        testing.expect(t, add_seller(&pool, i))
    }
    testing.expect(t, !add_seller(&pool, 999))
    last := 0
    for _ in 0..<3 {
        seen: [TOP_SELLER_LIMIT+1]bool
        for _ in 0..<TOP_SELLER_LIMIT {
            id := draw_seller(&pool)
            testing.expect(t, id > 0 && id <= TOP_SELLER_LIMIT && !seen[id] && id != last)
            seen[id] = true
            last = id
        }
    }
}

@(test)
scene_text_filter :: proc(t: ^testing.T) {
    testing.expect(t, spoiler_text("PLAY  SKY: HARBOR™  II", "Sky Harbor II"))
    testing.expect(t, spoiler_text("skyharbor", "Sky Harbor"))
    testing.expect(t, spoiler_text("NEW GAME   Settings", "Sky Harbor"))
    testing.expect(t, spoiler_text("Press any button", "Sky Harbor"))
    testing.expect(t, !spoiler_text("Health 70   Gold 200", "Go"))
    testing.expect(t, !spoiler_text("Objective: Reach the harbor", "Sky Harbor"))
    // TSV word boxes can identify a large logo even if its text is misread.
    big := "5\t1\t1\t1\t1\t1\t20\t80\t180\t100\t92.5\tH4RB0R\n"
    testing.expect(t, !scene_text_allowed(big, "Sky Harbor", 500))
    testing.expect(t, scene_text_allowed(big, "Sky Harbor", 1200))
    testing.expect(t, !scene_text_allowed(big, "H4RB0R", 1200))
}
