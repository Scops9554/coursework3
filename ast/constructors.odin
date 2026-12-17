
package ast

import "../lexer"

new_procedure_decl :: proc(fn_tok, name: lexer.Token, parameters: [dynamic]lexer.Token, body: ^Block_Stmt) -> ^Procedure_Decl {
    decl := new(Procedure_Decl)
    decl^ = Procedure_Decl{
        {.Procedure_Decl, fn_tok, fn_tok.start, body.end},
        fn_tok, name, parameters, body,
    }
    return decl
}

new_variable_decl :: proc(start, end: u32, let, equal: lexer.Token, name, value: [dynamic]Node) -> ^Variable_Decl {
    decl := new(Variable_Decl)
    decl^ = Variable_Decl{
        {.Variable_Decl, let, start, end},
        let, name, equal, value,
    }
    return decl
}

new_bad_expr :: proc(start, end: lexer.Token) -> ^Bad_Node {
    stmt := new(Bad_Node)
    stmt^ = Bad_Node{
        {.Bad_Expr, start, start.start, end.end},
    }
    return stmt
}

new_bad_stmt :: proc(start, end: lexer.Token) -> ^Bad_Node {
    stmt := new(Bad_Node)
    stmt^ = Bad_Node{
        {.Bad_Stmt, start, start.start, end.end},
    }
    return stmt
}

new_return_stmt :: proc(main_tok: lexer.Token, values: [dynamic]Node) -> ^Return_Stmt {
    stmt := new(Return_Stmt)
    stmt^ = Return_Stmt{
        {.Return_Stmt, main_tok, main_tok.start, values[len(values) - 1].end},
        values[:],
    }
    return stmt
}

new_use_stmt :: proc(use: lexer.Token, name: Maybe(lexer.Token), path: lexer.Token) -> ^Use_Stmt {
    stmt := new(Use_Stmt)
    stmt^ = Use_Stmt {
        {.Use_Stmt, use, use.start, path.end},
        name, path,
    }
    return stmt
}

new_block_stmt :: proc(open, close: lexer.Token, stmts: []Node) -> ^Block_Stmt {
    stmt := new(Block_Stmt)
    stmt^ = Block_Stmt{
        {.Block_Stmt, open, open.start, close.end},
        open, stmts, close,
    }
    return stmt
}

new_while_statement :: proc(while_tok: lexer.Token, condition, do_block: Node) -> ^While_Stmt {
    decl := new(While_Stmt)
    decl^ = While_Stmt{
        {.While_Stmt, while_tok, while_tok.start, do_block.end},
        condition, do_block,
    }
    return decl
}

new_if_statement :: proc(if_tok, else_tok: lexer.Token, condition, truthy, falsey: Node) -> ^If_Stmt {
    decl := new(If_Stmt)
    end := falsey.end if falsey != nil else truthy.end
    decl^ = If_Stmt{
        {.If_Stmt, if_tok, if_tok.start, end},
        if_tok, condition, truthy, else_tok, falsey,
    }
    return decl
}

new_put_statement :: proc(token: lexer.Token, exprs: []Node) -> ^PutStmt {
    node := new(PutStmt)
    node^ = PutStmt{
        {.Put_Stmt, token, token.start, exprs[len(exprs) - 1].end},
        token, exprs,
    }
    return node
}

new_assign_stmt :: proc(equal: lexer.Token, name, value: [dynamic]Node) -> ^AssignStmt {
    stmt := new(AssignStmt)
    start := name[0].start
    end := value[len(value) - 1].end
    stmt^ = AssignStmt{
        {.Assign_Stmt, equal, start, end},
        name, equal, value,
    }
    return stmt
}

new_expr_stmt :: proc(expr: Node) -> ^ExprStmt {
    stmt := new(ExprStmt)
    stmt^ = ExprStmt{
        {.Expr_Stmt, expr.main_token, expr.start, expr.end},
        expr,
    }
    return stmt
}

new_ternary_expr :: proc(
    condition: Node, left_op: lexer.Token, truthy: Node, right_op: lexer.Token, falsey: Node
) -> ^TernaryExpr {
    expr := new(TernaryExpr)
    expr^ = TernaryExpr{
        {.Ternary_Expr, left_op, condition.start, falsey.end},
        condition, left_op, truthy, right_op, falsey,
    }
    return expr
}

new_binary_expr :: proc(lhs: Node, operator: lexer.Token, rhs: Node) -> ^Binary_Expr {
    expr := new(Binary_Expr)
    expr^ = Binary_Expr{
        {.Binary_Expr, operator, lhs.start, rhs.end},
        lhs, operator, rhs,
    }
    return expr
}

new_unary_expr :: proc(operator: lexer.Token, operand: Node) -> ^UnaryExpr {
    expr := new(UnaryExpr)
    expr^ = UnaryExpr{
        {.Unary_Expr, operator, operator.start, operand.end},
        operator, operand,
    }
    return expr
}

new_call_expr :: proc(callee: Node, open: lexer.Token, args: []Node, close: lexer.Token) -> ^Call_Expr {
    expr := new(Call_Expr)
    expr^ = Call_Expr{
        {.Call_Expr, open, callee.start, close.end},
        callee, open, args, close,
    }
    return expr
}

new_selector_expr :: proc(lhs: Node, dot: lexer.Token, field: ^Identifier) -> ^Selector_Expr {
    expr := new(Selector_Expr)
    expr^ = Selector_Expr {
        {.Selector_Expr, dot, lhs.start, field.end},
        lhs, dot, field,
    }
    return expr
}

new_index_expr :: proc(open, close: lexer.Token, expr, index: Node) -> ^Index_Expr {
    index_expr := new(Index_Expr)
    index_expr^ = Index_Expr {
        {.Index_Expr, open, open.start, close.end},
        open, close, expr, index,
    }
    return index_expr
}

new_slice_expr :: proc(indicies: [2]Node, colon: lexer.Token) -> ^Slice_Expr {
    start := indicies[0].start if indicies[0]!= nil else colon.start
    end := indicies[1].end if indicies[1] != nil else colon.end
    slice_expr := new(Slice_Expr)
    slice_expr^ = Slice_Expr{{.Slice_Expr, colon, start, end}, indicies[0], indicies[1]}
    return slice_expr
}

new_postfix_expr :: proc(operand: Node, operator: lexer.Token) -> ^PostfixExpr {
    expr := new(PostfixExpr)
    expr^ = PostfixExpr{
        {.Postfix_Expr, operator, operand.start, operator.end},
        operand, operator,
    }
    return expr
}

new_list_literal :: proc(open, close: lexer.Token, items: [dynamic]Node) -> ^List_Literal {
    node := new(List_Literal)
    node^ = List_Literal {{.List_Literal, open, open.start, close.end}, items}
    return node
}

new_dictionary_literal :: proc(open, close: lexer.Token, kvs: [dynamic]KV_Pair) -> ^Dictionary_Literal {
    node := new(Dictionary_Literal)
    node^ = Dictionary_Literal {{.Dictionary_Literal, open, open.start, close.end}, kvs}
    return node
}

new_literal_expr :: proc(token: lexer.Token) -> ^Primary_Literal {
    expr := new(Primary_Literal)
    expr^ = Primary_Literal{{.Literal_Expr, token, token.start, token.end}}
    return expr
}

new_identifier :: proc(name: lexer.Token) -> ^Identifier {
    expr := new(Identifier)
    expr^ = Identifier{
        {.Identifier, name, name.start, name.end},
        name,
    }
    return expr
}
