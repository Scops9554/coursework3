package type

import "core:mem"

Native_Function_Proc :: #type proc(args: []Value) -> ([]Value, Maybe(string))

Native_Function :: struct {
    using obj: Obj,
    name:      ^String,
    function:  Native_Function_Proc,
}

Function :: struct {
    using header: Obj,
    chunk:        Chunk,
    arity:   int,
    name:         ^String,
}

OpCode :: enum u8 {
    Constant,
    Constant_16,
    Pop,
    Set_Top,
    Set_Top_16,
    Get_Local,
    Get_Local_16,
    Get_Global,
    Get_Global_16,
    Set_Local,
    Set_Local_16,
    Set_Global,
    Set_Global_16,
    Equal,
    Greater,
    Greater_Equal,
    Less,
    Less_Equal,
    Not,
    Not_Equal,
    Negate,
    Add,
    Subtract,
    Multiply,
    Divide,
    Get_Field,
    Set_Field,
    Init_Dict,
    Init_Dict_16,
    Init_List,
    Init_List_16,
    Jump,
    Jump_If_False,
    And,
    Or,
    Loop,
    Pre_Call,
    Call,
    Index,
    Return,
    Return_16,
}

Chunk :: struct {
    code:      [dynamic]u8, // the instructions
    lines:     [dynamic]int, // the line number of instructions to report errors
    constants: [dynamic]Value, // the constant values
}

make_chunk :: proc(allocator: mem.Allocator) -> (chunk: Chunk) {
    return Chunk {
        code = make([dynamic]u8, 0, 8, allocator),
        lines = make([dynamic]int, 0, 8, allocator),
        constants = make([dynamic]Value, 0, 8, allocator),
    }
}

delete_chunk :: proc(chunk: ^Chunk) {
    delete(chunk.code)
    delete(chunk.lines)
    delete(chunk.constants)
}

write_chunk :: proc(chunk: ^Chunk, value: u8, line: int) {
    append(&chunk.code, value)

    if len(chunk.lines) > 0 && line == chunk.lines[len(chunk.lines) - 1] || line == -1 {
        chunk.lines[len(chunk.lines) - 2] += 1
    } else {
        append(&chunk.lines, 1, line)
    }
}

get_line :: proc(chunk: Chunk, idx: int) -> (line_num: int, is_first: bool) {
    assert(len(chunk.code) > 0)
    assert(idx >= 0)

    line_idx := 0
    num := chunk.lines[0]
    for num < idx + 1 {
        line_idx += 2
        num += chunk.lines[line_idx]
    }

    return chunk.lines[line_idx + 1], num - chunk.lines[line_idx] == idx
}

add_constant :: proc(chunk: ^Chunk, value: Value) -> (idx: int) {
    append(&chunk.constants, value)
    return len(chunk.constants) - 1
}
