package main

import "core:fmt"
import "core:strings"
import "core:os"
import "core:bufio"

cli_read_guess :: proc() -> (string, bool) {
    reader: bufio.Reader

    bufio.reader_init(&reader, os.to_stream(os.stdin))
    defer bufio.reader_destroy(&reader)
    
    fmt.print("Enter your guess: ")
    
    guess, guess_err := bufio.reader_read_string(
        &reader,
        '\n',
        context.temp_allocator,
    )

    if guess_err != nil {
        return "", false
    }

    guess = strings.trim_space(guess)

    if guess == "" {
        fmt.println("The answer is empty.")
        return "", false
    }

    return guess, true
}
