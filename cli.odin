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
    return cli_read_line(reader)
}

cli_read_line :: proc(reader: ^bufio.Reader) -> (string, cli_input_status) {
    line, err := bufio.reader_read_string(
        reader,
        '\n',
        context.temp_allocator,
    )

    if err == .EOF && len(line) == 0 {
        return "", .End_Of_Input
    }

    if err != nil && err != .EOF {
        return "", .Read_Error
    }

    line = strings.trim_space(line)

    if line == "" {
        return "", .Empty
    }

    return line, .Success
}

cli_play_again :: proc (
    reader: ^bufio.Reader,
) -> (again, ok: bool) {
    for {
        fmt.println("Play again? [Y/N]")

        answer, status := cli_read_line(reader)
        if status == .End_Of_Input || status == .Read_Error {
            return false, status == .End_Of_Input
        }

        if strings.equal_fold(answer, "y") ||
           strings.equal_fold(answer, "yes") {
            return true, true
        }

        if strings.equal_fold(answer, "n") ||
           strings.equal_fold(answer, "no") {
            return false, true
        }

        fmt.println("Invalid input. Please enter Y or N.")
    }
}
