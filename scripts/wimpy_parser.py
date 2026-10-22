"""Generic parser for the .wimpy text format (JSON-adjacent, but with
unquoted bare keys, no commas between array/object entries, and a
custom parenthesized tuple syntax for points/rects: (x,y) and
((x1,y1),(x2,y2))).

Usage: python3 wimpy_parser.py path/to/Room.wimpy
Prints the parsed structure as JSON (tuples become arrays) -- mostly
useful for inspecting a .wimpy file's raw shape. For an actual
conversion into this repo's Scene JSON format, see convert_wimpy.py,
which imports parse_wimpy from this module.
"""

import json
import sys


class Parser:
    def __init__(self, text):
        self.text = text
        self.pos = 0
        self.len = len(text)

    def skip_ws(self):
        """Skips whitespace and `//` line comments (MorenaAnimation.json
        has three)."""
        while self.pos < self.len:
            if self.text[self.pos] in " \t\r\n":
                self.pos += 1
            elif self.text.startswith("//", self.pos):
                end = self.text.find("\n", self.pos)
                self.pos = self.len if end == -1 else end
            else:
                break

    def peek(self):
        return self.text[self.pos] if self.pos < self.len else ""

    def parse_root(self):
        obj = {}
        while True:
            self.skip_ws()
            if self.pos >= self.len:
                break
            key = self.parse_key()
            self.skip_ws()
            assert self.text[self.pos] == ":", f"expected ':' after key {key!r} at {self.pos}"
            self.pos += 1
            val = self.parse_value()
            obj[key] = val
        return obj

    def parse_value(self):
        self.skip_ws()
        c = self.peek()
        if c == "{":
            return self.parse_object()
        if c == "[":
            return self.parse_array()
        if c == '"':
            return self.parse_string()
        if c == "(":
            return self.parse_tuple()
        return self.parse_bare()

    def parse_object(self):
        assert self.text[self.pos] == "{"
        self.pos += 1
        obj = {}
        while True:
            self.skip_ws()
            if self.peek() == "}":
                self.pos += 1
                break
            key = self.parse_key()
            self.skip_ws()
            assert self.text[self.pos] == ":", f"expected ':' after key {key!r} at {self.pos}"
            self.pos += 1
            val = self.parse_value()
            obj[key] = val
        return obj

    def parse_key(self):
        self.skip_ws()
        start = self.pos
        while self.pos < self.len and (self.text[self.pos].isalnum() or self.text[self.pos] == "_"):
            self.pos += 1
        assert self.pos > start, f"expected key at {self.pos}: ...{self.text[max(0,self.pos-20):self.pos+20]!r}..."
        return self.text[start:self.pos]

    def parse_array(self):
        assert self.text[self.pos] == "["
        self.pos += 1
        arr = []
        while True:
            self.skip_ws()
            if self.peek() == "]":
                self.pos += 1
                break
            arr.append(self.parse_value())
        return arr

    def parse_string(self):
        assert self.text[self.pos] == '"'
        self.pos += 1
        start = self.pos
        while self.text[self.pos] != '"':
            if self.text[self.pos] == "\\":
                self.pos += 2
            else:
                self.pos += 1
        s = self.text[start:self.pos]
        self.pos += 1
        return s

    def parse_tuple(self):
        assert self.text[self.pos] == "("
        self.pos += 1
        items = []
        while True:
            self.skip_ws()
            if self.peek() == ")":
                self.pos += 1
                break
            items.append(self.parse_tuple_value())
            self.skip_ws()
            if self.peek() == ",":
                self.pos += 1
        return tuple(items)

    def parse_tuple_value(self):
        self.skip_ws()
        if self.peek() == "(":
            return self.parse_tuple()
        return self.parse_number_token(stop_chars=",)")

    def parse_number_token(self, stop_chars):
        start = self.pos
        while self.pos < self.len and self.text[self.pos] not in stop_chars:
            self.pos += 1
        tok = self.text[start:self.pos].strip()
        return float(tok) if ("." in tok or "e" in tok.lower()) else int(tok)

    def parse_bare(self):
        start = self.pos
        while self.pos < self.len and self.text[self.pos] not in " \t\r\n]}":
            self.pos += 1
        tok = self.text[start:self.pos]
        try:
            if "." in tok:
                return float(tok)
            return int(tok)
        except ValueError:
            return tok


def parse_wimpy(text):
    return Parser(text).parse_root()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Usage: python3 wimpy_parser.py path/to/Room.wimpy", file=sys.stderr)
        sys.exit(1)
    with open(sys.argv[1]) as f:
        text = f.read()
    print(json.dumps(parse_wimpy(text), indent=2, default=list))
