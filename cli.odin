package main

import "core:fmt"
import "core:strings"
import "core:bufio"

cli_input_status :: enum {
    Success,
    Empty,
    End_Of_Input,
    Read_Error,
}

cli_read_guess :: proc(
    reader: ^bufio.Reader,
) -> (string, cli_input_status) {
    
    fmt.print("Enter your guess: ")
    
    guess, guess_err := bufio.reader_read_string(
        reader,
        '\n',
        context.temp_allocator,
    )

    if guess_err == .EOF {
        return "", .End_Of_Input
    }

    if guess_err != nil {
        return "", .Read_Error
    }

    guess = strings.trim_space(guess)

    if guess == "" {
        return "", .Empty
    }

    return guess, .Success
}

cli_play_again :: proc (
    reader: ^bufio.Reader,
) -> bool {
    for {
        fmt.println("Play again? [Y/N]")

        answer, answer_err := bufio.reader_read_string(
            reader,
            '\n',
            context.temp_allocator,
        )

        if answer_err != nil {
            return false
        }
            
        answer = strings.trim_space(answer)

        if strings.equal_fold(answer, "y") ||
           strings.equal_fold(answer, "yes") {
            return true
        }

        if strings.equal_fold(answer, "n") ||
           strings.equal_fold(answer, "no") {
            return false
        }

        fmt.println("Invalid input. Please enter Y or N.")
    }
}
