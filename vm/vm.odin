package vm

import type "../type"
import "../allocators"

import "core:fmt"
import "core:strings"
import "core:mem"
import "core:slice"
import vmem "core:mem/virtual"
import "base:runtime"

Init_Num_Frames :: 64
Bytes_Per_Frame :: 1024
Init_Stack_Size :: Init_Num_Frames * Bytes_Per_Frame

Call_Frame :: struct {
    function: ^type.Procedure,
    window:   []type.Value,
    ip:       int,
    top:      int,
    base:     int,
}

Call_Info :: struct {
    exit_on_return: bool,
    base:           int,
}

top_call_info :: proc(vm: ^VM) -> (frame: ^Call_Info) {
    return &vm.call_info[len(vm.call_info) - 1]
}

add_call_info :: proc(vm: ^VM, exit_on_return: bool, base: int) {
    append(&vm.call_info, {exit_on_return, base - 1})
}

// requires that the call_info for the stack frame has been added to the linked list
push_call_frame :: proc(vm: ^VM, function: ^type.Procedure) {
    if len(vm.frames) > 0 {
        current_frame := top_frame(vm)
        call_info := top_call_info(vm)
        append(&vm.frames, Call_Frame{
            function = function,
            window = current_frame.window[call_info.base:],
            top = current_frame.top - call_info.base,
            base = call_info.base,
        })
    } else {
        append(&vm.frames, Call_Frame{
            function = function,
            window = vm.stack[:],
            top = 1,
        })
    }
}

pop_call_frame_and_info :: proc(vm: ^VM) {
    pop(&vm.frames)
    pop(&vm.call_info)
}

top_frame :: proc(vm: ^VM, loc := #caller_location) -> (frame: ^Call_Frame) {
	fmt.println("stack_top", loc)
    return &vm.frames[len(vm.frames) - 1]
}

stack_top :: proc(vm: VM) -> int {
	fmt.println("stack_top")
    if len(vm.frames) == 0 do return 0
    f := vm.frames[len(vm.frames) - 1]
    fmt.println("byebye")
    return f.base + f.top
}

Global :: struct {
    name:  ^type.String,
    value: type.Value,
}

Environment :: struct {
    globals:   [dynamic]type.Value,
    enclosing: ^Environment,
}

add_environment :: proc(vm: ^VM, globals: [dynamic]type.Value) {
    env := new(Environment)
    // bug squashed: set enclosing to nil -> segfault
    env^ = Environment{globals, vm.env}
    vm.env = env
}

remove_environment :: proc(vm: ^VM) {
    current := vm.env
    vm.env = current.enclosing
    free(current)
}

VM :: struct {
    frames:    [dynamic]Call_Frame,
    call_info: [dynamic]Call_Info,
    stack:     [dynamic]type.Value,
    strings:   type.String_Interner,
    using env: ^Environment,
    constants: type.Constant_Objects,
    gc:        GC_Objects,
}

@require_results
init :: proc(vm: ^VM, allocator := context.allocator) -> mem.Allocator_Error {
    vm.stack         = make([dynamic]type.Value, Init_Stack_Size, allocator) or_return
    vm.call_info     = make([dynamic]Call_Info, 0, Init_Num_Frames, allocator) or_return
    vm.frames        = make([dynamic]Call_Frame, 0, Init_Num_Frames, allocator) or_return
    vm.strings       = make(map[^type.String]type.Nil, 32, allocator) or_return

    vmem.arena_init_growing(&vm.constants.arena) or_return
    vm.constants.allocator = vmem.arena_allocator(&vm.constants.arena)
    vm.constants.alloc_proc = type.allocate_constant

    vm.gc.allocator = allocator
    vm.gc.alloc_proc = allocate_gc_object
    vm.gc.grey_stack = make([dynamic]^type.Object, allocator)
    vm.gc.vm = vm
    return nil
}

deinit :: proc (vm: ^VM) {
    free_gc_objects(vm.gc)
    delete(vm.stack)
    delete(vm.frames)
    delete(vm.call_info)
    delete(vm.strings)
    vmem.arena_destroy(&vm.constants.arena)
}

run :: proc(vm: ^VM) -> (ok: bool) {
    frame := top_frame(vm)
    for {
        current_instruction := type.OpCode(read_byte(frame))

        when ODIN_DEBUG {
            runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
            for value in frame.window[:frame.top] {
                fmt.printf("[%s]", type.value_to_string(value, context.temp_allocator))
            }
            fmt.println()
            fmt.println(current_instruction)
        }

        switch current_instruction {
        case .Return:
            exit := _return(vm, frame, read_byte)
            if exit do return true
            frame = top_frame(vm)

        case .Return_16:
            exit := _return(vm, frame, read_2_bytes)
            if exit do return true
            frame = top_frame(vm)

        case .Pop:
            pop_stack(frame)

        case .Set_Top:
            top := read_byte(frame)
            frame.top = int(top)

        case .Set_Top_16:
            top := read_2_bytes(frame)
            frame.top = int(top)

        case .Constant:
            const := read_constant(frame)
            push_stack(frame, const)

        case .Constant_16:
            const := read_constant_16(frame)
            push_stack(frame, const)

        case .Get_Local:
            slot := read_byte(frame)
            //assert(int(slot) < frame.top)
            push_stack(frame, frame.window[slot])

        case .Get_Local_16:
            slot := read_2_bytes(frame)
            push_stack(frame, frame.window[slot])

        case .Get_Global:
            slot := read_byte(frame)
            push_stack(frame, vm.globals[slot])

        case .Get_Global_16:
            slot := read_2_bytes(frame)
            push_stack(frame, vm.globals[slot])

        case .Set_Local:
            slot := read_byte(frame)
            frame.window[slot] = pop_stack(frame)

        case .Set_Local_16:
            slot := read_2_bytes(frame)
            frame.window[slot] = pop_stack(frame)

        case .Set_Global:
            slot := read_byte(frame)
            vm.globals[slot] = pop_stack(frame)

        case .Set_Global_16:
	        slot := read_2_bytes(frame)
	        vm.globals[slot] = pop_stack(frame)

        case .Equal:
            b1 := pop_stack(frame)
            b2 := pop_stack(frame)
            push_stack(frame, type.values_equal(b1, b2))

        case .Not_Equal:
            b1 := pop_stack(frame)
            b2 := pop_stack(frame)
            push_stack(frame, !type.values_equal(b1, b2))

        // bug squashed: put not as a binary operator when it was a unary operator -> using it would cause an error
        case .Greater,
            .Greater_Equal,
            .Less,
            .Less_Equal,
            .Add,
            .Subtract,
            .Multiply,
            .Divide:
            a, b := pop_stack(frame), pop_stack(frame)

            if type.is_int(a) && type.is_int(b) &&
                current_instruction != .Divide {
                push_stack(frame, binary_operation(b.(i64), a.(i64), current_instruction))

            } else if type.is_number(a) && type.is_number(b) {
                f1 := type.to_float(a)
                f2 := type.to_float(b)
                push_stack(frame, binary_operation(f2, f1, current_instruction))

            } else if type.is_string(a) && type.is_string(b) {
                if current_instruction != .Add {
                    runtime_error(vm, "can only add strings.")
                }
                a_string := type.get_string(type.to_string(a))
                b_string := type.get_string(type.to_string(b))
                runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
                chars := strings.concatenate([]string{b_string, a_string}, context.temp_allocator)

                str, err := type.create_string(&vm.strings, chars, &vm.gc.store)
                if err != nil {
                    panic("Unable to concatenate string: ran out of memory")
                }
                push_stack(frame, str)

            } else {
                runtime_error(
                    vm, "Operands must be a pair of numbers or strings, got '%s' and '%s'.",
                    type.get_type(b), type.get_type(a)
                )
                return false
            }

        case .Get_Field:
            field, kv_store := pop_stack(frame), pop_stack(frame)
            validate_field_selector(vm, kv_store, field) or_return

            obj := kv_store.(^type.Object)
            #partial switch obj.type {
            case .Module:
                module := cast(^type.Module)obj
                push_stack(frame, module.values[type.to_string(field)])
            case:
                runtime_error(vm, "Invalid type for field selector expression '%s'.", type.get_type(obj))
                return false
            }

        case .Set_Field:
            field := pop_stack(frame)
            kv_store := pop_stack(frame)
            value := pop_stack(frame)
            validate_field_selector(vm, kv_store, field) or_return

            obj := kv_store.(^type.Object)
            #partial switch obj.type {
            case .Table:
                dict := cast(^type.Table)obj
                dict.values[field] = value
            case .Module:
                runtime_error(vm, "Cannot reasign fields of module '%s'.", (^type.Module)(obj).name)
                return false
            case:
                runtime_error(vm, "Invalid type for field selector expression '%s'.", type.get_type(obj))
                return false
            }

        case .Get_Index:
            index := pop_stack(frame)
            value := pop_stack(frame)

            obj := ensure_value_indexable(vm, value) or_return
            #partial switch obj.type {
            case .List:
                list := cast(^type.List)obj
                i := validate_list_index(vm, index, len(list.elements)) or_return
                push_stack(frame, list.elements[i])
            case .Table:
                dict := cast(^type.Table)obj
                push_stack(frame, dict.values[index])
            }

        case .Set_Index:
            index := pop_stack(frame)
            target := pop_stack(frame)
            value := pop_stack(frame)

            obj := ensure_value_indexable(vm, target) or_return
            #partial switch obj.type {
            case .List:
                list := cast(^type.List)obj
                i := validate_list_index(vm, index, len(list.elements)) or_return
                list.elements[i] = value
            case .Table:
                dict := cast(^type.Table)obj
                dict.values[index] = value
            }

        case .Get_Slice:
            high := pop_stack(frame)
            low := pop_stack(frame)
            value := pop_stack(frame)
            list := cast(^type.List)ensure_value_sliceable(vm, value) or_return

            from := validate_list_index(vm, low, len(list.elements)) or_return
            to := validate_list_index(vm, high, len(list.elements)) or_return
            // bug squashed: failed to check from <= to -> can pass invalid slice -> odin bounds check error
            if from > to {
                runtime_error(vm, "Invalid slice range %d..<%d.", from, to)
                return false
            }

            cap := to - from
            slice, err := type.create_list(cap, cap, &vm.gc.store)
            if err != nil do panic("Failed memory allocation")
            copy(slice.elements[:], list.elements[from:to])
            // bug squashed: forgot to push the slice to the stack
            push_stack(frame, slice)

        case .Set_Slice:
            high := pop_stack(frame)
            low := pop_stack(frame)
            target := pop_stack(frame)
            value := pop_stack(frame)

            list := cast(^type.List)ensure_value_sliceable(vm, target) or_return

            from := validate_list_index(vm, low, len(list.elements)) or_return
            to := validate_list_index(vm, high, len(list.elements)) or_return
            // bug squashed: failed to check from <= to -> can pass invalid slice -> odin bounds check error
            if from > to {
                runtime_error(vm, "Invalid slice range %d..<%d.", from, to)
                return false
            }
            slice.fill(list.elements[from:to], value)

        case .Init_Dict:
            num_kv_pairs := int(read_byte(frame))
            initialise_dictionary(vm, frame, num_kv_pairs) or_return

        case .Init_Dict_16:
            num_kv_pairs := int(read_2_bytes(frame))
            initialise_dictionary(vm, frame, num_kv_pairs) or_return

        case .Init_List:
            num_elems := int(read_byte(frame))
            initialise_list(vm, frame, num_elems) or_return

        case .Init_List_16:
            num_elems := int(read_2_bytes(frame))
            initialise_list(vm, frame, num_elems) or_return

        case .Negate:
            value := pop_stack(frame)
            #partial switch v in value {
            case i64: push_stack(frame, -v)
            case f64: push_stack(frame, -v)
            case:
                runtime_error(vm, "cant negate non-number value")
                return false
            }

        case .Not:
            value := pop_stack(frame)
            push_stack(frame, is_falsey(value))

        case .Jump:
            offset := read_2_bytes(frame)
            frame.ip += int(offset)

        case .Jump_If_False:
            offset := read_2_bytes(frame)
            if is_falsey(peek(frame)) {
                frame.ip += int(offset)
            }
            pop_stack(frame)

        case .And:
            offset := read_2_bytes(frame)
            if is_falsey(peek(frame)) {
                frame.ip += int(offset)
            } else do pop_stack(frame)

        case .Or:
            offset := read_2_bytes(frame)
            if is_falsey(peek(frame)) {
                pop_stack(frame)
            } else {
                frame.ip += int(offset)
            }

        case .Loop:
            offset := read_2_bytes(frame)
            frame.ip -= int(offset)

        case .Pre_Call:
            callee := frame.window[frame.top - 1]
            obj, is_obj := callee.(^type.Object);
            if is_obj && (obj.type == .Proc || obj.type == .Native_Proc) {
                add_call_info(vm, false, frame.top)
            } else {
                runtime_error(vm, "Attempted to call non-callable value of type '%s'.", type.get_type(callee))
                return false
            }

        case .Call:
            fmt.println("call")
            if len(vm.frames) == Init_Num_Frames {
                runtime_error(vm, "Stack overflow.")
                return false
            }

            call_info := top_call_info(vm)
            append(&vm.frames, Call_Frame{
                window = frame.window[call_info.base:],
                // bug squashed: forget to subtract base from top,
                // meaning that the top idx was artificially high
                top = frame.top - call_info.base,
                base = call_info.base,
            })

            new_frame := top_frame(vm)
            callee := frame.window[call_info.base].(^type.Object)

            arg_count := frame.top - call_info.base - 1

            #partial switch callee.type {
            case .Proc:
                function := cast(^type.Procedure)callee
                if arg_count != function.arity {
                    runtime_error(vm, "Expected %i arguments, got %i.", function.arity, arg_count)
                    return false
                }
                new_frame.function = function

            case .Native_Proc:
                native := cast(^type.Native_Proc)callee
                nresults, err := native.function(vm)
                if message, ok := err.(string); ok {
                    runtime_error(vm, message)
                    return false
                }
                copy(new_frame.window, new_frame.window[1:])
                pop_call_frame_and_info(vm)
                frame.top = frame.top - arg_count + nresults
            }

            fmt.println("call")
            frame = top_frame(vm)
        }
    }
    return true
}

push_stack :: proc(frame: ^Call_Frame, value: type.Value) {
    frame.window[frame.top] = value
    frame.top += 1
}

pop_stack :: proc(frame: ^Call_Frame) -> type.Value {
    frame.top -= 1
    return frame.window[frame.top]
    //v: Value
    //pop_stack_asm(&frame.window[0], &frame.top, &v)
    //return v
}

@(private="file")
peek :: proc(frame: ^Call_Frame) -> type.Value {
    // bug squashed: missing the -1 means nil value is returned as top points to next free space
    //return vm.stack[vm.stack_top - 1]
    return frame.window[frame.top - 1]
}

read_byte :: proc(frame: ^Call_Frame) -> byte {
    b := frame.function.chunk.code[frame.ip]
    frame.ip += 1
    return b
}

read_2_bytes :: proc(frame: ^Call_Frame) -> u16 {
    b1 := u16(read_byte(frame))
    b2 := u16(read_byte(frame))
    // bug squashed: vm.ip += 2 -- caused the ip to increment too far as already incremented by read_byte
    return (b1 << 8) | b2
}

read_constant :: proc(frame: ^Call_Frame) -> type.Value {
    return frame.function.chunk.constants[read_byte(frame)]
}

read_constant_16 :: proc(frame: ^Call_Frame) -> type.Value {
    return frame.function.chunk.constants[read_2_bytes(frame)]
}

@require_results
_return :: proc(vm: ^VM, current: ^Call_Frame, read: proc(^Call_Frame) -> $T) -> (exit: bool)
    where T == u8 || T == u16 {
    v1 := int(read_byte(current))
    n := current.top - v1
    copy(current.window[:n], current.window[current.top-n:current.top])

    call_info := top_call_info(vm)
    pop_call_frame_and_info(vm)
    if call_info.exit_on_return do return true

    frame := top_frame(vm)
    frame.top = current.base + n
    return false
}

binary_operation :: proc(a, b: $T, op: type.OpCode) -> type.Value
    where T == f64 || T == i64 {
    #partial switch op {
        case .Add:           return a + b
        case .Subtract:      return a - b
        case .Divide:        return a / b
        case .Multiply:      return a * b
        case .Greater:       return a > b
        case .Less:          return a < b
        case .Greater_Equal: return a >= b
        case .Less_Equal:    return a <= b
        case: panic("invalid binary operator")
    }
    return nil
}

is_falsey :: proc(value: type.Value) -> bool {
    _, is_nil := value.(type.Nil)
    b, is_bool := value.(bool)
    return is_nil || (is_bool && !b)
}

@require_results
validate_field_selector :: proc(vm: ^VM, kv_store, field: type.Value) -> bool {
    if type.is_object(kv_store) && type.is_string(field) do return true
    runtime_error(vm, "Invalid types for selector expression, '%s' and '%s'", kv_store, field)
    return false
}

@require_results
initialise_dictionary :: proc(vm: ^VM, frame: ^Call_Frame, num_kv_pairs: int) -> bool {
    num_items := num_kv_pairs * 2
    dict, err := type.create_dict(num_kv_pairs, &vm.gc.store)
    if err != nil {
        runtime_error(vm, "unable to allocate dict object: %s", err)
        return false
    }

    // changed the loop so that the items are added in the order that they are written
    // for i in 0 ..< num_kv_pairs {
    //    value := pop_stack(frame)
    //    key := pop_stack(frame)

    for i := num_items; i > 0; i -= 2 {
        key := frame.window[frame.top - i]
        value := frame.window[frame.top - i + 1]
        dict.values[key] = value
    }
    frame.top -= num_items
    push_stack(frame, dict)
    return true
}

@require_results
initialise_list :: proc(vm: ^VM, frame: ^Call_Frame, num_elems: int) -> bool {
    list, err := type.create_list(0, num_elems, &vm.gc.store)
    if err != nil {
        runtime_error(vm, "unable to allocate list object: %s", err)
        return false
    }

    for i := num_elems; i > 0; i -= 1 {
        elem := frame.window[frame.top - i]
        append(&list.elements, elem)
    }
    frame.top -= num_elems
    push_stack(frame, list)
    return true
}

ensure_value_indexable :: proc(vm: ^VM, value: type.Value) -> (obj: ^type.Object, ok: bool) {
    obj, ok = value.(^type.Object)
    if !ok || (obj.type != .List && obj.type != .Table) {
        runtime_error(vm, "can't index into a value of type '%s'.", type.get_type(value))
        return nil, false
    }
    return obj, true
}

ensure_value_sliceable :: proc(vm: ^VM, value: type.Value) -> (obj: ^type.Object, ok: bool) {
    obj, ok = value.(^type.Object)
    if !ok || (obj.type != .List) {
        runtime_error(vm, "can't slice a value of type '%s'.", type.get_type(value))
        return nil, false
    }
    return obj, true
}

validate_list_index :: proc(vm: ^VM, val: type.Value, #any_int len: i64) -> (index: i64, ok: bool) {
    index, ok = val.(i64)
    if !ok {
        runtime_error(vm, "type of index must be 'int', got '%s'.", type.get_type(index))
        return -1, false
    } else if index < 0 || index > len {
        runtime_error(vm, "index %d out of range 0..<%d.", index, len)
        return index, false
    }
    return index, true
}

runtime_error :: proc(vm: ^VM, message: string, args: ..any) {
    frame := top_frame(vm)
    fmt.eprintfln(message, ..args)

    for &frame in vm.frames[:len(vm.frames)] {
        function := frame.function
        line, _ := type.get_line(frame.function.chunk, frame.ip)

        fmt.eprintf("[line %d] in ", line)
        if type.get_string(frame.function.name) == "" {
            fmt.eprintln("<script>")
        } else {
            fmt.eprintfln("%s()", type.get_string(frame.function.name))
        }
    }

    resize(&vm.frames, 0)
    resize(&vm.call_info, 0)
}
