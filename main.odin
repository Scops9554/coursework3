package main

import "type"
import "parser"
import "compiler"
import "vm"

import "core:os"
import "core:fmt"
import "core:path/filepath"
import "core:mem"
import "base:runtime"

Script_Context :: struct {
    comp_ctx: compiler.Compile_Context,
    parser:   parser.Parser,
    source:   string,
}

script_context_init :: proc(
    ctx: ^Script_Context,
    source: string,
    interner: ^type.String_Interner,
    constants: ^type.Constant_Objects,
    allocator := context.allocator
) {
    parser.parser_init(&ctx.parser, source, allocator)
    compiler.compile_context_init(&ctx.comp_ctx, source, interner, constants, allocator)
    ctx.source = source
}

script_context_deinit :: proc(ctx: ^Script_Context) {
    parser.parser_deinit(&ctx.parser)
    compiler.compile_context_deinit(&ctx.comp_ctx)
    delete(ctx.source)
}

read_source_file :: proc(relative_path: string, allocator := context.allocator) -> string {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    working_dir, w_err := os.get_working_directory(context.temp_allocator)
    assert(w_err == nil, "could not get current working directory")

    source_path, p_err := filepath.join([]string{working_dir, relative_path}, context.temp_allocator)
    assert(p_err == nil, "could not get source file path")

    bytes, err := os.read_entire_file(source_path, allocator)
    assert(err == nil, "could not read source code")
    return string(bytes)
}

main :: proc() {
    when ODIN_DEBUG {
        track: mem.Tracking_Allocator
        mem.tracking_allocator_init(&track, context.allocator)

        context.allocator = mem.tracking_allocator(&track)

        defer {
            if len(track.allocation_map) > 0 {
                fmt.eprintf("=== Allocations not freed ===\n")
                for _, entry in track.allocation_map {
                    fmt.eprintf("- %v bytes @ %v\n", entry.size, entry.location)
                }
            }
            mem.tracking_allocator_destroy(&track)
        }
    }

    vmachine := vm.VM{}
    if vm.init(&vmachine) != nil {
        fmt.eprintln("Failed to initialise the VM")
        os.exit(1)
    }
    defer vm.deinit(&vmachine)

    relative_path := "code.phy" when true || ODIN_DEBUG else os.args[1]

    script_ctx := Script_Context{}
    script_context_init(
        &script_ctx, read_source_file(relative_path), &vmachine.strings, &vmachine.constants, context.allocator
    )
    defer script_context_deinit(&script_ctx)

    function, ok := _load(&script_ctx)
    if !ok do return

    vm.add_environment(&vmachine, script_ctx.comp_ctx.globals)
    defer vm.remove_environment(&vmachine)

    vm.add_call_info(&vmachine, true, 0)
    vmachine.stack[0] = function
    vm.push_call_frame(&vmachine, function)

    vm.run(&vmachine)
}
