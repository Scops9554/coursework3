package type

import "core:mem"
import vmem "core:mem/virtual"

Constant_Objects :: struct {
    using store: Obj_Store(Constant_Objects),
    arena: vmem.Arena,
}

allocate_constant :: proc(
    size: int, tag: Object_Type, consts: ^Constant_Objects
) -> (
    obj: ^Object, err: mem.Allocator_Error
) {
    obj = cast(^Object)mem.alloc(size, allocator=consts.allocator) or_return
    return obj, nil
}

Obj_Store :: struct($T: typeid) {
    allocator:  mem.Allocator,
    alloc_proc: #type proc(size: int, tag: Object_Type, objects: ^T) -> (obj: ^Object, err: mem.Allocator_Error)
}

allocate_object_type :: proc($T: typeid, store: ^Obj_Store($S)) -> (obj: ^T, err: mem.Allocator_Error)
    where T != String
{
    tag: Object_Type =
        .Dictionary      when T == Dictionary      else
        .List            when T == List            else
        .Type            when T == Type            else
        .Type_Instance   when T == Type_Instance   else
        .Function        when T == Function        else
        .Native_Function when T == Native_Function else
        .Module          when T == Module          else
        #panic("Invalid type $T is not an object")
    obj = cast(^T)store.alloc_proc(size_of(T), tag, cast(^S)store) or_return
    obj.type = tag
    obj.allocator = &store.allocator
    return obj, nil
}

@require_results
create_string :: proc(
    set: ^String_Interner, chars: string, store: ^Obj_Store($S)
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
    str = cast(^String)store.alloc_proc(size, .String, cast(^S)store) or_return
    str.len = u32(length)

    copy(get_chars(str), chars)
    str.hash = hash

    set[str] = Nil{}
    return str, nil
}

@require_results
create_list :: proc(cap: int, store: ^Obj_Store($S)) -> (list: ^List, err: mem.Allocator_Error) {
    list = allocate_object_type(List, store) or_return
    list.elements = make([dynamic]Value, len=0, cap=cap, allocator=list.allocator^) or_return
    return list, nil
}

@require_results
create_dict :: proc(cap: int, store: ^Obj_Store($S)) -> (dict: ^Dictionary, err: mem.Allocator_Error) {
    dict = allocate_object_type(Dictionary, store) or_return
    dict.values = make(map[Value]Value, capacity=cap, allocator=dict.allocator^)
    return dict, nil
}

@require_results
create_type :: proc(
    name: string, fields: []string, interner: ^String_Interner, store: ^Obj_Store($S)
) -> (
    type: ^Type, err: mem.Allocator_Error
) {
    type = allocate_object_type(Type, store) or_return
    type.name = create_string(interner, name, store) or_return
    type.fields = make([]^String, len(fields), store.allocator)
    for i in 0 ..< len(fields) {
        type.fields[i] = create_string(interner, fields[i], store) or_return
    }
    return type, nil
}

@require_results
create_type_instance :: proc(base: ^Type, store: ^Obj_Store($S)) -> (instance: ^Type, err: mem.Allocator_Error) {
    instance = allocate_object_type(Type_Instance, store) or_return
    instance.fields = make(map[^String]Value, len(base.fields), store.allocator)
    instance.base = base
    for field in base.fields {
        instance[field] = Nil{}
    }
    return instance, nil
}

@require_results
// bug squahed: procedure used to take a parameter as an argument, and then not use that chunk -> memory leak
create_function :: proc(
    name: ^String, arity: int, store: ^Obj_Store($S)
) -> (
    fn: ^Function, err: mem.Allocator_Error
) {
    fn = allocate_object_type(Function, store) or_return
    fn.chunk = make_chunk(store.allocator)
    fn.arity = arity
    fn.name = name
    return fn, nil
}

@require_results
create_native_function :: proc(
    function: Native_Function_Proc, name: ^String, store: ^Obj_Store($S),
) -> (
    fn: ^Native_Function, err: mem.Allocator_Error
) {
    fn = allocate_object_type(Native_Function, store) or_return
    fn.function = function
    fn.name = name
    return fn, nil
}

@require_results
create_module :: proc(name: ^String, store: ^Obj_Store($S)) -> (module: ^Module, err: mem.Allocator_Error) {
    module = allocate_object_type(Module, store) or_return
    module.name = name
    module.values = make(map[^String]Value, module.allocator^)
    for global in env.globals {
        module.values[global.name] = global.value
    }
    return module, nil
}
