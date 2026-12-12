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
        fmt.println("The answer is empty.")
        return "", .Empty
    }

    return guess, .Success
}
