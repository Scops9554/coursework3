package error

import "core:strings"
import "core:fmt"
import "base:runtime"

report :: proc(source: string, #any_int line, start, end: int, message: string, args: ..any, type := "Error") {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	lines := strings.split(source, "\n", context.temp_allocator)

    line_start: int
    for l in lines[:line - 1] {
        line_start += len(l)
    }

	fmt.eprintfln("[Line %i] \x1b[31m%s\x1b[0m:", line, type)
    for i in max(0, line - 4) ..< line {
        fmt.eprintfln("| %5d:    %s", i + 1, lines[i])
    }

    sb := strings.builder_make(context.temp_allocator)
    defer strings.builder_destroy(&sb)

    for i in 0 ..< start - line_start - line + 13 {
        strings.write_byte(&sb, ' ')
    }

    strings.write_string(&sb, "\x1b[32m^")

    if int(end) - int(start) > 1 {
        for i in 0 ..< end - start - 2 {
            strings.write_byte(&sb, '-')
        }
        strings.write_byte(&sb, '^')
    }
    strings.write_string(&sb, "\x1b[0m")

    fmt.eprintln(strings.to_string(sb))
	fmt.eprintfln(message, ..args)
    fmt.println()
}
