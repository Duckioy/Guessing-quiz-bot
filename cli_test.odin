package main

import "core:bufio"
import "core:strings"
import "core:testing"

play_test_round :: proc(input: string, difficulty: Difficulty = .Normal) -> Game_Round_Summary {
    source: strings.Reader
    strings.reader_init(&source, input)
    reader: bufio.Reader
    bufio.reader_init(&reader, strings.reader_to_stream(&source))
    defer bufio.reader_destroy(&reader)

    return game_play_round({name = "Test", description = "Test game"}, &reader, difficulty)
}

@(test)
final_guess_without_newline :: proc(t: ^testing.T) {
    testing.expect(t, play_test_round(" TeST ") == Game_Round_Summary{.Won, 1})
    testing.expect(t, play_test_round("a\nb\nc\nd\ne") == Game_Round_Summary{.Lost, 5})
}

@(test)
eof_without_guess :: proc(t: ^testing.T) {
    testing.expect(t, play_test_round("") == Game_Round_Summary{.Quit, 0})
    testing.expect(t, play_test_round("wrong\n") == Game_Round_Summary{.Quit, 1})
}

@(test)
blank_guess_does_not_count :: proc(t: ^testing.T) {
    testing.expect(t, play_test_round("   \nTest\n") == Game_Round_Summary{.Won, 1})
}

@(test)
replay_without_newline :: proc(t: ^testing.T) {
    source: strings.Reader
    strings.reader_init(&source, "invalid\nYES")
    reader: bufio.Reader
    bufio.reader_init(&reader, strings.reader_to_stream(&source))
    defer bufio.reader_destroy(&reader)

    again, ok := cli_play_again(&reader)
    testing.expect(t, again && ok)
    again, ok = cli_play_again(&reader)
    testing.expect(t, !again && ok)
}
