package type

import "core:mem"

Type :: enum u8 {
    String,
    List,
    Dictionary,
    Function,
    Native_Function,
    Module,
}

Obj :: struct {
    type: Type,
    mark: bool,
    next: ^Obj,
    allocator: ^mem.Allocator,
}

is_object :: proc(value: Value) -> bool {
    _, is_obj := value.(^Obj)
    return is_obj
}
