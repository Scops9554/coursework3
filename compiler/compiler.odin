package compiler

import "../ast"
import "../error"
import "../type"
import "../lexer"

import "core:fmt"
import "core:strconv"
import "core:os"
import "core:mem"

create_string_constant :: proc(c: ^Compile_Context, text: string) -> (^type.String, mem.Allocator_Error) {
    return type.create_string(c.string_interner, text, &c.constants.store)
}

Compile_Context :: struct {
    using compiler:  ^Compiler,
    global_info:     map[string]Global_Info,
    globals:         [dynamic]type.Value,
    source:          string,
    error_count:     int,
    constants:       ^type.Constant_Objects,
    string_interner: ^type.String_Interner
}

compile_context_init :: proc(
    ctx: ^Compile_Context,
    source_code: string,
    interner: ^type.String_Interner,
    constants: ^type.Constant_Objects,
    allocator := context.allocator,
) -> (
    err: mem.Allocator_Error
) {
    ctx.source = source_code
    ctx.string_interner = interner
    ctx.constants = constants

    ctx.globals = make([dynamic]type.Value, allocator) or_return
    ctx.global_info = make(map[string]Global_Info, allocator)

    name := create_string_constant(ctx, "") or_return
    func := type.create_function(name, 0, &ctx.constants.store) or_return
    ctx.compiler = make_compiler(nil, func, 0, allocator)

    return nil
}

compile_context_deinit :: proc(ctx: ^Compile_Context) {
    delete(ctx.global_info)
    delete(ctx.globals)
    delete_compiler(ctx.compiler)
}

Compiler :: struct {
    func:        ^type.Function,
    enclosing:   ^Compiler,
    locals:      [dynamic]Local,
    scope_depth: int,
}

make_compiler :: proc(
    enclosing: ^Compiler,
    func: ^type.Function,
    depth: int,
    allocator := context.allocator,
) -> (compiler: ^Compiler) {
    compiler = new(Compiler, allocator)
    compiler^ = Compiler {
        func = func,
        enclosing = enclosing,
        locals = make([dynamic]Local, allocator),
        scope_depth = depth,
    }
    return compiler
}

delete_compiler :: proc(c: ^Compiler) {
    delete(c.locals)
    free(c)
}

Global_Info :: struct {
    name:        ^type.String,
    index:       int,
    initialised: bool,
}

Local :: struct {
    name:  string,
    depth: int,
}

register_global :: proc(c: ^Compile_Context, name_str: string, name_obj: ^type.String) {
    c.global_info[name_str] = Global_Info{name_obj, len(c.globals), false}
    append(&c.globals, nil)
}

define_global :: proc(c: ^Compile_Context, ident: lexer.Token) {
    name := lexer.lexeme(ident)
    if name in c.global_info {
        error_from_token(c, ident, "Redeclared identifier '%s'.", name)
        return
    }

    obj, err := create_string_constant(c, name)
    if err != nil do panic("Failed to allocate string for identifier name.")
    register_global(c, name, obj)
}

initialise_global :: proc(c: ^Compile_Context, name: string, #any_int line: int) -> bool {
    global, ok := &c.global_info[name]
    if !ok || global.initialised do return false
    global.initialised = true
    emit_opcode_with_index(c, .Set_Global, global.index, line)
    return true
}

check_local_doesnt_shadow :: proc(c: ^Compile_Context, name: lexer.Token) -> bool {
    #reverse for &local, i in c.locals {
        if local.depth != c.scope_depth do break
        if local.name == lexer.lexeme(name) && i != len(c.locals) - 1 {
            error_from_token(c, name, "Redclared identifier '%s'", local.name)
            return false
        }
    }
    return true
}

register_local :: proc(c: ^Compile_Context, name: string) {
    append(&c.locals, Local{name, c.scope_depth})
}

get_index_of_local :: proc(c: ^Compile_Context, name: string) -> (index: int, ok: bool) {
    for i := len(c.locals) - 1; i >= 0; i -= 1 {
        local := c.locals[i]
        if c.locals[i].name == name {
            return i, true
        }
    }
    return -1, false
}

compile :: proc(c: ^Compile_Context, nodes: []ast.Node) -> (ok: bool) {
    // register the names of all global declarations
    for &node in nodes {
        #partial switch node.type {
        case .Variable_Decl:
            n := cast(^ast.Variable_Decl)node
            for &name in n.names {
                #partial switch name.type {
                case .Identifier:
                    val := cast(^ast.Identifier)name
                    define_global(c, val.name)
                }
            }
        case .Procedure_Decl:
            n := cast(^ast.Procedure_Decl)node
            define_global(c, n.name)
        }
    }

    register_local(c, "")

    for &node in nodes {
        if node.type == .Return_Stmt {
            error_from_node(c, node, "Can't have a return statement in the global scope.",)
        }
        compile_stmt(c, node)
    }

    emit_return(c, nodes[len(nodes) - 1].main_token.line + 1)
    return true
}

compile_stmt :: proc(c: ^Compile_Context, root: ast.Node) -> (ok: bool) {
    #partial switch root.type {
    case .Bad_Stmt:
        return false

    case .Procedure_Decl:
        node := cast(^ast.Procedure_Decl)root

        name_obj, err := create_string_constant(c, lexer.lexeme(node.name))
        if err != nil do panic("Failed to allocate string for identifier name.")

        func, e := type.create_function(name_obj, 0, &c.constants.store)
        if e != nil do panic("Failed to allocate function.")

        c.compiler = make_compiler(c.compiler, func, c.scope_depth + 1)

        // add the function to the array of locals to enable recursion
        register_local(c, lexer.lexeme(node.name))

        for param in node.parameters {
            check_local_doesnt_shadow(c, param) or_return
            str_obj, err := create_string_constant(c, lexer.lexeme(param))
            if err != nil do panic("Failed to allocate string for function name.")
            register_local(c, lexer.lexeme(param))
        }

        for stmt in node.body.stmts {
            compile_stmt(c, stmt)
        }

        emit_return(c, node.main_token.line)

        function := c.compiler.func
        prev_compiler := c.compiler
        c.compiler = c.compiler.enclosing
        delete_compiler(prev_compiler)

        if !emit_constant(c, function, node.fn_tok.line) {
            error_from_node(c, node, "Too many constants in the current function.")
            return false
        }

        if c.scope_depth == 0 {
            return initialise_global(c, lexer.lexeme(node.name), node.fn_tok.line)
        }

        check_local_doesnt_shadow(c, node.name) or_return
        register_local(c, lexer.lexeme(node.name))

    case .Variable_Decl:
        node := cast(^ast.Variable_Decl)root

        for &value in node.values {
            compile_expr(c, value)
        }

        #reverse name_loop: for name_node in node.names {
            if name_node.type != .Identifier {
                error_from_node(c, name_node, "Expcted an identifier.")
                return false
            }
            name := (cast(^ast.Identifier)name_node).name

            if c.scope_depth == 0 {
                initialise_global(c, lexer.lexeme(name), node.equal.line)
                continue
            }

            check_local_doesnt_shadow(c, name) or_return
            str_obj, err := create_string_constant(c, lexer.lexeme(name))
            if err != nil do panic("Failed to allocate string for identifier name.")

            if len(c.locals) >= 1024 /* stack frame size */ {
                error_from_node(c, node, "Too many local variables in one function.")
                return false
            }

            register_local(c, lexer.lexeme(name))
        }

    case .Return_Stmt:
        node := cast(^ast.Return_Stmt)root
        for value in node.values {
            compile_expr(c, value)
        }
        emit_return(c, node.main_token.line)

    case .Use_Stmt:
        node := cast(^ast.Use_Stmt)root
        // TODO: implement this
        path, err := create_string_constant(c, lexer.lexeme(node.path))
        // handle the error


    case .While_Stmt:
        node := cast(^ast.While_Stmt)root

        loop_start := len(c.func.chunk.code)
        compile_expr(c, node.condition)
        do_jump := emit_jump(c, .And, -1)
        compile_stmt(c, node.body)

        ok := emit_loop(c, loop_start, -1)
        if !ok {
            error_from_token(c, node.main_token, "While body too large.")
            return false
        }

        patch_jump(c, do_jump)
        // bug squashed: did not pop result of conditional when false -> left on stack & mess w/ locals
        emit_byte(c, .Pop, -1)

    case .If_Stmt:
        node := cast(^ast.If_Stmt)root
        compile_expr(c, node.condition)
        then_jump := emit_jump(c, .Jump_If_False, -1)
        compile_stmt(c, node.truthy)

        if node.falsey == nil {
            patch_jump(c, then_jump)
            return true
        }

        else_jump := emit_jump(c, .Jump, -1)
        ok := patch_jump(c, then_jump)
        if !ok {
            error_from_token(c, node.if_tok, "Body too large.")
            return false
        }

        compile_stmt(c, node.falsey)
        ok = patch_jump(c, else_jump)
        if !ok {
            error_from_token(c, node.else_tok, "body too large.")
            return false
        }

    case .Block_Stmt:
        node := cast(^ast.Block_Stmt)root
        // bug squashed: adding number of parameters (which are already accounted for by the length)
        // lead the stack top to be set incorrectly and the number of locals to be too high
        // stack_top := len(c.locals) + c.func.arity
        stack_top := len(c.locals)
        c.scope_depth += 1

        for &stmt in node.stmts {
            compile_stmt(c, stmt)
        }

        c.scope_depth -= 1
        emit_opcode_with_index(c, .Set_Top, stack_top, -1)
        resize(&c.locals, stack_top)

    case .Assign_Stmt:
        node := cast(^ast.AssignStmt)root
        // TODO: need to create an instruction that ensures that the stack size after an assignment is the same
        // as before it to check whether the assignment was balanced

        for value in node.values {
            compile_expr(c, value)
        }

        #reverse for target in node.names {
            #partial switch target.type {
            case .Identifier:
                ident := cast(^ast.Identifier)target
                if _, ok := emit_identifier(c, ident, .Set); !ok {
                    lexeme := lexer.lexeme(ident.name)
                    error_from_token(c, ident.name, "Assignment to undelcared indentifier '%s'.", lexeme)
                    return false
                }
            case .Selector_Expr:
                selector := cast(^ast.Selector_Expr)target
                compile_expr(c, selector.kv_store)
                // bug squashed: compiled field as an identifier -> undifinded identifier error
                // should have been compiled as string literal
                field, err := create_string_constant(c, lexer.lexeme(selector.field.name))
                if err != nil do panic("Unable to allocate memory for string object.")
                emit_constant(c, field, selector.field.name.line)
                emit_byte(c, .Set_Field, selector.field.name.line)

            case .Index_Expr:
                index := cast(^ast.Index_Expr)target
                compile_expr(c, index.expr)
                compile_expr(c, index.index)
                op: type.OpCode = .Set_Slice if index.index.type == .Slice_Expr else
                                  .Set_Index
                emit_byte(c, op, index.index.main_token.line)

            case:
                error_from_node(c, target, "Invalid assignment target.")
                continue
            }
        }

    case .Put_Stmt:
        unimplemented()

    case .Expr_Stmt:
        node := cast(^ast.ExprStmt)root
        compile_expr(c, node.expr) or_return
        // bug: forgot to remove the + c.func ...
        // emit_opcode_with_index(c, .Set_Top, len(c.locals) + c.func.arity + 1, -1)
        emit_opcode_with_index(c, .Set_Top, len(c.locals), -1)
    }

    return true
}

compile_expr :: proc(c: ^Compile_Context, root: ast.Node) -> (ok: bool) {
    #partial switch root.type {
    case .Bad_Expr:
        node := cast(^ast.Bad_Node)root
        return false

	case .Ternary_Expr:
        node := cast(^ast.TernaryExpr)root
        compile_expr(c, node.condition) or_return

        then_jump := emit_jump(c, .Jump_If_False, node.left_op.line)
        compile_expr(c, node.truthy) or_return

        else_jump := emit_jump(c, .Jump, node.right_op.line)

        ok = patch_jump(c, then_jump)
        if !ok {
            error_from_token(c, node.right_op, "Jump too large.")
            return false
        }

        compile_expr(c, node.falsey) or_return

        ok = patch_jump(c, else_jump)
        if !ok {
            error_from_token(c, node.right_op, "Jump too large.")
            return false
        }

	case .Binary_Expr:
        node := cast(^ast.Binary_Expr)root
        if op := node.operator.type; op == .And || op == .Or {
            opcode: type.OpCode = op == .Or ? .Or : .And

            compile_expr(c, node.lhs) or_return
            or_jump := emit_jump(c, opcode, node.operator.line)
            compile_expr(c, node.rhs) or_return

            ok := patch_jump(c, or_jump);
            if !ok {
                error_from_token(c, node.operator, "Jump too large.")
            }
            return ok
        }

        #partial switch node.operator.type {
        case .And, .Or:
        }

        compile_expr(c, node.lhs) or_return
        compile_expr(c, node.rhs) or_return
        code: type.OpCode
        #partial switch node.operator.type {
            case .Minus:         code = .Subtract
            case .Plus:          code = .Add
            case .Star:          code = .Multiply
            case .Slash:         code = .Divide
            case .Greater:       code = .Greater
            case .Less:          code = .Less
            case .Equal_Equal:   code = .Equal
            case .Bang_Equal:    code = .Not_Equal
            case .Greater_Equal: code = .Greater_Equal
            case .Less_Equal:    code = .Less_Equal
        }
        emit_byte(c, code, node.operator.line)

	case .Unary_Expr:
        node := cast(^ast.UnaryExpr)root
        compile_expr(c, node.expr) or_return
        code: type.OpCode
        #partial switch node.operator.type {
            case .Bang:  emit_byte(c, .Not, node.operator.line)
            case .Minus: emit_byte(c, .Negate, node.operator.line)
        }

	case .Call_Expr:
        node := cast(^ast.Call_Expr)root
        compile_expr(c, node.callee) or_return
        emit_byte(c, .Pre_Call, -1)

        for arg in node.args {
            compile_expr(c, arg) or_return
        }
        emit_byte(c, .Call, node.open.line)

    case .Selector_Expr:
        node := cast(^ast.Selector_Expr)root
        compile_expr(c, node.kv_store) or_return
        name := lexer.lexeme(node.field.name)
        field, err := create_string_constant(c, name)
        if err != nil {
            //error.report(&vm, "Unable to allocate string object '%s'.", name)
            os.exit(1)
        }
        emit_constant(c, field, -1)
        emit_byte(c, .Get_Field, node.dot.line)

    case .Index_Expr:
        node := cast(^ast.Index_Expr)root
        compile_expr(c, node.expr) or_return

        compile_expr(c, node.index) or_return
        if node.index.type == .Slice_Expr {
            emit_byte(c, .Get_Slice, node.index.main_token.line)
        } else {
            emit_byte(c, .Get_Index, node.open.line)
        }

    case .Slice_Expr:
        slice := cast(^ast.Slice_Expr)root
        if low, ok := slice.low.(ast.Node); ok {
            compile_expr(c, low) or_return
        } else {
            emit_constant(c, 0, -1)
        }
        if high, ok := slice.high.(ast.Node); ok {
            compile_expr(c, high) or_return
        } else {
            emit_constant(c, -1, -1)
        }

    case .Postfix_Expr:
        unimplemented()

    case .Dictionary_Literal:
        node := cast(^ast.Dictionary_Literal)root
        for kv in node.kv_pairs {
            compile_expr(c, kv.key) or_return
            compile_expr(c, kv.value) or_return
        }
        emit_opcode_with_index(c, .Init_Dict, len(node.kv_pairs), node.main_token.line)

    case .List_Literal:
        node := cast(^ast.List_Literal)root
        for value in node.elements {
            compile_expr(c, value) or_return
        }
        emit_opcode_with_index(c, .Init_List, len(node.elements), node.main_token.line)

	case .Literal_Expr:
        node := cast(^ast.Primary_Literal)root
        lexeme := lexer.lexeme(node.main_token)

        value: type.Value
        #partial switch node.main_token.type {
            // bug squashed: did not include case for .Nil, visible when printing
            // a variable storing a nil value, outputting 'nil'
            case .Nil:
                value = type.Nil{}
            case .True:
                value = true
            case .False:
                value = false
            case .Float:
                value, _ = strconv.parse_f64(lexeme)
            case .Int:
                value, _ = strconv.parse_i64(lexeme)
            case .String:
                lex := lexeme
                str_obj, err := create_string_constant(c, lex[1:len(lex) - 1])
                /* bug squashed: moved value parsing to parser & AST construct, causing string literals to be freed
                 * as they were not visible to the GC */
                if err != nil do panic("Failed to allocate string literal.")
                value = str_obj
        }

        if !emit_constant(c, value, node.main_token.line) {
            error_from_node(c, node, "Too many constants in %s.",
                c.scope_depth == 0 ? "the global scope" : "one function"
            )
            return false
        }

	case .Identifier:
        node := cast(^ast.Identifier)root
        identifier := lexer.lexeme(node.name)
        if init, ok := emit_identifier(c, node, .Get); !ok {
            error_from_token(c, node.name, "Undefined identifier '%s'.", identifier)
            return false
        } else if !init {
            error_from_token(c, node.name, "variable '%s' read in it's own initialiser.", identifier)
            return false
        }
    }

    return true
}

emit_byte :: proc(c: ^Compile_Context, b: union{u8, type.OpCode}, #any_int line: int) {
    assert(line > 0 || line == -1, "line number of code must be > 0 or -1")
    switch num in b {
    case u8:
        type.write_chunk(&c.func.chunk, num, line)
    case type.OpCode:
        type.write_chunk(&c.func.chunk, u8(num), line)
    }
}

emit_bytes :: proc(c: ^Compile_Context, b1, b2: union{u8, type.OpCode}, #any_int line: int) {
    emit_byte(c, b1, line)
    emit_byte(c, b2, line)
}

emit_jump :: proc(c: ^Compile_Context, instruction: type.OpCode, #any_int line: int) -> (offset: int) {
    emit_byte(c, instruction, line)
    emit_byte(c, 0xff, line)
    emit_byte(c, 0xff, line)
    return len(&c.func.chunk.code) - 2
}

emit_loop :: proc(c: ^Compile_Context, loop_start: int, #any_int line: int) -> (ok: bool) {
    assert(loop_start >= 0, "cant have a negative loop index")
    emit_byte(c, .Loop, line)

    offset := len(c.func.chunk.code) - loop_start + 2
    if offset >= 1024 /* stack frame size */ do return false

    emit_byte(c, u8(offset >> 8), line)
    emit_byte(c, u8(offset & 0xff), line)
    return true
}

emit_return :: proc(c: ^Compile_Context, #any_int line: int) {
    emit_opcode_with_index(c, .Return, len(c.locals), line)
}

emit_constant :: proc(c: ^Compile_Context, value: type.Value, #any_int line: int) -> (ok: bool) {
    idx := type.add_constant(&c.func.chunk, value)
    if idx >= 2 << 16 do return false

    emit_opcode_with_index(c, .Constant, idx, line)
    return true
}

// assumes that the _16 version is the next sequential enum entry
emit_opcode_with_index :: proc(c: ^Compile_Context, op: type.OpCode, index: int, #any_int line: int) {
    assert(index >= 0, "index emited alongside opcode smaller than 0")
    if index <= 255 {
        emit_bytes(c, op, u8(index), line)
    } else {
        emit_byte(c, u8(op) + 1, line)
        emit_bytes(c, u8(index >> 8), u8(index), line)
    }
}

emit_identifier :: proc(c: ^Compile_Context, node: ^ast.Identifier, $op: enum{Get, Set}) -> (init: bool, ok: bool) {
    opcode: type.OpCode
    identifier := lexer.lexeme(node.name)
    if index, is_local := get_index_of_local(c, identifier); is_local {
        opcode = .Get_Local when op == .Get else .Set_Local
        emit_opcode_with_index(c, opcode, index, node.name.line)
        // inderx of -1 used to signal local is uninitialised
        return c.locals[index].depth != -1, true

    } else if global, is_global := c.global_info[identifier]; is_global {
        opcode = .Get_Global when op == .Get else .Set_Global
        emit_opcode_with_index(c, opcode, global.index, node.name.line)
        return global.initialised, true

    } else {
        return false, false
    }
}

patch_jump :: proc(c: ^Compile_Context, offset: int) -> (ok: bool) {
    jump := len(&c.func.chunk.code) - offset - 2
    if jump > 1024 /* stack frame size */ {
        return false
    }
    c.func.chunk.code[offset] = u8(jump >> 8)
    c.func.chunk.code[offset + 1] = u8(jump)
    return true
}

error_from_node :: proc(c: ^Compile_Context, node: ast.Node, message: string, args: ..any) {
    c.error_count += 1
    error.report(c.source, node.main_token.line, node.start, node.end, message, ..args)
}

error_from_token :: proc(c: ^Compile_Context, tok: lexer.Token, message: string, args: ..any) {
    c.error_count += 1
    error.report(c.source, tok.line, tok.start, tok.end, message, ..args)
}

define_builtin_function :: proc(c: ^Compile_Context, name: string, function: type.Native_Function_Proc) -> (ok: bool) {
    if name in c.global_info do panic("two builtins with the same name")

    name_obj, err := type.create_string(c.string_interner, name, &c.constants.store)
    if err != nil do panic("could not allocate string for native function name")

    native, e := type.create_native_function(function, name_obj, &c.constants.store)
    if e != nil do panic("could not allocate native function")

    c.global_info[name] = Global_Info{name_obj, len(c.globals), true}
    append(&c.globals, native)
    return true
}
