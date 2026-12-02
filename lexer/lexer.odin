package lexer

import "core:os"
import "core:fmt"

Tokeniser :: struct {
	line, start, current: u32,
    source: string,
}

is_at_end :: proc(lexer: ^Tokeniser) -> (at_end: bool) {
    return lexer.current >= u32(len(lexer.source))// - 1
}

make_token :: proc(lexer: ^Tokeniser, type: Token_Type) -> (token: Token) {
    return Token {
        pos = {lexer.source, lexer.line, lexer.start, lexer.current},
        type = type,
    }
}

make_eof :: proc(lexer: ^Tokeniser) -> Token {
    return Token {
        pos = {lexer.source, lexer.line, lexer.current, lexer.current},
        type = .EOF,
    }
}

error_token :: proc(lexer: ^Tokeniser, message: string) -> (token: Token) {
    unimplemented()
    //return make_token(lexer, .Invalid)
}

advance :: proc(lexer: ^Tokeniser) -> (char: byte) {
    char = lexer.source[lexer.current]
    lexer.current += 1
    return char
}

match :: proc(lexer: ^Tokeniser, char: byte) -> (matched: bool) {
    if is_at_end(lexer) do return false
    if peek(lexer) != char do return false
    lexer.current += 1
    return true
}

peek :: proc(lexer: ^Tokeniser) -> (char: byte) {
    return lexer.source[lexer.current]
}

peek2 :: proc(lexer: ^Tokeniser) -> (char: byte) {
    return lexer.source[lexer.current + 1]
}


is_digit :: proc(num: byte) -> bool {
    return num >= '0' && num <= '9'
}

is_alpha :: proc(char: byte) -> bool {
    return char >= '0' && char <= '9' ||
           char >= 'a' && char <= 'z' ||
           char >= 'A' && char <= 'Z' ||
           char == '_'
}

resolve_lexeme :: #force_inline proc(lexer: ^Tokeniser, type: Token_Type, s1, s2: string) -> Token {
    return make_token(lexer, s1 == s2 ? type : .Identifier)
}

resolve_char :: #force_inline proc(lexer: ^Tokeniser,c: u8, t1, t2: Token_Type) -> Token {
    return make_token(lexer, match(lexer, c) ? t1 : t2)
}

check_lexeme :: proc(lexer: ^Tokeniser, lexeme: string) -> Token {
    switch lexeme[0] {
    case 'a': return resolve_lexeme(lexer, .And,   lexeme[1:], "nd")
    case 'c': return resolve_lexeme(lexer, .Case,  lexeme[1:], "ase")
    case 'd': return resolve_lexeme(lexer, .Do,    lexeme[1:], "o")
    case 'e':
        switch lexeme[1] {
        case 'n': return resolve_lexeme(lexer, .End, lexeme[2:], "d")
        case 'l':
            if len(lexeme) == 2 do return make_token(lexer, .Identifier)
            switch lexeme[2] {
            case 'i': return resolve_lexeme(lexer, .Elif, lexeme[3:], "f")
            // bug squashed: put ELIF instead of ELSE -> parse error
            case 's': return resolve_lexeme(lexer, .Else, lexeme[3:], "e")
            }
        }
    case 'f':
        switch lexeme[1] {
        case 'a': return resolve_lexeme(lexer, .False, lexeme[2:], "lse")
        case 'o': return resolve_lexeme(lexer, .For,   lexeme[2:], "r")
        }
    case 'i': return resolve_lexeme(lexer, .If,     lexeme[1:], "f")
    case 'l': return resolve_lexeme(lexer, .Let,    lexeme[1:], "et")
    case 'n': return resolve_lexeme(lexer, .Nil,    lexeme[1:], "il")
    case 'o': return resolve_lexeme(lexer, .Or,     lexeme[1:], "r")
    case 'p': return resolve_lexeme(lexer, .Proc,   lexeme[1:], "roc")
    case 'r': return resolve_lexeme(lexer, .Return, lexeme[1:], "eturn")
    case 's':
        switch lexeme[1] {
        case 't': return resolve_lexeme(lexer, .Struct, lexeme[2:], "ruct")
        case 'w': return resolve_lexeme(lexer, .Switch, lexeme[2:], "itch")
        }
    case 't':
        switch lexeme[1] {
        case 'h': return resolve_lexeme(lexer, .Then, lexeme[2:], "en")
        case 'r': return resolve_lexeme(lexer, .True, lexeme[2:], "ue")
        }
    case 'u': return resolve_lexeme(lexer, .Use, lexeme[1:], "se")
    case 'w': return resolve_lexeme(lexer, .While,  lexeme[1:], "hile")
    }

    return make_token(lexer, .Identifier)
}

scan_token :: proc(lexer: ^Tokeniser) -> (token: Token) {
    loop: for {
        if is_at_end(lexer) {
            return make_eof(lexer)
        }
        switch peek(lexer) {
        case '\n':
            lexer.line += 1
            lexer.current += 1
        case ' ', '\r', '\t':
            lexer.current += 1
        case '/':
            if peek2(lexer) != '/' do break loop
            for !is_at_end(lexer) &&
                peek(lexer) != '\n' {
                lexer.current += 1
            }
        case: break loop
        }
    }

    lexer.start = lexer.current
    c := advance(lexer)

    switch c {
    case '(': return make_token(lexer, .Left_Brack)
    case ')': return make_token(lexer, .Right_Brack)
    case '{': return make_token(lexer, .Left_Brace)
    case '}': return make_token(lexer, .Right_Brace)
    case '[': return make_token(lexer, .Left_Square)
    case ']': return make_token(lexer, .Right_Square)
    case ';': return make_token(lexer, .Semicolon)
    case ',': return make_token(lexer, .Comma)
    case '.': return make_token(lexer, .Dot)
    case '+': return make_token(lexer, .Plus)
    case '/': return make_token(lexer, .Slash)
    case '*': return make_token(lexer, .Star)
    case '?': return make_token(lexer, .Questionmark)
    case ':': return make_token(lexer, .Colon)

    case '-': return resolve_char(lexer, '>', .Right_Arrow, .Minus)
    case '!': return resolve_char(lexer, '=', .Bang_Equal, .Bang)
    case '=': return resolve_char(lexer, '=', .Equal_Equal, .Equal)
    case '<': return resolve_char(lexer, '=', .Less_Equal, .Less)
    case '>': return resolve_char(lexer, '=', .Greater_Equal, .Greater)

    case '"': // handle string
        for peek(lexer) != '"' && !is_at_end(lexer) {
            if peek(lexer) == '\n' {
                lexer.line += 1
            }
            lexer.current += 1
        }
        if is_at_end(lexer) {
            return error_token(lexer, "Unterminated string.")
        }
        lexer.current += 1
        return make_token(lexer, .String)

    case '0' ..= '9': //handle number
        for is_digit(peek(lexer)) {
            lexer.current += 1
        }
        if !is_at_end(lexer) && match(lexer, '.') {
            for is_digit(peek(lexer)) {
                lexer.current += 1
            }
            return make_token(lexer, .Float)
        }
        return make_token(lexer, .Int)

    case 'a' ..= 'z', 'A' ..= 'Z', '_':
        for !is_at_end(lexer) && is_alpha(peek(lexer)) {
            lexer.current += 1
        }

        lexeme := lexer.source[lexer.start:lexer.current]
        if len(lexeme) == 1 do return make_token(lexer, .Identifier)
        return check_lexeme(lexer, lexeme)
    }

    return error_token(lexer, "Unexpected character.")
}

test :: proc() {
	bytes, err := os.read_entire_file("src/code.phy", context.allocator)
	assert(err == nil, "there was an error openning the file")

	lexer := Tokeniser{source = string(bytes)}

	tok: Token
	for tok.type != .EOF {
		tok = scan_token(&lexer)
		fmt.println(tok, string(bytes)[tok.start:tok.end])
	}
}
