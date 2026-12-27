package main

import "core:fmt"
import "core:bufio"
import "base:runtime"
import "core:strings"
import "core:math/rand"

MAX_GUESSES :: 3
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

game_get_random :: proc(
    apps: []Steam_App,
    allocator: runtime.Allocator,
) -> (Steam_Game_Data, bool) {
    if len(apps) == 0 {
        return {}, false
    }
    for attempt in 0..<MAX_GAME_ATTEMPTS {
        index := rand.int_max(len(apps))
        app_id := apps[index].appid
        
        fmt.printf(
            "Retrieving game (%d/%d)...\n",
            attempt + 1,
            MAX_GAME_ATTEMPTS,
        )

        game, game_ok := steam_get_game(app_id, allocator)
        
        if !game_ok {
            fmt.eprintln("Failed to retrieve a game.")
            continue
        }
        
        if !game_is_valid(game) {
            fmt.eprintln("The game's data is invalid.")
            continue
        }
        return game, true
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
) -> Game_Round_Summary {
    fmt.println("Guess the game!")
    fmt.println("Description:", game_sanitize_description(game.description, game.name))

    attempt := 0

    for attempt < MAX_GUESSES {
        fmt.println("Guesses remaining:", MAX_GUESSES - attempt)

        guess, status := cli_read_guess(reader)

        switch status {
        case .Empty:
            fmt.println("The guess cannot be empty.")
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
            fmt.println("Correct! You won!")
            return Game_Round_Summary {
                result = .Won,
                attempt_used = attempt
            }
        }

        fmt.println("Incorrect!")
    }

    fmt.println("The correct answer was:", game.name)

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
