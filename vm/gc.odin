package vm

import "../type"

import "core:fmt"
import "core:mem"

GC_Objects :: struct {
    using store: type.Obj_Store(GC_Objects),
    next:        ^type.Object,
    allocations: u32,
    mark:        bool,
    count:       u32,
    heap_size:   u32,
    next_sweep:  u32,
    grey_stack:  [dynamic]^type.Object,
    vm:          ^VM,
}

@require_results
allocate_gc_object :: proc(
    size: int,
    tag: type.Object_Type,
    gc: ^GC_Objects,
) -> (obj: ^type.Object, err: mem.Allocator_Error) {
    if ODIN_DEBUG || gc.heap_size >= gc.next_sweep {
        collect_garbage(gc.vm)
    }

    obj = cast(^type.Object)mem.alloc(size, allocator=gc.allocator) or_return
    obj^ = type.Object{tag, gc.mark, gc.next, &gc.allocator}

    gc.next = obj
    gc.count += 1
    gc.heap_size += u32(size)

    return obj, nil
}

free_gc_objects :: proc(gc: GC_Objects) {
    delete(gc.grey_stack)

    object := gc.next
    for object != nil {
        temp := object.next
        free_object(object)
        object = temp
    }
}

free_object :: proc(unreached: ^type.Object) {
    switch unreached.type {
    case .String, .Native_Function:
        free(unreached)
    case .Function:
        function := cast(^type.Function)unreached
        type.delete_chunk(&function.chunk)
        free(function)
    case .Module:
        module := cast(^type.Module)unreached
        delete(module.values)
        free(module)
    case .Dictionary:
        m := cast(^type.Dictionary)unreached
        delete(m.values)
        free(m)
    case .List:
        m := cast(^type.List)unreached
        delete(m.elements)
        free(m)
    case .Type:
        unimplemented()
    case .Type_Instance:
        unimplemented()
    }
}

collect_garbage :: proc(vm: ^VM) {
    mark_value :: proc(vm: ^VM, value: type.Value) {
        if v, ok := value.(^type.Object); ok {
            mark_object(vm, v)
        }
    }

    mark_object :: proc(vm: ^VM, obj: ^type.Object) {
        if obj == nil do return
        obj.mark = vm.gc_objects.mark
        append(&vm.gc_objects.grey_stack, obj)
    }

    for &value in vm.stack[:stack_top(vm^)] {
        mark_value(vm, value)
    }

    for frame in vm.frames[:len(vm.frames)] {
        mark_object(vm, frame.function)
    }

    if vm.env != nil {
        for &global in vm.globals {
            mark_value(vm, global)
        }
    }

    for len(vm.gc_objects.grey_stack) > 0 {
        obj := pop(&vm.gc_objects.grey_stack)
        switch obj.type {
        case .String:
            // nothing
        case .Function:
            function := cast(^type.Function)obj
            mark_object(vm, function.name)
            for value in function.chunk.constants {
                mark_value(vm, value)
            }
        case .Native_Function:
            function := cast(^type.Native_Function)obj
            mark_object(vm, function.name)
        case .Module:
            module := cast(^type.Module)obj
            for name, &value in module.values {
                mark_value(vm, value)
                mark_object(vm, name)
            }
        case .Dictionary:
            dict := cast(^type.Dictionary)obj
            for name, &value in dict.values {
                mark_value(vm, value)
                mark_value(vm, name)
            }
        case .List:
            list := cast(^type.List)obj
            for &elem in list.elements {
                mark_value(vm, elem)
            }
        case .Type:
            unimplemented()
        case .Type_Instance:
            unimplemented()
        }
    }

    previous: ^type.Object = nil
    current := vm.gc_objects.next

    // delete unmarked objects
    for current != nil {
        if current.mark == vm.gc_objects.mark {
            previous = current
            current = current.next

        } else {
            vm.gc_objects.count -= 1
            unreached := current
            current = current.next

            if previous != nil {
                previous.next = current
            } else {
                vm.gc_objects.next = current
            }

            if type.is_string(unreached) {
                delete_key(&vm.strings, type.to_string(unreached))
            }

            // bug squashed: old code did not account for the fact that new object types
            // like function contained dynamically allocated objects that also had to be freed -> mem leak
            // free(unreached)
            free_object(unreached)
        }
    }

    vm.gc_objects.mark = !vm.gc_objects.mark
}
