package type

import "core:fmt"
import "core:strings"
import "core:io"
import "core:os"
import "base:intrinsics"

Named_Value :: struct {
    name:  ^String,
    value: Value,
}

Value :: union {
    i64,
    f64,
    bool,
    Nil,
    ^Object,
}

Nil :: struct {}

check_union_type :: proc(value: $T, $A: typeid) -> bool where intrinsics.type_is_union(T) {
    _, ok := value.(A)
    return ok
}

is_int :: proc(value: Value) -> bool {
    return check_union_type(value, i64)
}

is_float :: proc(value: Value) -> bool {
    return check_union_type(value, f64)
}

is_number :: proc(value: Value) -> bool {
    return is_int(value) || is_float(value)
}

is_nil :: proc(value: Value) -> bool {
    return check_union_type(value, Nil)
}

is_bool :: proc(value: Value) -> bool {
    return check_union_type(value, bool)
}

// assumes that value is either a floating pointer or integer number
to_float :: proc(value: Value) -> f64 #no_type_assert {
    val, ok := value.(f64)
    if ok do return val
    return f64(value.(i64))
}

values_equal :: proc(a, b: Value) -> (eq: bool) {
    switch at in a {
    case f64:
        bval, ok := b.(f64)
        return ok && bval == at
    case i64:
        bval, ok := b.(i64)
        return ok && bval == at
    case bool:
        bval, ok := b.(bool)
        return ok && bval == at
    case Nil:
        bval, ok := b.(Nil)
        return ok
    case ^Object:
        return at == b.(^Object)
    }
    return false
}

print_value :: proc(value: Value, end := "\n") {
    sb := strings.builder_make()
    defer strings.builder_destroy(&sb)

    _write_value(&sb, value)
    strings.write_string(&sb, end)

    stream := os.to_stream(os.stdout)
    io.write_string(stream, strings.to_string(sb))
}

value_to_string :: proc(value: Value, allocator := context.allocator) -> string {
    // bug squashed: memory leak because did not pass allocator as argument
    // so calls used context.allocator when supposed to use context.temp_allocator
    sb := strings.builder_make(allocator)
    _write_value(&sb, value)
    return strings.to_string(sb)
}

@(private="file")
_write_value :: proc(sb: ^strings.Builder, value: Value, quotation_marks := false) {
    __crocodile :: proc(sb: ^strings.Builder, type, name: string) {
        strings.write_byte(sb, '<')
        strings.write_string(sb, type)
        strings.write_string(sb, " '")
        strings.write_string(sb, name)
        strings.write_string(sb, "'>")
    }

    switch v in value {
    case bool: strings.write_string(sb, v ? "true" : "false")
    case Nil:  strings.write_string(sb, "nil")
    case f64:  strings.write_f64(sb, v, 'f')
    case i64:  strings.write_i64(sb, v)

    case ^Object:
        switch v.type {
        case .String:
            if quotation_marks do strings.write_byte(sb, '\'')
            strings.write_string(sb, get_string(cast(^String)v))
            if quotation_marks do strings.write_byte(sb, '\'')

        case .Table:
            dict := cast(^Table)v
            i := 0

            strings.write_byte(sb, '{')
            for key, value in dict.values {
                i += 1
                _write_value(sb, key, quotation_marks=true)
                strings.write_string(sb, ": ")
                _write_value(sb, value, quotation_marks=true)
                if i < len(dict.values) {
                    strings.write_string(sb, ", ")
                }
            }
            strings.write_byte(sb, '}')

        case .List:
            list := cast(^List)v
            strings.write_byte(sb, '[')
            for elem, i in list.elements {
                _write_value(sb, elem, quotation_marks = true)
                if i < len(list.elements) - 1 {
                    strings.write_string(sb, ", ")
                }
            }
            strings.write_byte(sb, ']')

        case .Proc:
            func := cast(^Procedure)v
            __crocodile(sb, "fn", get_string(func.name))

        case .Native_Proc:
            func := cast(^Native_Proc)v
            __crocodile(sb, "fn", get_string(func.name))

        case .Module:
            module := cast(^Module)v
            __crocodile(sb, "module", get_string(module.name))
        }
    }
}

get_type :: proc(value: Value, end := "\n") -> string {
    switch v in value {
    case bool: return "bool"
    case Nil:  return "nil"
    case f64:  return "float"
    case i64:  return "int"

    case ^Object:
        switch v.type {
        case .String:
            return "string"
        case .Proc, .Native_Proc:
            return "<proc>"
        case .Module:
            return "<module>"
        case .Table:
            return "dict"
        case .List:
            return "list"
        }
    }
    unreachable()
}
