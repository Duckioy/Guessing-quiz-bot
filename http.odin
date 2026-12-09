package main

import "core:c"
import "core:fmt"
import "vendor:curl"
import "base:runtime"

Response :: struct {
    body: [dynamic]byte,
    ctx:  runtime.Context,
}

write_callback :: proc "c" (
    data: [^]byte,
    size: uint,
    nmemb: uint,
    userdata: rawptr,
) -> uint {
    response := (^Response)(userdata) 
    context = response.ctx

    total := size * nmemb

    chunk := data[:total]

    written := append(&response.body, ..chunk)

    return uint(written)
}

http_get :: proc(url: cstring) -> ([dynamic]byte, bool) {
    handle := curl.easy_init()

    if handle == nil {
        fmt.println("Failed to initialize curl")
        return nil, false
    }

    defer curl.easy_cleanup(handle)

    response := Response {
        ctx = context,
    }
    
    curl.easy_setopt(handle, .URL, url)
    curl.easy_setopt(handle, .WRITEFUNCTION, write_callback)
    curl.easy_setopt(handle, .WRITEDATA, &response)

    curl.easy_setopt(handle, .TIMEOUT, c.long(10))
    curl.easy_setopt(handle, .CONNECTTIMEOUT, c.long(5))
    curl.easy_setopt(handle, .FAILONERROR, c.long(1))

    result := curl.easy_perform(handle)

    if result != .E_OK {
        fmt.println("Request Failed:", curl.easy_strerror(result))
        delete(response.body)
        return nil,false
    }

    return response.body, true
}

