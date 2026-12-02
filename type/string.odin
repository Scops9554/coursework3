package type

import "core:mem"

String_Interner :: map[^String]Nil

String :: struct {
    using header: Obj,
    hash:         u32,
    len:          u32,
}

is_string :: proc(value: Value) -> bool {
    str, is_obj := value.(^Obj)
    return is_obj && str.type == .String
}

to_string :: proc(value: Value) -> ^String {
    return cast(^String)value.(^Obj)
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

get_string_from_object :: proc(obj: ^Obj) -> (str: string, ok: bool) {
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
