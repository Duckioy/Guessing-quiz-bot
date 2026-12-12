package main

import "core:fmt"
import "core:bufio"
import "base:runtime"
import "core:strings"
import "core:math/rand"

MAX_GUESSES :: 3
MAX_GAME_ATTEMPTS :: 5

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
            "Attempt %d/%d: App ID %d\n",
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
) -> bool {
    fmt.println("Guess the game!")
    fmt.println("Description:", game.description)

    attempt := 0

    for attempt < MAX_GUESSES {
        fmt.println("Guesses remaining:", MAX_GUESSES - attempt)

        guess, status := cli_read_guess(reader)

        switch status {
        case .Empty:
            fmt.println("The guess cannot be empty.")
            continue

        case .End_Of_Input:
            return false

        case .Read_Error:
            fmt.eprintln("Failed to read input.")
            return false

        case .Success:
            // Valid input
        }

        attempt += 1

        if game_check_guess(guess, game.name) {
            fmt.println("Correct! You won!")
            return true
        }

        fmt.println("Incorrect!")
    }

    fmt.println("The correct answer was:", game.name)

    return false
}
