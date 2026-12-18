package type

import "core:mem"
import vmem "core:mem/virtual"

Constant_Objects :: struct {
    using store: Obj_Store,
    arena: vmem.Arena,
}

allocate_constant :: proc(
    size: int, tag: Object_Type, consts: ^Obj_Store
) -> (
    obj: ^Object, err: mem.Allocator_Error
) {
    allocator := (^Constant_Objects)(consts).allocator
    obj = cast(^Object)mem.alloc(size, allocator=allocator) or_return
    return obj, nil
}

Obj_Store :: struct {
    allocator:  mem.Allocator,
    alloc_proc: #type proc(size: int, tag: Object_Type, objects: ^Obj_Store) -> (obj: ^Object, err: mem.Allocator_Error)
}

allocate_object_type :: proc($T: typeid, store: ^Obj_Store) -> (obj: ^T, err: mem.Allocator_Error)
    where T != String
{
    tag: Object_Type =
        .Table       when T == Table       else
        .List        when T == List        else
        .Proc        when T == Procedure   else
        .Native_Proc when T == Native_Proc else
        .Module      when T == Module      else
        #panic("Invalid type $T is not an object")
    obj = cast(^T)store.alloc_proc(size_of(T), tag, store) or_return
    obj.type = tag
    return obj, nil
}

@require_results
create_string :: proc(
    set: ^String_Interner, chars: string, store: ^Obj_Store
) -> (
    str: ^String, err: mem.Allocator_Error
) {
    as_slice := transmute([]u8)chars
    length := len(as_slice)

    // get the strings hash
    hash: u32 = 2166136261
    for i in 0 ..< len(chars) {
        hash ~= u32(chars[i])
        hash *= 16777619
    }

    // check if the string is internalised
    for k, _ in set {
        key_chars := get_chars(k)
        if k.hash == hash &&
            len(key_chars) == length &&
            mem.compare(key_chars, as_slice) == 0 {
            return k, nil
        }
    }

    size := size_of(String) + length
    str = cast(^String)store.alloc_proc(size, .String, store) or_return
    str.len = u32(length)

    copy(get_chars(str), chars)
    str.hash = hash

    set[str] = Nil{}
    return str, nil
}

@require_results
create_list :: proc(#any_int len, cap: int, store: ^Obj_Store) -> (list: ^List, err: mem.Allocator_Error) {
    list = allocate_object_type(List, store) or_return
    list.elements = make([dynamic]Value, len, cap, store.allocator) or_return
    return list, nil
}

@require_results
create_dict :: proc(cap: int, store: ^Obj_Store) -> (dict: ^Table, err: mem.Allocator_Error) {
    dict = allocate_object_type(Table, store) or_return
    dict.values = make(map[Value]Value, capacity=cap, allocator=store.allocator)
    return dict, nil
}

@require_results
// bug squahed: procedure used to take a parameter as an argument, and then not use that chunk -> memory leak
create_function :: proc(
    name: ^String, arity: int, store: ^Obj_Store
) -> (
    fn: ^Procedure, err: mem.Allocator_Error
) {
    fn = allocate_object_type(Procedure, store) or_return
    fn.chunk = make_chunk(store.allocator)
    fn.arity = arity
    fn.name = name
    return fn, nil
}

@require_results
create_native_proc :: proc(
    function: Native_Proc_Type, name: ^String, store: ^Obj_Store,
) -> (
    fn: ^Native_Proc, err: mem.Allocator_Error
) {
    fn = allocate_object_type(Native_Proc, store) or_return
    fn.function = function
    fn.name = name
    return fn, nil
}

@require_results
create_module :: proc(name: ^String, cap: int, store: ^Obj_Store) -> (module: ^Module, err: mem.Allocator_Error) {
    module = allocate_object_type(Module, store) or_return
    module.name = name
    module.values = make(map[^String]Value, store.allocator)
    return module, nil
}
