package type

import "core:mem"

List :: struct {
    using header: Obj,
    elements:     [dynamic]Value,
}

Dictionary :: struct {
    using header: Obj,
    values:       map[Value]Value,
}

Module :: struct {
    using header: Obj,
    values:       map[^String]Value,
    name:         ^String,
}
