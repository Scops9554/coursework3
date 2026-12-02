package vm

import "../type"

import "core:mem"
import vmem "core:mem/virtual"

Constant_Objects :: struct {
    using store: type.Obj_Store(Constant_Objects),
    arena: vmem.Arena,
}

allocate_constant :: proc(size: int, tag: type.Type, consts: ^Constant_Objects) -> (obj: ^type.Obj, err: mem.Allocator_Error) {
    obj = cast(^type.Obj)mem.alloc(size, allocator=consts.allocator) or_return
    return obj, nil
}
