package type

import "core:fmt"
import "core:strings"
import "core:io"
import "core:os"

Value :: union {
    i64,
    f64,
    bool,
    Nil,
    ^Object,
}

Nil :: struct {}

is_int :: proc(value: Value) -> bool {
    _, ok := value.(i64)
    return ok
}

is_float :: proc(value: Value) -> bool {
    _, ok := value.(f64)
    return ok
}

is_number :: proc(value: Value) -> bool {
    return is_int(value) || is_float(value)
}

to_float :: proc(value: Value) -> f64 {
    if val, ok := value.(i64); ok {
        return f64(val)
    }
    return value.(f64)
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
    sb := strings.builder_make()
    _write_value(&sb, value)
    return strings.to_string(sb)
}

@(private="file")
_write_value :: proc(sb: ^strings.Builder, value: Value, strings_marked := false) {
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
            if strings_marked do strings.write_byte(sb, '\'')
            strings.write_string(sb, get_string(cast(^String)v))
            if strings_marked do strings.write_byte(sb, '\'')

        case .Dictionary:
            dict := cast(^Dictionary)v
            i := 0

            strings.write_byte(sb, '{')
            for key, value in dict.values {
                i += 1
                _write_value(sb, key, strings_marked = true)
                strings.write_string(sb, ": ")
                _write_value(sb, value, strings_marked = true)
                if i < len(dict.values) {
                    strings.write_string(sb, ", ")
                }
            }
            strings.write_byte(sb, '}')

        case .List:
            list := cast(^List)v
            strings.write_byte(sb, '[')
            for elem, i in list.elements {
                _write_value(sb, elem, strings_marked = true)
                if i < len(list.elements) - 1 {
                    strings.write_string(sb, ", ")
                }
            }
            strings.write_byte(sb, ']')

        case .Type:

        case .Type_Instance:

        case .Function:
            func := cast(^Function)v
            __crocodile(sb, "fn", get_string(func.name))

        case .Native_Function:
            func := cast(^Native_Function)v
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
        case .Function, .Native_Function:
            return "<fn>"
        case .Module:
            return "<module>"
        case .Dictionary:
            return "dict"
        case .List:
            return "list"
        case .Type:
            return "type"
        case .Type_Instance:
            type := cast(^Type_Instance)v
            return get_string(type.base.name)
        }
    }

    return "undefined"
}
