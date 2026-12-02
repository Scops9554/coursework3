package main

import "type"
import "parser"
import "compiler"
import virtual_machine "virtual machine"

import "core:os"
import "core:fmt"
import "core:path/filepath"
import "core:mem"

Script_Context :: struct {
    comp_ctx: compiler.Compile_Context,
    parser:   parser.Parser,
    source:   string,
}

script_context_init :: proc(
    ctx: ^Script_Context,
    source: string,
    interner: ^type.String_Interner,
    constants: ^virtual_machine.Constant_Objects,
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
    working_dir, w_err := os.get_working_directory(context.temp_allocator)
    assert(w_err == nil, "could not get current working directory")

    source_path, p_err := filepath.join([]string{working_dir, relative_path}, context.temp_allocator)
    assert(p_err == nil, "could not get source file path")

    defer free_all(context.temp_allocator)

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

    vm := virtual_machine.VM{}
    if virtual_machine.init(&vm) != nil {
        fmt.eprintln("Failed to initialise the VM")
        os.exit(1)
    }
    defer virtual_machine.deinit(&vm)

    relative_path := "code.phy" when true || ODIN_DEBUG else os.args[1]

    script_ctx := Script_Context{}
    script_context_init(
        &script_ctx, read_source_file(relative_path), &vm.strings, &vm.constants, context.allocator
    )
    defer script_context_deinit(&script_ctx)

    function, ok := _load(&script_ctx)
    if !ok do return

    virtual_machine.add_environment(&vm, script_ctx.comp_ctx.globals)
    defer virtual_machine.remove_environment(&vm)

    virtual_machine.add_call_info(&vm, true, 0)
    vm.stack[0] = function
    virtual_machine.push_call_frame(&vm, function)

    virtual_machine.run(&vm)
}
