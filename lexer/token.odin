package lexer

Token_Type :: enum u32 {
    Invalid,
    EOF,

    // Single-character tokens.
    Left_Brack, Right_Brack,
    Left_Brace, Right_Brace,
    Left_Square, Right_Square,
    Comma, Dot, Plus, Semicolon,
    Slash, Star, Questionmark,

    // One or two character tokens.
    Bang, Bang_Equal,
    Colon, Equal, Equal_Equal,
    Greater, Greater_Equal,
    Less, Less_Equal,
    Minus, Right_Arrow,

    // Literals.
    Identifier, Float,
    Int, True, False,
    String, Nil,

    // Expression keywords.
    And, Or,

    // Statement keywords
    Case, Elif, Else, End, For,
    Proc, Do, If, Let, Switch, Use,
    Type, Return, While, Then,
}

Position :: struct {
    source_file:  string,
    line:         u32,
    start:        u32,
    end:          u32,
}

Token :: struct {
    using pos: Position,
    type:      Token_Type,
}

token_equal :: proc(t1, t2: Token) -> bool {
    return t1.start == t2.start
}

lexeme :: proc(token: Token) -> string {
    return token.source_file[token.start:token.end]
}
