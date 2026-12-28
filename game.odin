package main

import "core:fmt"
import "core:bufio"
import "base:runtime"
import "core:strings"
import "core:math/rand"
import "core:unicode/utf8"
import "core:unicode"

MAX_GAME_ATTEMPTS :: 5

Game_Round_Result :: enum {
    Won,
    Lost,
    Quit,
    Error,
}

Game_Round_Summary :: struct {
    result:         Game_Round_Result,
    attempt_used:   int
}

// Draw without replacement. The selected ID moves behind the undrawn IDs.
draw_seller :: proc(pool: ^Top_Sellers) -> int {
    if pool.count == 0 {return 0}
    // At cycle end, the last pick is at index zero. Avoid an immediate repeat.
    skip := 0
    if pool.remaining == 0 {
        pool.remaining = pool.count
        if pool.count > 1 {skip = 1}
    }
    index := skip + rand.int_max(pool.remaining-skip)
    pool.remaining -= 1
    pool.ids[index], pool.ids[pool.remaining] = pool.ids[pool.remaining], pool.ids[index]
    return pool.ids[pool.remaining]
}

game_get_random :: proc(
    pool: ^Top_Sellers,
    allocator: runtime.Allocator,
) -> (Steam_Game_Data, bool) {
    for _ in 0..<MAX_GAME_ATTEMPTS {
        id := draw_seller(pool)
        if id == 0 {break}
        game, ok := steam_get_game(id, allocator)
        if ok && game_is_valid(game) {
            return game, true
        }
    }
    return {}, false
}

game_is_valid :: proc(game: Steam_Game_Data) -> bool {
    if game.steam_appid <= 0 || 
        game.type != "game" || 
        len(game.name) == 0 ||
        len(game.description) == 0 ||
        len(game.genres) == 0 {
        return false
    }

    return true
}

game_check_guess :: proc(guess: string, answer: string) -> bool {
    return strings.equal_fold(guess, answer)
}

game_play_round :: proc(
    game: Steam_Game_Data,
    reader: ^bufio.Reader,
    difficulty: Difficulty = .Normal,
    ui: ^Round_UI = nil,
) -> Game_Round_Summary {
    description := game_sanitize_description(game.description, game.name)
    if ui == nil {
        fmt.println("Guess the game!")
        fmt.println("Description:", description)
    }
    keyword := ""

    attempt := 0

    limit := guess_limit(difficulty)
    for attempt < limit {
        guess: string
        status: cli_input_status
        if ui != nil {
            guess, status = tui_guess(ui, reader, game, description, keyword, attempt, difficulty)
        } else {
            fmt.println("Guesses remaining:", limit - attempt)
            guess, status = cli_read_guess(reader)
        }

        switch status {
        case .Empty:
            if ui == nil {fmt.println("The guess cannot be empty.")}
            continue

        case .End_Of_Input:
            return Game_Round_Summary {
                result = .Quit,
                attempt_used = attempt
            }

        case .Read_Error:
            fmt.eprintln("Failed to read input.")
            return Game_Round_Summary {
                result = .Error,
                attempt_used = attempt
            }

        case .Success:
            // Valid input
        }

        attempt += 1

        if game_check_guess(guess, game.name) {
            if ui == nil {fmt.println("Correct! You won!")}
            return Game_Round_Summary {
                result = .Won,
                attempt_used = attempt
            }
        }

        if attempt == 1 {
            keyword = title_keyword(game.name)
        }
        if ui == nil {
            fmt.println("Incorrect!")
            if attempt == 1 {
                fmt.println("Hint: Keyword:", keyword)
            } else if attempt == 2 || attempt == 3 {
                if len(game.screenshots) == 0 {
                    fmt.println("Hint: No Steam screenshots available.")
                } else {
                    fmt.println("Hint: Gameplay images are available in an interactive terminal.")
                }
            }
        }
    }

    if ui == nil {fmt.println("The correct answer was:", game.name)}

    return Game_Round_Summary {
        result = .Lost,
        attempt_used = attempt
    }
}

game_sanitize_description :: proc(
    description: string,
    game_name: string,
    allocator := context.temp_allocator,
) -> string {
    if len(game_name) == 0 {
        return description
    }

    builder := strings.builder_make(allocator)
    i:= 0

    for i < len(description) {
        end := i + len(game_name)
        if end <= len(description) {
            substring := description[i:end]
            if strings.equal_fold(substring, game_name) {
                strings.write_string(&builder, "[REDACTED]")
                i += len(game_name)
                continue
            }
        }

        strings.write_byte(&builder, description[i])
        i += 1
    }
    return strings.to_string(builder)
}

// Prefer meaningful words. A single-word title gets a random partial clue.
title_keyword :: proc(title: string) -> string {
    words := strings.fields_proc(title, proc(r: rune) -> bool {
        return !unicode.is_letter(r) && !unicode.is_number(r)
    }, context.temp_allocator)
    if len(words) > 1 {
        candidates := make([dynamic]string, context.temp_allocator)
        for word in words {
            if utf8.rune_count(word) < 2 || strings.equal_fold(word, "the") ||
               strings.equal_fold(word, "of") || strings.equal_fold(word, "and") {
                continue
            }
            append(&candidates, word)
        }
        if len(candidates) > 0 {
            return candidates[rand.int_max(len(candidates))]
        }
        return words[rand.int_max(len(words))]
    }
    word := title
    if len(words) == 1 {word = words[0]}
    letters := make([dynamic]rune, context.temp_allocator)
    for r in word {append(&letters, r)}
    if len(letters) < 2 {return "Single character"}
    count := min(4, len(letters)/2)
    start := rand.int_max(len(letters)-count+1)
    b := strings.builder_make(context.temp_allocator)
    if start > 0 {strings.write_string(&b, "…")}
    for r in letters[start:start+count] {strings.write_rune(&b, r)}
    if start+count < len(letters) {strings.write_string(&b, "…")}
    return strings.to_string(b)
}

unlocked_images :: proc(misses, total: int) -> int {
    if misses < 2 {return 0}
    if misses == 2 {return min(1, total)}
    return total
}
