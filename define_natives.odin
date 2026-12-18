package main

import "parser"
import "type"
import "compiler"
import VM "vm"

import "core:os"
import "core:io"
import "core:unicode/utf8"
import "core:fmt"
import "core:strings"
import "base:intrinsics"

// file_name excludes extensions
get_source_file_path :: proc(file_name: string) -> (path: string, err: os.Error) {
    working_dir := os.get_working_directory(context.allocator) or_return
    source_path := strings.join([]string{working_dir, "/", file_name, ".phy"}, "", context.allocator) or_return
    delete(working_dir)
    return source_path, nil
}

_print :: proc(args: []type.Value, end := "\n") {
    if len(args) == 0 {
        fmt.println()
    } else {
        for value in args[:len(args) - 1] {
            type.print_value(value, end=" ")
        }
        type.print_value(args[len(args) - 1], end)
    }
}

_load :: proc(script_ctx: ^Script_Context) -> (function: ^type.Procedure, ok: bool) {
    context.allocator = script_ctx.parser.allocator
    nodes := parser.parse(&script_ctx.parser)
    context.allocator = script_ctx.parser.ctx_alloc

    define_builtins(&script_ctx.comp_ctx)
    compiler.compile(&script_ctx.comp_ctx, nodes[:])

    if script_ctx.comp_ctx.error_count > 0 ||
        script_ctx.parser.error_count > 0 {
        return nil, false
    }
    return script_ctx.comp_ctx.func, true
}

get_args :: proc(vm: ^VM.VM) -> []type.Value {
    frame := VM.top_frame(vm)
    args := frame.window[1:frame.top]
    frame.top = 1
    return args
}

push_results :: proc(vm: ^VM.VM, results: ..type.Value) -> int {
    frame := VM.top_frame(vm)
    copy(frame.window[frame.top:], results)
    frame.top += len(results)
    return len(results)
}

define_builtins :: proc(c: ^compiler.Compile_Context) {
    compiler.define_builtin_function(c, "print",
        proc(vm: rawptr) -> (int, Maybe(string)) {
            _print(get_args(cast(^VM.VM)vm))
            return 0, nil
        }
    )

    compiler.define_builtin_function(c, "input",
        proc(vm: rawptr) -> (int, Maybe(string)) {
            vm := cast(^VM.VM)vm
            args := get_args(vm)
            if len(args) > 0 {
                _print(args, end="")
            }

            buf := make([dynamic]u8)
            defer delete(buf)
            stream := os.to_stream(os.stdin)

            for {
                char, size, read_err := io.read_rune(stream)
                if read_err != nil {
                    return 0, fmt.tprintf("unable to read from the stdin - %s", read_err)
                } else if char == '\n' {
                    break
                }
                bytes, _ := utf8.encode_rune(char)
                append(&buf, ..bytes[:size])
            }

            input, e := type.create_string(&vm.strings, string(buf[:]), &vm.gc)
            if e != nil {
                return 0, "Failed allocation"
            }
            return push_results(vm, input), nil
        }
    )

    compiler.define_builtin_function(c, "use",
        proc(vm: rawptr) -> (int, Maybe(string)) {
            vm := cast(^VM.VM)vm
            args := get_args(vm)
            if len(args) != 1 {
                // consider using the vm runtime_error proc
                return 0, fmt.tprintf("procedure 'use' only expects 1 argument, recieved %d.", len(args))
            }

            relative_path := args[0]
            if !type.is_string(relative_path) {
                return 0, "Invalid file path."
            }

            str, _ := type.get_string(relative_path.(^type.Object))
            source_file_path, err := get_source_file_path(str)
            if err != nil {
                return 0, "could not get the source file path"
            }
            defer delete(source_file_path)

            bytes, serr := os.read_entire_file(source_file_path, context.allocator)
            if serr != nil {
                return 0, "could not read the source code file"
            }

            script_ctx := Script_Context{}
            script_context_init(&script_ctx, string(bytes), &vm.strings, &vm.constants)
            defer script_context_deinit(&script_ctx)

            code, ok := _load(&script_ctx)
            if !ok do return 0, nil

            frame := VM.top_frame(vm)
            VM.push_stack(frame, code)
            VM.add_call_info(vm, true, frame.top)
            VM.push_call_frame(vm, code)

            VM.add_environment(vm, script_ctx.comp_ctx.globals)
            defer VM.remove_environment(vm)

            ok = VM.run(vm)
            if !ok do return 0, nil

            name, str_err := type.create_string(&vm.strings, "this is a test", &vm.constants.store)
            if str_err != nil {
                return 0, "Failed to allocate string object for module name"
            }

            module, e := type.create_module(name, len(vm.env.globals), &vm.constants.store)
            if e != nil {
                return 0, fmt.tprintf("could not allocate memory for module object: %s.", e)
            }
            for n in vm.env.globals {
                module.values[n.name] = n.value
            }

            return push_results(vm, module), nil
        }
    )
}
