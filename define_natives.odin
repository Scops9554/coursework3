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

define_builtins :: proc(c: ^compiler.Compile_Context) {
    compiler.define_builtin_function(c, "print",
        proc(args: []type.Value) -> ([]type.Value, Maybe(string)) {
            _print(args)
            return nil, nil
        }
    )

    when false do compiler.define_builtin_function(c, "input",
        proc(args: []type.Value) -> (results: []type.Value, err: Maybe(string)) {
            _print(args, end="")

            buf := make([dynamic]u8)
            defer delete(buf)
            stream := os.to_stream(os.stdin)

            read_loop: for {
                char, size, read_err := io.read_rune(stream)
                if read_err != nil {
                    return nil,  fmt.tprintf("unable to read from the stdin - %s", err)
                }

                if char == '\n' do break read_loop

                bytes, _ := utf8.encode_rune(char)
                append(&buf, ..bytes[:size])
            }
            input, e := type.create_string()
            return {string(buf[:])}, nil
        }
    )

    when false do define_builtin_function(c, "use",
        proc(frame: ^Call_Frame) -> (ok: bool) {
            relative_path, is_string := get_type_checked_arg(frame, ^Obj, .String)
            if !is_string {
                runtime_error(&vm, "Invalid file path.") // TODO: make this better plz
                return false
            }

            str, _ := get_string(relative_path)
            source_file_path, err := get_source_file_path(str)
            if err != nil {
                runtime_error(&vm, "could not get the source file path")
                return false
            }
            defer delete(source_file_path)

            bytes, serr := os.read_entire_file(source_file_path, context.allocator)
            if serr != nil {
                runtime_error(&vm, "could not read source code file")
                return false
            }

            script_ctx := Script_Context{}
            script_context_init(&script_ctx, string(bytes), context.allocator)
            defer script_context_deinit(&script_ctx)

            code := _load(&script_ctx) or_return
            push_stack(frame, code)
            add_call_info(true, frame.top)
            push_call_frame(code)

            VM.add_environment(script_ctx.comp_ctx.globals)
            defer remove_environment()

            run() or_return

            module, e := create_module(vm.env, cast(^String)relative_path, .Constant)
            if e != nil {
                runtime_error(&vm, "could not allocate memory for module object: %s.", e)
                return false
            }

            pop_stack(frame)
            push_stack(frame, module)

            return true
        }
    )
}

call_with :: proc($P: $T, vm: rawptr, args: []type.Value, $I: int, acc: $A) -> (nresults: int, ok: bool) {
	N :: intrinsics.type_proc_parameter_count(T)
	R :: intrinsics.type_proc_return_count(T)
	when I == N {
		when N == 1 {
			when R == 0 {
                P(acc)
                return 0, true
            } else {
                return push_all(vm, P(acc)), true
            }
		} else {
			when R == 0 {
                P(**acc);
                return 0, true
            } else {
                return push_all(vm, P(**acc)), true
            }
		}
	} else {
		a := from_value(args[I], intrinsics.type_proc_parameter_type(T, I)) or_return
		when I == 0 {
			return call_with(P, vm, args, 1, a)
		} else when I == 1 {
			next := compress_values(acc, a)
			return call_with(P, vm, args, 2, next)
		} else {
			next := compress_values(**acc, a)
			return call_with(P, vm, args, I+1, next)
		}
	}
}

wrap :: proc($P: $T) -> type.Native_Proc_Type where intrinsics.type_is_proc(T) {
	return proc(vm: rawptr, args: []Value) -> (nresults: int, ok: bool) {
		N :: intrinsics.type_proc_parameter_count(T)
		R :: intrinsics.type_proc_return_count(T)
		if len(args) != N {
            return 0, false
        }
		when N == 0 {
			when R == 0 {
                P(); return 0, true
            } else {
                return push_all(vm, P()), true
            }
		} else {
			return call_with(P, vm, args, 0, struct{}{})
		}
	}
}
