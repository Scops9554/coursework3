package ast

import "../lexer"

Node :: ^Node_Header

Node_Type :: enum u8 {
    Procedure_Decl,
    Variable_Decl,
    Type_Decl,

    Bad_Stmt,
    Use_Stmt,
    Return_Stmt,
    Block_Stmt,
    While_Stmt,
    If_Stmt,
    Put_Stmt,
    Assign_Stmt,
    Expr_Stmt,

    Bad_Expr,
    Ternary_Expr,
    Binary_Expr,
    Unary_Expr,
    Call_Expr,
    Selector_Expr,
    Index_Expr,
    Postfix_Expr,
    Literal_Expr,
    Identifier,

    Dictionary_Literal,
    List_Literal,
}

Node_Header :: struct {
    type:       Node_Type,
    main_token:  lexer.Token,
    start, end: u32,
}

Procedure_Decl :: struct {
    using header: Node_Header,
    fn_tok:       lexer.Token,
    name:         lexer.Token,
    parameters:   [dynamic]lexer.Token,
    body:         ^Block_Stmt,
}

Variable_Decl :: struct {
    using header: Node_Header,
    let:    lexer.Token,
    names:  [dynamic]Node,
    equal:  lexer.Token,
    values: [dynamic]Node,
}

Type_Declaration :: struct {
    using _: Node_Header,
    name:    lexer.Token,
    params:  [dynamic]lexer.Token,
    fields:  [dynamic]Node,
}

Bad_Node :: struct {
    using header: Node_Header,
}

Use_Stmt :: struct {
    using header: Node_Header,
    user_name:    Maybe(lexer.Token),
    path:         lexer.Token,
}

Return_Stmt :: struct {
    using header: Node_Header,
    values:       []Node,
}

Block_Stmt :: struct {
    using header: Node_Header,
    open:         lexer.Token,
    stmts:        []Node,
    close:        lexer.Token,
}

While_Stmt :: struct {
    using header: Node_Header,
    while_tok:    lexer.Token,
    condition:    Node,
    body:         Node,
}

If_Stmt :: struct {
    using header: Node_Header,
    if_tok:       lexer.Token,
    condition:    Node,
    truthy:       Node,
    else_tok:     lexer.Token,
    falsey:       Node,
}

PutStmt :: struct {
    using header: Node_Header,
    token:        lexer.Token,
    exprs:        []Node,
}

AssignStmt :: struct {
    using header: Node_Header,
    names:        [dynamic]Node,
    equal:        lexer.Token,
    values:       [dynamic]Node,
}

ExprStmt :: struct {
    using header: Node_Header,
    expr:         Node,
}

TernaryExpr :: struct {
    using header: Node_Header,
    condition:    Node,
    left_op:      lexer.Token,
    truthy:       Node,
    right_op:     lexer.Token,
    falsey:       Node,
}

Binary_Expr :: struct {
    using header: Node_Header,
    lhs:          Node,
    operator:     lexer.Token,
    rhs:          Node,
}

UnaryExpr :: struct {
    using header: Node_Header,
    operator:     lexer.Token,
    expr:         Node,
}

Call_Expr :: struct {
    using header: Node_Header,
    callee:       Node,
    open:         lexer.Token,
    args:         []Node,
    close:        lexer.Token,
}

Selector_Expr :: struct {
    using header: Node_Header,
    kv_store:     Node,
    dot:          lexer.Token,
    field:        ^Identifier,
}

Index_Expr :: struct {
    using header: Node_Header,
    open, close:  lexer.Token,
    expr, index:  Node,
}

Slice_Expr :: struct {
    using header: Node_Header,
    expr:  Node,
    open:  lexer.Token,
    low:   Node,
    colon: lexer.Token,
    high:  Node,
    close: lexer.Token,

}

PostfixExpr :: struct {
    using header: Node_Header,
    operand:      Node,
    operator:     lexer.Token,
}

List_Literal :: struct {
    using header: Node_Header,
    elements:     [dynamic]Node,
}

KV_Pair :: struct {
    key, value: Node,
    colon:      lexer.Token,
}

Dictionary_Literal :: struct {
    using header: Node_Header,
    kv_pairs:     [dynamic]KV_Pair,
}

Primary_Literal :: struct {
    using header: Node_Header,
}

Identifier :: struct {
    using header: Node_Header,
    name:         lexer.Token,
}

