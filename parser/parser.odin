package parser

import "../ast"
import "../lexer"
import "../error"

import "core:fmt"
import "core:mem"
import vmem "core:mem/virtual"

Cursor :: struct {
    current_token: lexer.Token,
    peek_token:    lexer.Token,
}

Parser :: struct {
    using cursor: Cursor,
    lexer:        lexer.Tokeniser,
    error_count:  u32,
    scratch:      [dynamic; 256]ast.Node,
    arena:        vmem.Arena,
    allocator:    mem.Allocator,
    ctx_alloc:    mem.Allocator,
}

parser_init :: proc(pctx: ^Parser, source: string, ctx_alloc: mem.Allocator) -> mem.Allocator_Error {
    pctx.ctx_alloc = ctx_alloc
    pctx.lexer.source = source
    pctx.lexer.line = 1
    vmem.arena_init_growing(&pctx.arena) or_return
    pctx.allocator = vmem.arena_allocator(&pctx.arena)
    return nil
}

parser_deinit :: proc(pctx: ^Parser) {
    vmem.arena_destroy(&pctx.arena)
}

parse :: proc(pctx: ^Parser) -> [dynamic]ast.Node {
    advance(pctx)
    nodes := make([dynamic]ast.Node, pctx.allocator)

    for !match(pctx, {.EOF}) {
        root := declaration(pctx)
        if root != nil do append(&nodes, root)
    }
    return nodes
}

declaration :: proc(p: ^Parser) -> ast.Node {
    #partial switch p.peek_token.type {
        case .Let:  return var_declaration(p)
        case .Proc: return proc_declaration(p)
        case .Type: return type_declaration(p)
    }

    return statement(p)
}

param_list :: proc(p: ^Parser) -> [dynamic]lexer.Token {
    open, okp := expect(p, .Open_Brack, "'('")
    if !okp do advance_to_next(p, {.Open_Brack})

    parameters := make([dynamic]lexer.Token)
    for !check(p, {.Close_Brack}) {
        param, ok := expect(p, .Identifier, "an identifier")
        if !ok do for {
            if match(p, {.Comma}) do break
        }
        append(&parameters, param)
        if !match(p, {.Comma}) do break
    }

    expect(p, .Close_Brack, "')'")
    return parameters
}

proc_declaration :: proc(p: ^Parser) -> ^ast.Procedure_Decl {
    fn_tok := eat_token(p)

    name, okn := expect(p, .Identifier, "an identifier")
    if !okn do advance_to_next(p, {.Open_Brack})

    parameters := param_list(p)
    body := block_statement(p, {})

    return ast.new_procedure_decl(fn_tok, name, parameters, body)
}

var_declaration :: proc(p: ^Parser) -> ast.Node {
    let := eat_token(p)

    token := p.peek_token
    names := expression_list(p)

    if !check(p, {.Equal}) {
        expect_semicolon(p)
        return ast.new_variable_decl(let.start, p.current_token.end, let, {}, names, nil)
    }

    equal := eat_token(p)
    values := expression_list(p)
    expect_semicolon(p)

    return ast.new_variable_decl(let.start, p.current_token.end, let, equal, names, values)
}

type_declaration :: proc(p: ^Parser) -> ^ast.Type_Declaration {
    type := eat_token(p)
    name, ok := expect(p, .Identifier, "an identifier")
    params := param_list(p)
    fields := make([dynamic]ast.Node, p.allocator)
    for !check(p, {.End, .EOF}) {

    }
    return nil
}

statement :: proc(p: ^Parser) -> ast.Node {
    #partial switch p.peek_token.type {
    case .Int, .Float,
        .String,
        .True, .False,
        .Identifier,
        .Open_Brace,
        .Open_Brack:
        return simple_statement(p)
    }

    #partial switch eat_token(p).type {
    case .If:     return if_statement(p)
    case .Do:     return block_statement(p, {})
    case .Return: return return_statement(p)
    case .Use:    return use_statement(p)
    case .While:  return while_statement(p)
    }

    return recover_stmt(p, synchronise_stmt)
}

return_statement :: proc(p: ^Parser) -> ast.Node {
    main_tok := p.current_token
    values := expression_list(p)
    expect_semicolon(p)
    return ast.new_return_stmt(main_tok, values)
}

use_statement :: proc(p: ^Parser) -> ast.Node {
    use := p.current_token

    name: Maybe(lexer.Token)
    if match(p, {.Identifier}) {
        name = p.current_token
    }

    path, ok := expect(p, .String, "package path")
    if !ok do return recover_stmt(p, synchronise_stmt)
    return ast.new_use_stmt(use, name, path)
}

while_statement :: proc(p: ^Parser) -> ast.Node {
    while_tok := p.current_token
    condition := expression(p, .Ternary)

    do_block: ast.Node
    if _, ok := expect(p, .Do, "'do'"); ok {
        do_block = block_statement(p, {})
    } else {
        do_block = recover_stmt(p, synchronise_stmt)
    }

    return ast.new_while_statement(while_tok, condition, do_block)
}

for_statement :: proc(p: ^Parser) -> ast.Node {
    unimplemented()
}

if_statement :: proc(p: ^Parser) -> ast.Node {
    if_tok := p.current_token

    condition := expression(p, .Ternary)
    expect(p, .Then, "'then'")

    then_block: ast.Node
    if p.current_token.type == .Then {
        then_block = block_statement(p, {.Elif, .Else})
    } else {
        then_block = recover_stmt(p, synchronise_stmt)
    }

    else_tok := p.current_token
    if else_tok.type == .End {
        return ast.new_if_statement(if_tok, {}, condition, then_block, nil)
    }

    else_block: ast.Node
    #partial switch p.current_token.type {
    case .Elif:
        else_block = if_statement(p)
    case .Else:
        else_block = statement(p)
        expect(p, .End, "'end'")
    }

    return ast.new_if_statement(if_tok, else_tok, condition, then_block, else_block)
}

block_statement :: proc(p: ^Parser, delimiters: bit_set[lexer.Token_Type]) -> ^ast.Block_Stmt {
    open := p.current_token

    // bug squashed: set initial length to 10 -> nil values at start of array caused compiler to crash
    statements := make([dynamic]ast.Node)
    for !check(p, delimiters | {.End, .EOF}) {
        append(&statements, declaration(p))
    }

    if !match(p, delimiters | {.End}) {
        error_at_current(p, "Expect 'end', got 'EOF'.")
    }
    return ast.new_block_stmt(open, p.current_token, statements[:])
}

simple_statement :: proc(p: ^Parser) -> ast.Node {
    token := p.current_token
    lhs := expression_list(p)

    if check(p, {.Equal}) {
        equal := p.peek_token
        advance(p)
        rhs := expression_list(p)
        expect_semicolon(p)
        return ast.new_assign_stmt(equal, lhs, rhs)
    }

    if len(lhs) > 1 {
        parser_error(p, token.line, token.start, p.current_token.end,
            "Epected 1 expression, got %i.", len(lhs)
        )
        expect_semicolon(p)
        return ast.new_bad_stmt(token, p.current_token)
    }

    expect_semicolon(p)
    return ast.new_expr_stmt(lhs[0])
}

expression_list :: proc(p: ^Parser) -> [dynamic]ast.Node {
    list := make([dynamic]ast.Node, 0, 1)
    for {
        append(&list, expression(p, .None))
        if !check(p, {.Comma}) || check(p, {.EOF}) {
            break
        }
        advance(p)
    }
    return list
}

expression :: proc(p: ^Parser, prec: Precedence) -> ast.Node {
    prefix := parse_rules[p.peek_token.type].prefix
    if prefix == nil {
        error_at_current(p, "Expected the start of an expression, got '%s'.", lexer.lexeme(p.peek_token))
        return recover_expr(p)
    }

    advance(p)
    node := prefix(p)

    for {
        rule := parse_rules[p.peek_token.type]
        if prec > rule.precedence || rule.precedence == .None {
            return node
        }

        advance(p)
        node = rule.infix(p, node)
    }
}

Precedence :: enum u8 {
    None,
    Or_Expression,
    Ternary,
    Range,
    Logical_Or,
    Logical_And,
    Equality,
    Comparison,
    Term,   // Add
    Factor, // Multiply
    Unary,
    PostFix,
    Call,
    Selector,
    Get_Index,
    Get_Slice,
    Primary,
}

ParseRule :: struct {
    prefix: #type proc(^Parser) -> ast.Node,
    infix:  #type proc(^Parser, ast.Node) -> ast.Node,
    precedence: Precedence,
}

@(rodata)
parse_rules := [lexer.Token_Type]ParseRule {
    .Invalid        = {nil,      nil,      .None},
    .EOF            = {nil,      nil,      .None},
    .Open_Brack     = {grouping, call,     .Call},
    .Close_Brack    = {nil,      nil,      .None},
    .Open_Brace     = {dict_lit, nil,      .None},
    .Close_Brace    = {nil,      nil,      .None},
    .Open_Square    = {list_lit, index,    .Get_Index},
    .Close_Square   = {nil,      nil,      .None},
    .Comma          = {nil,      nil,      .None},
    .Dot            = {nil,      selector, .Selector},
    .Plus           = {nil,      binary,   .Term},
    .Semicolon      = {nil,      nil,      .None},
    .Slash          = {nil,      binary,   .Factor},
    .Star           = {nil,      binary,   .Factor},
    .Questionmark   = {nil,      ternary,  .Ternary},
    .Bang           = {unary,    nil,      .None},
    .Bang_Equal     = {nil,      binary,   .Equality},
    .Colon          = {nil,      nil,      .None},
    .Equal          = {nil,      nil,      .None},
    .Equal_Equal    = {nil,      binary,   .Equality},
    .Greater        = {nil,      binary,   .Comparison},
    .Greater_Equal  = {nil,      binary,   .Comparison},
    .Less           = {nil,      binary,   .Comparison},
    .Less_Equal     = {nil,      binary,   .Comparison},
    .Minus          = {unary,    binary,   .Term},
    .Right_Arrow    = {nil,      nil,      .None},
    .Identifier     = {ident,    nil,      .None},
    .Float          = {primary,  nil,      .None},
    .Int            = {primary,  nil,      .None},
    .True           = {primary,  nil,      .None},
    .False          = {primary,  nil,      .None},
    .String         = {primary,  nil,      .None},
    .Nil            = {primary,  nil,      .None},
    .And            = {nil,      binary,   .Logical_And},
    .Or             = {nil,      binary,   .Logical_Or},
    /* statements to which this table does not apply */
    .Case..=.Then    = {nil,      nil,      .None},
}

ternary :: proc(p: ^Parser, condition: ast.Node) -> ast.Node {
    left_op := p.current_token
    truthy := expression(p, .Range)
    if !match(p, {.Colon}) do return recover_expr(p)
    right_op := p.current_token

    falsey := expression(p, .Ternary)
    return ast.new_ternary_expr(condition, left_op, truthy, right_op, falsey)
}

logical :: proc(p: ^Parser, lhs: ast.Node) -> ast.Node {
    return nil
}

binary :: proc(p: ^Parser, lhs: ast.Node) -> ast.Node {
    operator := p.current_token
    rule := parse_rules[operator.type]
    rhs := expression(p, rule.precedence + Precedence(1))
    return ast.new_binary_expr(lhs, operator, rhs)
}

unary :: proc(p: ^Parser) -> ast.Node {
    operator := p.current_token
    rhs := expression(p, .Unary)
    return ast.new_unary_expr(operator, rhs)
}

call :: proc(p: ^Parser, callee: ast.Node) -> ast.Node {
    open := p.current_token
    for {
        if len(p.scratch) > 255 {
            error_at_current(p, "Call cannot exceed 255 arguments.")
            return recover_expr(p)
        }

        if p.peek_token.type == .Close_Brack do break
        append(&p.scratch, expression(p, .None))
        match(p, {.Comma}) or_break
    }

    _, ok := expect(p, .Close_Brack, "')'")
    if !ok do return recover_expr(p)

    args := make([]ast.Node, len(p.scratch))
    copy(args, p.scratch[:])
    clear(&p.scratch)

    close := p.current_token
    return ast.new_call_expr(callee, open, args, close)
}

index :: proc(p: ^Parser, expr: ast.Node) -> ast.Node {
    open := p.current_token

    indicies := [2]ast.Node{}
    colon := lexer.Token{}
    is_slice_expr := false

    #partial switch p.peek_token.type {
    case .Close_Square:
        error_at_current(p, "Expected an operand, got %s", p.peek_token.type)
        indicies[0] = ast.new_bad_expr(open, p.current_token)
    case .Colon:
        // nothing
    case:
        indicies[0] = expression(p, .None)
    }

    if check(p, {.Colon}) {
        colon = eat_token(p)
        is_slice_expr = true
        if !check(p, {.Close_Square, .EOF}) {
            indicies[1] = expression(p, .None)
        }
    }

    close, ok := expect(p, .Close_Square, "']'")
    if !ok do synchronise_expr(p)

    idx: ast.Node = ast.new_slice_expr(indicies, colon) if is_slice_expr else indicies[0]
    return ast.new_index_expr(open, close, expr, idx)
}

selector :: proc(p: ^Parser, value: ast.Node) -> ast.Node {
    dot := p.current_token
    if value.type == .Literal_Expr ||
        !check(p, .Identifier, "Invalid field selection.") {
        return recover_expr(p)
    }
    field := expression(p, .Primary + Precedence(1))
    assert(field.type == .Identifier)
    return ast.new_selector_expr(value, dot, cast(^ast.Identifier)field)
}

grouping :: proc(p: ^Parser) -> ast.Node {
    node := expression(p, .None + Precedence(1))
    if !match(p, {.Close_Brack}) do synchronise_expr(p)
    return node
}

ident :: proc(p: ^Parser) -> ast.Node {
    return ast.new_identifier(p.current_token)
}

dict_lit :: proc(p: ^Parser) -> ast.Node {
    kvs := make([dynamic]ast.KV_Pair, context.allocator)
    open := p.current_token
    for !match(p, {.Close_Brace, .EOF}) {
        key := expression(p, .None)
        colon, ok := expect(p, .Colon, "':'")
        if !ok {
            start := p.peek_token
            advance_to_next(p, {.Comma, .Close_Brace})
            append(&kvs, {key, ast.new_bad_expr(start, p.current_token), colon})
            continue
        }
        value := expression(p, .None)
        append(&kvs, {key, value, colon})
        if !match(p, {.Comma}) do break
    }
    close, ok := expect(p, .Close_Brace, "}")
    return ast.new_dictionary_literal(open, close, kvs)
}

list_lit :: proc(p: ^Parser) -> ast.Node {
    elements := make([dynamic]ast.Node, context.allocator)
    open := p.current_token
    for !match(p, {.Close_Square, .EOF}) {
        append(&elements, expression(p, .None))
        if !match(p, {.Comma}) do break
    }
    close, ok := expect(p, .Close_Square, "']'")
    return ast.new_list_literal(open, close, elements)
}

primary :: proc(p: ^Parser) -> ast.Node {
    return ast.new_literal_expr(p.current_token)
}

parser_error :: proc(p: ^Parser, line, start, end: u32, message: string, args: ..any) {
	p.error_count += 1
    error.report(p.lexer.source, line, start, end, message, ..args, type = "Syntax error")
}

error_at_previous :: proc(p: ^Parser, message: string, args: ..any) {
    parser_error(p, p.current_token.line, p.current_token.start, p.current_token.end, message, ..args)
}

error_at_current :: proc(p: ^Parser, message: string, args: ..any) {
    parser_error(p, p.peek_token.line, p.peek_token.start, p.peek_token.end, message, ..args)
}

recover_expr :: proc(p: ^Parser) -> ast.Node {
    start := p.peek_token
    synchronise_expr(p)
    return ast.new_bad_expr(start, p.current_token)
}

synchronise_expr :: proc(p: ^Parser) {
    advance_to_next(p, {
        .Open_Brack, .Close_Brack,
        .Open_Brace, .Close_Brace,
        .Equal, .Semicolon,
        .Do, .Then, .End,
        .For,.While, .If, .Return,
        .Proc, .Let,
    })
    if p.peek_token.type == .Semicolon ||
        p.peek_token.type == .End {
        advance(p)
    }
}

recover_stmt :: proc(p: ^Parser, call_back: proc(p: ^Parser)) -> ^ast.Bad_Node {
    start := p.peek_token
    call_back(p)
    return ast.new_bad_stmt(start, p.current_token)
}

synchronise_stmt :: proc(p: ^Parser) {
    advance_to_next(p, {.Semicolon, .End, .Proc, .For, .Let, .If, .While, .Return})
    if p.peek_token.type == .Semicolon ||
        p.peek_token.type == .End {
        advance(p)
    }
}

advance :: proc(p: ^Parser) {
    p.cursor.current_token = p.peek_token
    for {
        p.cursor.peek_token = lexer.scan_token(&p.lexer)
        tok := p.peek_token
        if tok.type == .Invalid {
            parser_error(p, tok.line, tok.start, tok.end, "Invalid token %s.", lexer.lexeme(tok))
        } else do break
    }
}

advance_to_next :: proc(p: ^Parser, set: bit_set[lexer.Token_Type]) {
    for {
        if eat_token(p).type in (set | {.EOF}) do break
    }
}

match :: proc(p: ^Parser, types: bit_set[lexer.Token_Type]) -> bool {
    if p.peek_token.type in types {
        advance(p)
        return true
    }
    return false
}

//@(disabled=true)
expect_semicolon :: proc(p: ^Parser) {
    // bug squashed: used "}" instead of ";" -> incorrect error message
    expect(p, .Semicolon, "';'")
}

check :: proc {
    _check,
    _check_with_err,
}

_check :: proc(p: ^Parser, types: bit_set[lexer.Token_Type]) -> bool {
    return p.peek_token.type in types
}

_check_with_err :: proc(p: ^Parser, tok_type: lexer.Token_Type, message: string, args: ..any) -> (ok: bool) {
    if !_check(p, {tok_type}) {
        error_at_current(p, message, ..args)
        return false
    }
    return true
}

expect :: proc(p: ^Parser, tok_type: lexer.Token_Type, expected: string) -> (tok: lexer.Token, ok: bool) {
    if match(p, {tok_type}) {
        return p.current_token, true
    }
    error_at_current(p, "Expected %s got %s.", expected, lexer.lexeme(p.peek_token))
    return {}, false
}

eat_token :: proc(p: ^Parser) -> lexer.Token {
    advance(p)
    return p.current_token
}
