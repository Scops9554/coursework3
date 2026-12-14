package type

import "core:mem"

Object_Type :: enum u8 {
    String,
    List,
    Dictionary,
    Type,
    Type_Instance,
    Function,
    Native_Function,
    Module,
}

Object :: struct {
    type: Object_Type,
    mark: bool,
    next: ^Object,
    allocator: ^mem.Allocator,
}

is_object :: proc(value: Value) -> bool {
    _, is_obj := value.(^Object)
    return is_obj
}

String_Interner :: map[^String]Nil

String :: struct {
    using header: Object,
    hash:         u32,
    len:          u32,
}

is_string :: proc(value: Value) -> bool {
    str, is_obj := value.(^Object)
    return is_obj && str.type == .String
}

to_string :: proc(value: Value) -> ^String {
    return cast(^String)value.(^Object)
}

get_chars :: proc(str: ^String) -> []u8 {
    multi_ptr := cast([^]u8)(uintptr(str) + size_of(String))
    return multi_ptr[:str.len]
}

get_string :: proc {
    get_string_from_string_object,
    get_string_from_object,
}

get_string_from_string_object :: proc(physh_string: ^String) -> string {
    return cast(string)get_chars(physh_string)
}

get_string_from_object :: proc(obj: ^Object) -> (str: string, ok: bool) {
    if obj.type != .String do return "", false
    return get_string_from_string_object(cast(^String)obj), true
}

strings_equal :: proc {
    strings_equal_obj,
    strings_equal_obj_builtin,
}

strings_equal_obj :: proc(s1, s2: ^String) -> bool {
    return s1.hash == s2.hash && mem.compare(get_chars(s1), get_chars(s2)) == 0
}

strings_equal_obj_builtin :: proc(s1: ^String, s2: string) -> bool {
    return get_string_from_string_object(s1) == s2
}

List :: struct {
    using header: Object,
    elements:     [dynamic]Value,
}

Dictionary :: struct {
    using header: Object,
    values:       map[Value]Value,
}

Type :: struct {
    using _: Object,
    name:    ^String,
    fields:  []^String,
}

Type_Instance :: struct {
    using _: Object,
    base:    ^Type,
    fields:  map[^String]Value,
}

Function :: struct {
    using header: Object,
    chunk:        Chunk,
    arity:        int,
    name:         ^String,
}

Native_Function_Proc :: #type proc(args: []Value) -> ([]Value, Maybe(string))

Native_Function :: struct {
    using obj: Object,
    name:      ^String,
    function:  Native_Function_Proc,
}

Module :: struct {
    using header: Object,
    values:       map[^String]Value,
    name:         ^String,
}

