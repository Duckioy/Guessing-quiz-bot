package main

import "core:fmt"
import "core:encoding/base64"
import "core:strings"
import stbi "vendor:stb/image"

Image_Cache :: struct {
    loaded: bool,
    bytes: [dynamic]byte,
}

screenshot_url_allowed :: proc(url: string) -> bool {
    // Only the local integration build can use its loopback fixture.
    if strings.has_prefix(STEAM_API_URL, "http://127.0.0.1:") {
        if strings.has_prefix(url, STEAM_API_URL + "/") {return true}
    }
    if !strings.has_prefix(url, "https://") {return false}
    end := strings.index(url[8:], "/")
    if end < 1 {return false}
    host := url[8:8+end]
    for c in host {
        if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '.' || c == '-') {
            return false
        }
    }
    return strings.has_suffix(host, ".steamstatic.com") ||
           strings.has_suffix(host, ".akamaihd.net") ||
           strings.has_suffix(host, ".steamusercontent.com")
}

load_image :: proc(cache: ^Image_Cache, url_full: string, fallback := "") {
    if cache.loaded {return}
    cache.loaded = true
    for url in ([2]string{url_full, fallback}) {
        if !screenshot_url_allowed(url) {continue}
        path := strings.clone_to_cstring(url, context.temp_allocator)
        data, ok := http_get(path, 5*1024*1024, quiet = true)
        if !ok {continue}
        if len(data) > 0 && image_dimensions(data[:]) {
            cache.bytes = data
            return
        }
        delete(data)
    }
}

image_dimensions :: proc(data: []byte) -> bool {
    w, h, channels: i32
    return len(data) > 0 &&
        stbi.info_from_memory(raw_data(data), i32(len(data)), &w, &h, &channels) != 0 &&
        w > 0 && h > 0 && w <= 4096 && h <= 4096
}

Graphics :: enum {Blocks, Native, Tmux}

// tmux hides the outer TERM. Ask the outer terminal about RGB support
// without blocking input. The reply is consumed by the TUI key loop.
TMUX_BEGIN :: "\x1bPtmux;\x1b\x1b_G"
TMUX_END :: "\x1b\x1b\\\x1b\\"
TMUX_QUERY :: TMUX_BEGIN+"a=q,i=9173,f=24,s=1,v=1;AAAA"+TMUX_END
IMAGE_DELETE :: "a=d,d=I,i=9172,q=2"

clear_image :: proc(mode: Graphics) {
    switch mode {
    case .Blocks:
    case .Native: fmt.print("\x1b_G"+IMAGE_DELETE+"\x1b\\")
    case .Tmux: fmt.print(TMUX_BEGIN+IMAGE_DELETE+TMUX_END)
    }
}

// Kitty graphics protocol rowcolumn-diacritics.txt, first 240 coordinates.
// Placeholder cells let tmux position the image inside the current pane.
placement_marks :: proc() -> [240]rune {
    ranges := [][2]rune{
        {0x305,0x305}, {0x30d,0x30e}, {0x310,0x310}, {0x312,0x312},
        {0x33d,0x33f}, {0x346,0x346}, {0x34a,0x34c}, {0x350,0x352},
        {0x357,0x357}, {0x35b,0x35b}, {0x363,0x36f}, {0x483,0x487},
        {0x592,0x595}, {0x597,0x599}, {0x59c,0x5a1}, {0x5a8,0x5a9},
        {0x5ab,0x5ac}, {0x5af,0x5af}, {0x5c4,0x5c4}, {0x610,0x617},
        {0x657,0x65b}, {0x65d,0x65e}, {0x6d6,0x6dc}, {0x6df,0x6e2},
        {0x6e4,0x6e4}, {0x6e7,0x6e8}, {0x6eb,0x6ec}, {0x730,0x730},
        {0x732,0x733}, {0x735,0x736}, {0x73a,0x73a}, {0x73d,0x73d},
        {0x73f,0x741}, {0x743,0x743}, {0x745,0x745}, {0x747,0x747},
        {0x749,0x74a}, {0x7eb,0x7f1}, {0x7f3,0x7f3}, {0x816,0x819},
        {0x81b,0x823}, {0x825,0x827}, {0x829,0x82d}, {0x951,0x951},
        {0x953,0x954}, {0xf82,0xf83}, {0xf86,0xf87}, {0x135d,0x135f},
        {0x17dd,0x17dd}, {0x193a,0x193a}, {0x1a17,0x1a17}, {0x1a75,0x1a7c},
        {0x1b6b,0x1b6b}, {0x1b6d,0x1b73}, {0x1cd0,0x1cd2}, {0x1cda,0x1cdb},
        {0x1ce0,0x1ce0}, {0x1dc0,0x1dc1}, {0x1dc3,0x1dc9}, {0x1dcb,0x1dcc},
        {0x1dd1,0x1de6}, {0x1dfe,0x1dfe}, {0x20d0,0x20d1}, {0x20d4,0x20d7},
        {0x20db,0x20dc}, {0x20e1,0x20e1}, {0x20e7,0x20e7}, {0x20e9,0x20e9},
        {0x20f0,0x20f0}, {0x2cef,0x2cf1}, {0x2de0,0x2dfa},
    }
    marks: [240]rune
    i := 0
    for pair in ranges {
        for r in pair[0]..=pair[1] {
            marks[i] = r
            i += 1
        }
    }
    assert(i == len(marks))
    return marks
}

draw_native :: proc(rgb: []byte, w, h, width, height, top, left: int, mode: Graphics) {
    encoded := base64.encode(rgb)
    defer delete(encoded)
    tmux := mode == .Tmux
    begin := TMUX_BEGIN if tmux else "\x1b_G"
    end_seq := TMUX_END if tmux else "\x1b\\"
    fmt.printf("\x1b[%d;%dH", top, left)
    for start := 0; start < len(encoded); start += 4096 {
        end := min(start+4096, len(encoded))
        fmt.print(begin)
        if start == 0 {
            fmt.printf("a=T,f=24,i=9172,q=2,C=1,s=%d,v=%d,c=%d,r=%d,", w, h, width, height)
            if tmux {fmt.print("U=1,")}
        }
        fmt.printf("m=%d;%s%s", int(end < len(encoded)), encoded[start:end], end_seq)
    }
    if !tmux {return}

    marks := placement_marks()
    frame := strings.builder_make()
    defer strings.builder_destroy(&frame)
    // Foreground RGB encodes the 24-bit image ID 9172 (0x0023d4).
    strings.write_string(&frame, "\x1b[38;2;0;35;212m")
    for y in 0..<height {
        fmt.sbprintf(&frame, "\x1b[%d;%dH", top+y, left)
        for x in 0..<width {
            strings.write_rune(&frame, 0x10eeee)
            strings.write_rune(&frame, marks[y])
            strings.write_rune(&frame, marks[x])
        }
    }
    strings.write_string(&frame, "\x1b[0m")
    fmt.print(strings.to_string(frame))
}

// Each upper-half block represents two vertically adjacent RGB samples.
draw_image :: proc(data: []byte, cols, rows, top: int, mode: Graphics) -> bool {
    if rows < 1 || !image_dimensions(data) {return false}
    w, h, channels: i32
    pixels := stbi.load_from_memory(raw_data(data), i32(len(data)), &w, &h, &channels, 3)
    if pixels == nil {return false}
    defer stbi.image_free(pixels)
    width := clamp(2*rows*int(w)/int(h), 1, cols-2)
    height := clamp(width*int(h)/(2*int(w)), 1, rows)
    if mode != .Blocks {
        // Avoid sending a full 4K RGB frame for a small preview.
        pw := min(int(w), width*16)
        ph := max(1, pw*int(h)/int(w))
        rgb := pixels[:int(w)*int(h)*3]
        scaled: []byte
        defer delete(scaled)
        if pw < int(w) {
            scaled = make([]byte, pw*ph*3)
            if stbi.resize_uint8_srgb(pixels, auto_cast w, auto_cast h, 0,
                raw_data(scaled), auto_cast pw, auto_cast ph, 0, .RGB) == nil {return false}
            rgb = scaled
        }
        draw_native(rgb, pw, ph, width, height, top, (cols-width)/2+1, mode)
        return true
    }
    rgb := make([]byte, width*height*6)
    defer delete(rgb)
    if stbi.resize_uint8_srgb(pixels, auto_cast w, auto_cast h, 0,
        raw_data(rgb), auto_cast width, auto_cast (2*height), 0, .RGB) == nil {
        return false
    }
    frame := strings.builder_make()
    defer strings.builder_destroy(&frame)
    for y in 0..<height {
        fmt.sbprintf(&frame, "\x1b[%d;%dH", top+y, (cols-width)/2+1)
        for x in 0..<width {
            a := (2*y*width+x)*3
            b := a+width*3
            fmt.sbprintf(&frame, "\x1b[38;2;%d;%d;%dm\x1b[48;2;%d;%d;%dm▀",
                rgb[a], rgb[a+1], rgb[a+2], rgb[b], rgb[b+1], rgb[b+2])
        }
        strings.write_string(&frame, "\x1b[0m")
    }
    fmt.print(strings.to_string(frame))
    return true
}
