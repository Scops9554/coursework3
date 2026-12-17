package allocators

import "base:runtime"
import "core:fmt"
import "core:mem"

// A scratch allocator that owns exactly one buffer and hands it out to one
// object at a time. `free_all` makes the buffer available again.
Single_Allocator :: struct {
	backing:      mem.Allocator, // used only to allocate/free the one buffer
	buffer:       []byte,        // nil until the first allocation
	can_allocate: bool,          // true => the next allocation is allowed
}

single_allocator_init :: proc(s: ^Single_Allocator, backing := context.allocator) {
	s^ = {
		backing      = backing,
		can_allocate = true,
	}
}

single_allocator_destroy :: proc(s: ^Single_Allocator) {
	if s.buffer != nil {
		delete(s.buffer, s.backing)
	}
	s^ = {}
}

single_allocator :: proc(s: ^Single_Allocator) -> mem.Allocator {
	return mem.Allocator{
		procedure = single_allocator_proc,
		data      = s,
	}
}

@(private="file")
buffer_fits :: proc(s: ^Single_Allocator, size, alignment: int) -> bool {
	return size <= len(s.buffer) &&
	       uintptr(raw_data(s.buffer)) % uintptr(alignment) == 0
}

// Replaces the buffer with a new one that can hold `size` bytes at `alignment`,
// copying over the first `keep` bytes of the old contents. The new memory is
// NOT zeroed; callers do that themselves where required.
@(private="file")
regrow :: proc(s: ^Single_Allocator, size, alignment, keep: int, loc: runtime.Source_Code_Location) -> mem.Allocator_Error {
	new_buf := mem.alloc_bytes_non_zeroed(size, max(alignment, mem.DEFAULT_ALIGNMENT), s.backing, loc) or_return

	if keep > 0 {
		mem.copy_non_overlapping(raw_data(new_buf), raw_data(s.buffer), keep)
	}
	if s.buffer != nil {
		delete(s.buffer, s.backing, loc)
	}
	s.buffer = new_buf
	return nil
}

single_allocator_proc :: proc(
	allocator_data:  rawptr,
	mode:            mem.Allocator_Mode,
	size, alignment: int,
	old_memory:      rawptr,
	old_size:        int,
	loc := #caller_location,
) -> (
    alloc: []byte, err: mem.Allocator_Error
) {
	s := cast(^Single_Allocator)allocator_data

	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		if !s.can_allocate {
			panic("Single_Allocator: allocation attempted before free_all was called", loc)
		}
		if !buffer_fits(s, size, alignment) {
            regrow(s, size, alignment, 0, loc) or_return
		}
		s.can_allocate = false

		data := s.buffer[:size]
		if mode == .Alloc {
			mem.zero(raw_data(data), len(data))
		}
		return data, nil

	case .Free_All:
		s.can_allocate = true
		return nil, nil

	case .Resize, .Resize_Non_Zeroed:
		// Per the docs, resizing a nil pointer is just an allocation.
		if old_memory == nil {
			alloc_mode := mem.Allocator_Mode.Alloc
			if mode == .Resize_Non_Zeroed {
				alloc_mode = .Alloc_Non_Zeroed
			}
			return single_allocator_proc(allocator_data, alloc_mode, size, alignment, nil, 0, loc)
		}

		// Otherwise it must be the live object, i.e. our buffer.
		if s.can_allocate || old_memory != rawptr(raw_data(s.buffer)) {
			return nil, .Invalid_Pointer
		}

		if !buffer_fits(s, size, alignment) {
            regrow(s, size, alignment, min(old_size, size), loc) or_return
		}

		data := s.buffer[:size]
		if mode == .Resize && size > old_size {
			mem.zero(raw_data(data[old_size:]), size - old_size)
		}
		return data, nil

	case .Query_Features:
		set := cast(^mem.Allocator_Mode_Set)old_memory
		if set != nil {
			set^ = {.Alloc, .Alloc_Non_Zeroed, .Free_All, .Resize, .Resize_Non_Zeroed, .Query_Features}
		}
		return nil, nil
	}

	// .Free, .Query_Info, ...
	return nil, .Mode_Not_Implemented
}

main :: proc() {
	s: Single_Allocator
	single_allocator_init(&s)
	defer single_allocator_destroy(&s)

	alloc := single_allocator(&s)

	// 1. First allocation creates a buffer just big enough.
	a := new([4]int, alloc)
	a^ = {1, 2, 3, 4}
	fmt.println("a:", a^, "buffer len:", len(s.buffer), "can_allocate:", s.can_allocate)

	// 2. free_all makes it available; a smaller object reuses (and zeroes) it.
	mem.free_all(alloc)
	fmt.println("after free_all, can_allocate:", s.can_allocate)
	b := new([2]int, alloc)
	fmt.println("b:", b^, "same buffer:", rawptr(a) == rawptr(b), "buffer len:", len(s.buffer))

	// 3. free_all, then something larger -> buffer is reallocated.
	mem.free_all(alloc)
	c := new([1024]int, alloc)
	fmt.println("c len:", len(c), "buffer len:", len(s.buffer))

	// 4. A dynamic array growing in the live buffer goes through .Resize and
	//    must NOT trip the "free_all first" check.
	mem.free_all(alloc)
	arr := make([dynamic]int, 0, 2, alloc)
	for i in 0 ..< 100 {
		append(&arr, i)
	}
	fmt.println("dynamic array ok:", len(arr), arr[0], arr[99], "buffer len:", len(s.buffer))

	// 5. Allocating again without free_all panics.
	fmt.println("about to allocate without free_all (expect a panic)...")
	_ = new(int, alloc)
	fmt.println("unreachable")
}
