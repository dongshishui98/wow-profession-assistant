"""Export explicitly supplied AlchemyAdvisor SavedVariables to CSV.

This module intentionally parses a small Lua literal subset itself.  It never
loads or executes the supplied file.
"""

from __future__ import annotations

from dataclasses import dataclass


TARGETS = {3819: "冬刺草", 250946: "修补药水"}
VALID_STATUSES = {"ok", "empty", "timeout", "auction_house_closed", "api_error"}


@dataclass(frozen=True)
class Snapshot:
    item_id: int
    item_name: str
    collected_at: int
    source: str
    status: str
    unit_price_copper: int | None
    available_quantity: int | None
    error_message: str | None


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


def _positive_integer(value: object, field_name: str) -> int:
    if not isinstance(value, int) or isinstance(value, bool) or value <= 0:
        raise ValueError(f"{field_name} must be a positive integer")
    return value


def validate_database(database: dict[object, object]) -> list[Snapshot]:
    """Validate schema v1 and return the exact configured item snapshots."""
    if database.get("schema_version") != 1:
        raise ValueError("unsupported schema_version")
    raw_snapshots = database.get("snapshots")
    if not isinstance(raw_snapshots, dict):
        raise ValueError("snapshots must be a table")

    unknown_ids = set(raw_snapshots) - set(TARGETS)
    if unknown_ids:
        raise ValueError(f"unexpected item IDs: {sorted(unknown_ids)!r}")
    missing_ids = set(TARGETS) - set(raw_snapshots)
    if missing_ids:
        raise ValueError(f"missing target snapshots: {sorted(missing_ids)!r}")

    snapshots: list[Snapshot] = []
    for item_id in sorted(TARGETS):
        raw_snapshot = raw_snapshots[item_id]
        if not isinstance(raw_snapshot, dict):
            raise ValueError(f"snapshot {item_id} must be a table")
        if raw_snapshot.get("item_id") != item_id:
            raise ValueError(f"snapshot {item_id} has a mismatched item_id")
        if raw_snapshot.get("item_name") != TARGETS[item_id]:
            raise ValueError(f"snapshot {item_id} has an unexpected item_name")

        collected_at = _positive_integer(raw_snapshot.get("collected_at"), "collected_at")
        source = raw_snapshot.get("source")
        if not isinstance(source, str) or not source:
            raise ValueError("source must be a non-empty string")
        status = raw_snapshot.get("status")
        if status not in VALID_STATUSES:
            raise ValueError(f"unsupported snapshot status {status!r}")

        price = raw_snapshot.get("unit_price_copper")
        quantity = raw_snapshot.get("available_quantity")
        if status == "ok":
            price = _positive_integer(price, "unit_price_copper")
            quantity = _positive_integer(quantity, "available_quantity")
        elif price is not None or quantity is not None:
            raise ValueError(f"non-ok snapshot {item_id} must not include price or quantity")

        error_message = raw_snapshot.get("error_message")
        if error_message is not None and not isinstance(error_message, str):
            raise ValueError("error_message must be a string or nil")
        snapshots.append(
            Snapshot(
                item_id=item_id,
                item_name=TARGETS[item_id],
                collected_at=collected_at,
                source=source,
                status=status,
                unit_price_copper=price,
                available_quantity=quantity,
                error_message=error_message,
            )
        )
    return snapshots
