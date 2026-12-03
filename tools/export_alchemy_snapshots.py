"""Export explicitly supplied AlchemyAdvisor SavedVariables to CSV.

This module intentionally parses a small Lua literal subset itself.  It never
loads or executes the supplied file.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Token:
    kind: str
    value: object


class Lexer:
    def __init__(self, text: str) -> None:
        self.text = text
        self.index = 0

    def tokens(self) -> list[Token]:
        tokens: list[Token] = []
        while self.index < len(self.text):
            char = self.text[self.index]
            if char.isspace():
                self.index += 1
            elif char.isalpha() or char == "_":
                tokens.append(self._identifier())
            elif char.isdigit():
                tokens.append(self._number())
            elif char in ('"', "'"):
                tokens.append(self._string())
            else:
                punctuation = {
                    "{": "LBRACE",
                    "}": "RBRACE",
                    "[": "LBRACKET",
                    "]": "RBRACKET",
                    "=": "EQUALS",
                    ",": "COMMA",
                }.get(char)
                if punctuation is None:
                    raise ValueError(f"unsupported Lua token at character {self.index}")
                tokens.append(Token(punctuation, char))
                self.index += 1
        tokens.append(Token("EOF", None))
        return tokens

    def _identifier(self) -> Token:
        start = self.index
        self.index += 1
        while self.index < len(self.text) and (
            self.text[self.index].isalnum() or self.text[self.index] == "_"
        ):
            self.index += 1
        return Token("IDENT", self.text[start : self.index])

    def _number(self) -> Token:
        start = self.index
        self.index += 1
        while self.index < len(self.text) and self.text[self.index].isdigit():
            self.index += 1
        return Token("NUMBER", int(self.text[start : self.index]))

    def _string(self) -> Token:
        quote = self.text[self.index]
        self.index += 1
        characters: list[str] = []
        escapes = {"n": "\n", "r": "\r", "t": "\t", "\\": "\\", '"': '"', "'": "'"}
        while self.index < len(self.text):
            char = self.text[self.index]
            self.index += 1
            if char == quote:
                return Token("STRING", "".join(characters))
            if char == "\\":
                if self.index >= len(self.text):
                    break
                escaped = self.text[self.index]
                self.index += 1
                if escaped not in escapes:
                    raise ValueError("unsupported Lua string escape")
                characters.append(escapes[escaped])
            else:
                characters.append(char)
        raise ValueError("unterminated Lua string")


class LiteralParser:
    def __init__(self, tokens: list[Token]) -> None:
        self.tokens = tokens
        self.index = 0

    def expect(self, kind: str) -> Token:
        token = self.tokens[self.index]
        if token.kind != kind:
            raise ValueError(f"expected {kind}, found {token.kind}")
        self.index += 1
        return token

    def parse_value(self) -> object:
        token = self.tokens[self.index]
        if token.kind in {"NUMBER", "STRING"}:
            self.index += 1
            return token.value
        if token.kind == "LBRACE":
            return self.parse_table()
        if token.kind == "IDENT":
            self.index += 1
            if token.value == "true":
                return True
            if token.value == "false":
                return False
            if token.value == "nil":
                return None
        raise ValueError(f"unsupported Lua value {token.value!r}")

    def parse_table(self) -> dict[object, object]:
        self.expect("LBRACE")
        result: dict[object, object] = {}
        while self.tokens[self.index].kind != "RBRACE":
            token = self.tokens[self.index]
            if token.kind == "IDENT":
                key = self.expect("IDENT").value
            elif token.kind == "LBRACKET":
                self.expect("LBRACKET")
                key = self.parse_value()
                if not isinstance(key, (int, str)) or isinstance(key, bool):
                    raise ValueError("Lua table key must be an integer or string")
                self.expect("RBRACKET")
            else:
                raise ValueError("Lua table fields must use explicit keys")
            self.expect("EQUALS")
            if key in result:
                raise ValueError(f"duplicate Lua table key {key!r}")
            result[key] = self.parse_value()
            if self.tokens[self.index].kind == "COMMA":
                self.expect("COMMA")
            elif self.tokens[self.index].kind != "RBRACE":
                raise ValueError("expected comma or closing Lua table brace")
        self.expect("RBRACE")
        return result


def parse_saved_variables(text: str) -> dict[object, object]:
    """Parse one literal AlchemyAdvisorDB assignment without evaluating it."""
    parser = LiteralParser(Lexer(text).tokens())
    if parser.expect("IDENT").value != "AlchemyAdvisorDB":
        raise ValueError("expected AlchemyAdvisorDB assignment")
    parser.expect("EQUALS")
    value = parser.parse_value()
    parser.expect("EOF")
    if not isinstance(value, dict):
        raise ValueError("AlchemyAdvisorDB must be a table")
    return value
