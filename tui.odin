package main

import "core:bufio"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:terminal"
import "core:unicode"
import "core:unicode/utf8"

Round_UI :: struct {
    saved: posix.termios,
    images: []Image_Cache,
    candidates: []int,
    ocr: OCR,
    index: int,
    zoom: bool,
    graphics: Graphics,
    stats: Player_Stats,
}

ACCENT :: "\x1b[1;38;2;94;234;212m"
GOLD :: "\x1b[1;38;2;253;202;104m"
MUTED :: "\x1b[38;2;148;163;184m"
RESET :: "\x1b[0m"
CLEAR :: "\x1b[H\x1b[2J"

tui_open :: proc(ui: ^Round_UI, count: int, stats: Player_Stats) -> ^Round_UI {
    if !terminal.is_terminal(os.stdin) || !terminal.is_terminal(os.stdout) ||
       posix.tcgetattr(0, &ui.saved) != .OK {return nil}
    mode := ui.saved
    mode.c_lflag -= {.ICANON, .ECHO, .ISIG, .IEXTEN}
    mode.c_cc[.VMIN] = 1
    mode.c_cc[.VTIME] = 0
    if posix.tcsetattr(0, .TCSANOW, &mode) != .OK {return nil}
    ui.images = make([]Image_Cache, count, context.temp_allocator)
    ui.candidates = make([]int, count, context.temp_allocator)
    for i in 0..<count {ui.candidates[i] = i}
    ui.stats = stats
    term, _ := os.lookup_env("TERM", context.temp_allocator)
    program, _ := os.lookup_env("TERM_PROGRAM", context.temp_allocator)
    override, _ := os.lookup_env("STEAM_GUESSER_GRAPHICS", context.temp_allocator)
    switch {
    case override == "blocks": ui.graphics = .Blocks
    case override == "tmux": ui.graphics = .Tmux
    case override == "native": ui.graphics = .Native
    case strings.has_prefix(term, "tmux") || program == "tmux":
        fmt.print(TMUX_QUERY)
    case term == "xterm-kitty" || term == "xterm-ghostty" || program == "ghostty":
        ui.graphics = .Native
    }
    fmt.print("\x1b[?1049h\x1b[?25l")
    return ui
}

tui_close :: proc(ui: ^Round_UI) {
    if ui == nil {return}
    posix.tcsetattr(0, .TCSANOW, &ui.saved)
    clear_image(ui.graphics)
    fmt.print(RESET+"\x1b[?25h\x1b[?1049l")
    if ui.ocr != nil {TessBaseAPIDelete(ui.ocr)}
    for image in ui.images {delete(image.bytes)}
}

screen_size :: proc() -> (int, int) {
    w, h, ok := terminal.get_terminal_size()
    if !ok {return 80, 24}
    return min(w, 240), min(h, 100)
}

// Keep control characters from Steam metadata out of terminal escape sequences.
screen_text :: proc(text: string) -> string {
    b := strings.builder_make(context.temp_allocator)
    for r in text {
        strings.write_rune(&b, r if unicode.is_print(r) else ' ')
    }
    return strings.to_string(b)
}

wrap_text :: proc(text: string, width: int) -> []string {
    lines := make([dynamic]string, context.temp_allocator)
    rest := text
    for len(rest) > 0 {
        used, space, end := 0, 0, len(rest)
        for r, i in rest {
            if r == ' ' {space = i}
            used += 1 if r < 128 else 2
            if used > width {
                end = space if space > 0 else i
                break
            }
        }
        append(&lines, rest[:end])
        rest = strings.trim_space(rest[end:])
    }
    return lines[:]
}

// Remove rejected entries from navigation before any pixels reach the terminal.
// A loaded candidate still in the list has already passed the filter.
find_scene :: proc(ui: ^Round_UI, game: Steam_Game_Data) {
    for len(ui.candidates) > 0 {
        source := ui.candidates[ui.index]
        cache := &ui.images[source]
        if cache.loaded {return}

        fmt.print("\x1b[HChecking gameplay screenshot…")
        if ui.ocr == nil {
            ui.ocr = scene_reader()
            if ui.ocr == nil {
                ui.candidates = nil
                return
            }
        }
        shot := game.screenshots[source]
        full, thumbnail := shot.path_full, shot.path_thumbnail
        if full == game.header_image {full = ""}
        if thumbnail == game.header_image {thumbnail = ""}
        if full != "" || thumbnail != "" {
            load_image(cache, full, thumbnail)
            if scene_allowed(ui.ocr, cache.bytes[:], game.name) {return}
            delete(cache.bytes)
            cache.bytes = nil
        }
        copy(ui.candidates[ui.index:], ui.candidates[ui.index+1:])
        ui.candidates = ui.candidates[:len(ui.candidates)-1]
        if ui.index >= len(ui.candidates) {ui.index = 0}
    }
}

draw_round :: proc(ui: ^Round_UI, game: Steam_Game_Data, lines: []string,
                   keyword: string, misses: int, difficulty: Difficulty,
                   cols, rows, offset: int) {
    clear_image(ui.graphics)
    fmt.print(CLEAR)
    if cols < 48 || rows < 15 {
        fmt.print("Resize to 48 columns x 15 rows. Ctrl+C quits.")
        return
    }
    if misses >= 2 && len(ui.candidates) > 0 {
        find_scene(ui, game)
        fmt.print("\x1b[H\x1b[K")
        if len(ui.candidates) == 0 {ui.zoom = false}
    }
    count := unlocked_images(misses, len(ui.candidates))
    top := 1
    if !ui.zoom {
        fmt.printf("  "+ACCENT+"STEAM GUESSER"+RESET+"   %v   %d left   %d pts",
            difficulty, guess_limit(difficulty)-misses, ui.stats.score)
        fmt.printf("\x1b[3;3H"+MUTED+"ROUND %02d    GUESS THE TITLE"+RESET, ui.stats.round_played+1)
        visible := min(len(lines)-offset, rows-10 if misses < 2 else min(4, rows-12))
        for i in 0..<visible {
            fmt.printf("\x1b[%d;3H%s", 4+i, lines[offset+i])
        }
        top = 5+visible
        if offset > 0 || offset+visible < len(lines) {
            fmt.printf("\x1b[%d;3H"+MUTED+"↑ ↓  Scroll description"+RESET, top-1)
        }
        if misses == 0 {
            fmt.printf("\x1b[%d;3H"+MUTED+"Hints unlock after each miss"+RESET, top)
            fmt.printf("\x1b[%d;3HKeyword   ›   Screenshot   ›   Gallery", top+2)
        } else {
            fmt.printf("\x1b[%d;3H"+GOLD+"Miss %d  ·  Keyword  "+RESET+"%s", top, misses, keyword)
        }
        top += 1
    }
    if misses >= 2 && count == 0 {
        message := "No Steam screenshots available."
        if len(ui.images) > 0 {
            message = "No gameplay screenshots passed the filter."
            if ui.ocr == nil {message = "Image hints need English OCR data."}
        }
        fmt.printf("\x1b[%d;3H%s", top, message)
    } else if count > 0 {
        label := "Screenshot"
        if misses >= 3 {label = "Gallery"}
        fmt.printf("\x1b[%d;3H"+ACCENT+"%s  %d / %d"+RESET, top, label, ui.index+1, count)
        if count > 1 {fmt.print("   ← → Browse")}
        cache := &ui.images[ui.candidates[ui.index]]
        if !draw_image(cache.bytes[:], cols, rows-top-3, top+1, ui.graphics) {
            fmt.printf("\x1b[%d;3HScreenshot unavailable.", top+1)
        }
    }
    fmt.printf("\x1b[%d;3H"+MUTED+"Enter Submit  ·  ^C Quit", rows-2)
    if count > 0 {
        fmt.print("  ·  Tab Clues" if ui.zoom else "  ·  Tab Zoom")
    }
    fmt.print(RESET)
}

tui_guess :: proc(ui: ^Round_UI, reader: ^bufio.Reader, game: Steam_Game_Data,
                  description, clue: string, misses: int, difficulty: Difficulty) -> (string, cli_input_status) {
    ui.zoom = misses >= 2 && len(ui.candidates) > 0
    text := screen_text(description)
    keyword := screen_text(clue)
    cols, rows, offset := 0, 0, 0
    lines: []string
    dirty := true
    escape, sequence := false, false
    reply: [128]byte
    reply_len := -1
    input := make([dynamic]byte, context.temp_allocator)
    count := unlocked_images(misses, len(ui.candidates))
    for {
        w, h := screen_size()
        if w != cols || h != rows {
            cols, rows = w, h
            lines = wrap_text(text, max(4, cols-5))
            offset, dirty = 0, true
        }
        if dirty {
            draw_round(ui, game, lines, keyword, misses, difficulty, cols, rows, offset)
            count = unlocked_images(misses, len(ui.candidates))
            dirty = false
        }
        if cols >= 48 && rows >= 15 {
            tail := input[:]
            for len(tail) > cols-14 {
                _, n := utf8.decode_rune(tail)
                tail = tail[n:]
            }
            fmt.printf("\x1b[%d;1H\x1b[K  "+ACCENT+"› "+RESET+"%s"+ACCENT+"▏"+RESET, rows-1, string(tail))
        }
        key, _, err := bufio.reader_read_rune(reader)
        if err == .EOF || key == 3 || key == 4 {return "", .End_Of_Input}
        if err != nil {return "", .Read_Error}
        // A Kitty query response is an APC terminated by ESC + backslash.
        // Do not insert the protocol response into the player's guess.
        if reply_len >= 0 {
            if key == '\\' && reply_len > 0 && reply[reply_len-1] == 27 {
                if string(reply[:reply_len-1]) == "Gi=9173;OK" {
                    ui.graphics = .Tmux
                    dirty = count > 0
                }
                reply_len = -1
            } else if key < 128 && reply_len < len(reply) {
                reply[reply_len] = byte(key)
                reply_len += 1
            } else {
                reply_len = -1
            }
            continue
        }
        if cols < 48 || rows < 15 {continue}
        if escape {
            if key == '_' {
                escape, reply_len = false, 0
                continue
            }
            escape = false
            sequence = key == '[' || key == 'O'
            if sequence {continue}
        }
        if sequence {
            if key >= ' ' && key < '@' {continue}
            sequence = false
            if count > 1 && (key == 'C' || key == 'D') {
                delta := 1 if key == 'C' else -1
                ui.index = (ui.index+count+delta)%count
                dirty = true
            }
            if !ui.zoom && (key == 'A' || key == 'B') {
                delta := 1 if key == 'B' else -1
                offset = clamp(offset+delta, 0, max(0, len(lines)-1))
                dirty = true
            }
            continue
        }
        switch key {
        case '\n', '\r':
            guess := strings.trim_space(string(input[:]))
            if guess != "" {return guess, .Success}
            clear(&input)
        case 8, 127:
            if len(input) > 0 {
                _, n := utf8.decode_last_rune(input[:])
                resize(&input, len(input)-n)
            }
        case 21: clear(&input)
        case '\t':
            if count > 0 {
                ui.zoom = !ui.zoom
                dirty = true
            }
        case 27: escape = true
        case:
            if unicode.is_print(key) && len(input) < 1024 {
                bytes, n := utf8.encode_rune(key)
                append(&input, ..bytes[:n])
            }
        }
    }
}

RESULT_KEY :: "\x1b[1;38;2;13;41;46;48;2;94;234;212m"
BOLD :: "\x1b[1m"

result_center :: proc(cols, row: int, text, style: string) {
    _, _, width := utf8.grapheme_count(text)
    fmt.printf("\x1b[%d;%dH%s%s"+RESET, row, max(1, (cols-width)/2+1), style, text)
}

result_actions :: proc(cols, row: int) {
    enter, yes, no :: " Enter ", " Y ", " N "
    next, quit :: " Next round     ", " Quit"
    width := len(enter)+3+len(yes)+len(next)+len(no)+len(quit)
    fmt.printf("\x1b[%d;%dH", row, max(1, (cols-width)/2+1))
    fmt.print(RESULT_KEY+enter+RESET+MUTED+" / "+RESET+RESULT_KEY+yes+RESET+next+
              RESULT_KEY+no+RESET+quit)
}

result_stats :: proc(cols, row: int, stats: Player_Stats) {
    span := min(20, cols/3)
    labels := [6]string{"Score", "Wins", "Losses", "Streak", "Best", "Win rate"}
    values := [6]string{
        fmt.tprint(stats.score), fmt.tprint(stats.wins), fmt.tprint(stats.losses),
        fmt.tprint(stats.streak), fmt.tprint(stats.best_streak), fmt.tprintf("%.1f%%", stats_win_rate(stats)),
    }
    for label, i in labels {
        width := len(label)+1+len(values[i])
        col := (cols-width)/2+1 + (i%3-1)*span
        fmt.printf("\x1b[%d;%dH"+MUTED+"%s "+RESET+BOLD+"%s"+RESET, row+i/3, col, label, values[i])
    }
}

tui_result :: proc(ui: ^Round_UI, reader: ^bufio.Reader, game: Steam_Game_Data, stats: Player_Stats,
                   summary: Game_Round_Summary, difficulty: Difficulty) -> (bool, bool) {
    clear_image(ui.graphics)
    fmt.print(CLEAR)
    cols, rows := screen_size()
    title := wrap_text(screen_text(game.name), max(4, cols-6))
    show_art := summary.result == .Lost && screenshot_url_allowed(game.header_image)
    art_rows := clamp(rows-11-len(title), 0, 16) if show_art else 0
    first := max(1, (rows-10-len(title)-art_rows)/2+1)
    result_center(cols, first, fmt.tprintf("STEAM GUESSER   ·   ROUND %02d", stats.round_played), MUTED)
    if summary.result == .Won {
        points := stats_calculate_points(summary, difficulty)
        result_center(cols, first+2, fmt.tprintf("Correct!  +%d points", points), ACCENT)
    } else {
        result_center(cols, first+2, "Out of guesses  ·  The answer was", GOLD)
    }
    for line, i in title {
        result_center(cols, first+4+i, line, BOLD)
    }
    art_top := first+4+len(title)
    if art_rows > 0 {
        result_center(cols, art_top, "Loading cover…", MUTED)
        cover: Image_Cache
        load_image(&cover, game.header_image)
        defer delete(cover.bytes)
        fmt.printf("\x1b[%d;1H\x1b[K", art_top)
        if !draw_image(cover.bytes[:], cols, art_rows, art_top, ui.graphics) {
            art_rows = 0
        }
    }
    stats_row := art_top+art_rows+1
    result_stats(cols, stats_row, stats)
    result_actions(cols, stats_row+3)
    for {
        key, _, err := bufio.reader_read_rune(reader)
        if err != nil {return false, err == .EOF}
        switch key {
        case 'y', 'Y', '\n', '\r': return true, true
        case 'n', 'N', 3, 4: return false, true
        }
    }
}
