package main

import "core:os"
import "core:strconv"
import "core:strings"
import "core:unicode"
import stbi "vendor:stb/image"

foreign import tesseract "system:tesseract"

OCR :: distinct rawptr

foreign tesseract {
    TessBaseAPICreate :: proc "c" () -> OCR ---
    TessBaseAPIDelete :: proc "c" (api: OCR) ---
    TessBaseAPIInit3 :: proc "c" (api: OCR, path, language: cstring) -> i32 ---
    TessBaseAPISetPageSegMode :: proc "c" (api: OCR, mode: i32) ---
    TessBaseAPISetImage :: proc "c" (api: OCR, pixels: [^]byte, width, height, channels, stride: i32) ---
    TessBaseAPISetSourceResolution :: proc "c" (api: OCR, dpi: i32) ---
    TessBaseAPIGetTsvText :: proc "c" (api: OCR, page: i32) -> cstring ---
    TessBaseAPIClear :: proc "c" (api: OCR) ---
    TessDeleteText :: proc "c" (text: cstring) ---
}

scene_reader :: proc() -> OCR {
    api := TessBaseAPICreate()
    if api == nil {return nil}
    path: cstring
    if os.exists(".tessdata/eng.traineddata") {path = ".tessdata"}
    if TessBaseAPIInit3(api, path, "eng") != 0 {
        TessBaseAPIDelete(api)
        return nil
    }
    // Sparse text mode finds disconnected headings and corner logos.
    PSM_SPARSE_TEXT :: 11
    TessBaseAPISetPageSegMode(api, PSM_SPARSE_TEXT)
    return api
}

normalized_words :: proc(text: string) -> string {
    b := strings.builder_make(context.temp_allocator)
    space := false
    for r in text {
        if unicode.is_letter(r) || unicode.is_number(r) {
            if space {strings.write_byte(&b, ' ')}
            strings.write_rune(&b, unicode.to_lower(r))
            space = false
        } else {
            space = strings.builder_len(b) > 0
        }
    }
    return strings.to_string(b)
}

spoiler_text :: proc(text, title: string) -> bool {
    words := normalized_words(text)
    if words == "" {return false}
    name := normalized_words(title)
    if name != "" {
        // Keep word boundaries for short names like "It" and "Go".
        if words == name {return true}
        if len(name) < 4 {
            for word in strings.fields(words, context.temp_allocator) {
                if word == name {return true}
            }
        } else {
            compact, _ := strings.replace_all(words, " ", "", context.temp_allocator)
            target, _ := strings.replace_all(name, " ", "", context.temp_allocator)
            if strings.contains(compact, target) {return true}
        }
    }
    for phrase in ([]string{
        "press any key", "press start", "press enter to start", "press any button",
        "main menu", "new game", "load game", "exit game", "quit game",
        "pre order now", "wishlist now", "available now", "coming soon",
        "add to wishlist", "official trailer", "buy now",
    }) {
        if strings.contains(words, phrase) {return true}
    }
    return false
}

// Tesseract TSV level 5 rows describe individual words. Large lettering
// also catches promotional cards when the stylized title is misread.
scene_text_allowed :: proc(tsv, title: string, height: int) -> bool {
    text := strings.builder_make(context.temp_allocator)
    rows := tsv
    for row in strings.split_lines_iterator(&rows) {
        if !strings.has_prefix(row, "5\t") {continue}
        fields := strings.split(row, "\t", context.temp_allocator)
        if len(fields) != 12 {continue}
        word_height, _ := strconv.parse_int(fields[9], 10)
        confidence, _ := strconv.parse_f64(fields[10])
        if word_height*8 >= height && confidence >= 50 && len(fields[11]) >= 2 {
            return false
        }
        strings.write_string(&text, fields[11])
        strings.write_byte(&text, ' ')
    }
    return !spoiler_text(strings.to_string(text), title)
}

scene_allowed :: proc(api: OCR, data: []byte, title: string) -> bool {
    if api == nil || !image_dimensions(data) {return false}
    w, h, channels: i32
    gray := stbi.load_from_memory(raw_data(data), i32(len(data)), &w, &h, &channels, 1)
    if gray == nil {return false}
    defer stbi.image_free(gray)
    pixels := gray

    // Limit OCR work without lowering the resolution of the displayed image.
    scaled: []byte
    defer delete(scaled)
    if w > 1280 {
        height := max(i32(1), h*1280/w)
        scaled = make([]byte, int(height)*1280)
        if stbi.resize_uint8_linear(gray, auto_cast w, auto_cast h, 0,
            raw_data(scaled), 1280, auto_cast height, 0, .CHANNEL_1) == nil {
            return false
        }
        w, h = 1280, height
        pixels = raw_data(scaled)
    }
    TessBaseAPISetImage(api, pixels, w, h, 1, w)
    defer TessBaseAPIClear(api)
    TessBaseAPISetSourceResolution(api, 150)
    tsv := TessBaseAPIGetTsvText(api, 0)
    if tsv == nil {return false}
    defer TessDeleteText(tsv)
    return scene_text_allowed(string(tsv), title, int(h))
}
