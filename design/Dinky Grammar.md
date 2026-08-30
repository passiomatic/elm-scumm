# Dinky Language — Draft EBNF Grammar

Reverse-engineered from real `.dinky` source in this repo (mainly
`Dinky Scripts/Helpers/*.dinky`, `Dinky Scripts/Rooms/*.dinky`,
`Dinky Scripts/Defines/*.dinky`), for the purpose of writing a browser-side
tokenizer/parser/interpreter.

**Correction (superseded initial assumption):** an earlier draft of this
document assumed `DEFINE_ROOM`, `TEXT`, `SAY`, `ROOT`, `GLOBAL`, `VERB`,
etc. were all ordinary function calls, distinguishable only by naming
convention. That's only true for `DEFINE_ROOM`/`DEFINE_ACTOR`/
`DEFINE_OBJECT`/`DEFINE_INVENTORY`. Everything else in that list is a real
**textual preprocessor macro** (`#macro NAME($a,$b) ...` in
`Scripts/Defines.dinky`), expanded *before* tokenization — see
[Layer 0: Preprocessor](#layer-0-preprocessor) below. The grammar in this
document is the **post-macro-expansion** grammar: what the token stream
looks like *after* the preprocessor has run, not what's literally typed in
a `.dinky` file on disk. A parser built only against this grammar cannot
parse raw `.dinky` source directly — run the macro-expansion pass first.

Scope: the syntax grammar below covers the **core language** — statements,
expressions, literals, functions — post-expansion. It still doesn't
special-case the four real `DEFINE_*` functions or ordinary stdlib calls
like `startthread`/`breaktime`/`breakwhile*` (those take a closure argument
like any other call, `@{ ... }` / `@() { ... }` / `@expr`); their semantics
belong in the interpreter's standard-library layer, not the parser.

Dinky is confirmed Squirrel-derived: `<-` newslot operator, `::identifier`
root-table access, `@()`/`@{}`/`@expr` lambda syntax (three forms — see
below), `?.`/`?[...]` null-safe access, `setdelegate()` for prototype-based
"classes" (no `class` keyword found anywhere), word-form boolean operators
(`and`/`or`/`not`) alongside symbolic ones (`&&`/`||`/`!`), and a genuine
C-style compile-time preprocessor (`#macro`, `#define`, `#ifdef`) layered
underneath the core grammar.

## Open questions / design decisions not resolvable from evidence alone

These need a decision when you build the parser — the source doesn't
disambiguate them:

1. **Precedence of `and`/`or`/`not` vs `&&`/`||`/`!`.** In standard
   Squirrel/Python-family languages the word forms bind *looser* than the
   symbol forms. No example in this codebase mixes both in one expression
   in a way that proves it either way. The grammar below assumes they are
   the same precedence tier as their symbolic counterparts (simplest to
   implement); switch to a separate lower-precedence tier if you want strict
   Squirrel compatibility.
2. **`do { }` without a trailing `while(...)`** appears in the source
   (e.g. `ActorHelpers.dinky:131-139`, an infinite loop only exited via
   `break`/thread control). The grammar below makes the `while (...)` clause
   optional to match this; when absent, treat the loop as unconditionally
   true.
3. **RESOLVED — `=@` token.** The single occurrence
   (`DustHelpers.dinky:18`: `dust.name =@ currentRoom?.lights_off ? ... `)
   is not a special operator or a typo: it's plain `=` immediately followed
   (no space) by the bare-expression lambda form `@expr` (see lambda_expr
   below) — `dust.name = @(currentRoom?.lights_off ? TEXT(...) : TEXT(...))`.
   No special-case needed once `@expression` is in the grammar.
4. **Semicolons** are statement separators, not terminators — almost always
   absent, occasionally used to place two statements on one line. Newlines
   carry no special grammatical meaning (no ASI rules needed): statements
   are delimited structurally by keywords/braces, and `;` is just an
   optional extra separator. The grammar treats `;` as an optional token
   after most statement forms and as a `{ Statement }` separator, never
   required.
5. **Commas in table and array literals.** The real source mixes
   comma-separated and newline-separated (no comma) entries interchangeably,
   sometimes in the same literal (`VerbHelpers.dinky:73-134`). For this
   grammar that's treated as sloppy/inconsistent source formatting rather
   than a rule worth preserving: **commas between entries are required**,
   with an **optional trailing comma** after the last entry. A separate
   normalization pass (or just hand-editing) is needed if you want to run
   this grammar against the existing `.dinky` files as-is.
6. **RESOLVED but worth flagging — bare `return`/`break`/`continue` is
   context-sensitive.** `if (x) return` immediately followed on the next
   line by another statement (very common with braceless `if` bodies, e.g.
   `Dinky Scripts/Helpers/InventoryHelpers.dinky:3569`,
   `Dinky Scripts/Helpers/SoundHelpers.dinky:1229`) breaks a naive
   `return [expression] [";"]` parser: it tries to parse the *next*
   statement's leading keyword (`if`, `while`, ...) as the start of an
   expression and fails. This isn't actually ambiguous, just easy to get
   wrong: only attempt to parse `expression` after `return` if the next
   token is in `FIRST(expression)` — identifier, literal, `null`, `this`,
   `[`, `{`, `@`, `::`, `(`, or a unary operator (`!`, `not`, `-`, `~`,
   `++`, `--`). Any other token (including every statement keyword, `;`,
   `}`, or EOF) means a bare `return` with no value. No lookahead beyond
   one token is needed.
7. **`@expr` (bare-expression lambda) vs `@{ }` (closure block) vs
   `@(...) { }` (closure with params)** are disambiguated purely by the
   token immediately after `@`: `(` or `{` select the closure forms;
   anything else means "parse a full expression as the thunk body." See
   `lambda_expr` below — also LL(1), no backtracking needed.

## Lexical grammar

```ebnf
letter        = "a".."z" | "A".."Z" | "_" ;
digit         = "0".."9" ;
hexdigit      = digit | "a".."f" | "A".."F" ;

identifier    = letter , { letter | digit } ;

int_literal   = decimal_int | hex_int ;
decimal_int   = digit , { digit } ;
hex_int       = "0x" , hexdigit , { hexdigit } ;

float_literal = digit , { digit } , "." , digit , { digit } ,
                [ ("e" | "E") , [ "+" | "-" ] , digit , { digit } ] ;

char_literal   = "'" , ( any_char_except_quote_or_backslash | escape_seq ) , "'" ;
string_literal = '"' , { any_char_except_quote_or_backslash | escape_seq } , '"' ;
escape_seq     = "\\" , ( "n" | "t" | "r" | "\\" | "'" | '"' | "0" ) ;

line_comment   = "//" , { any_char_except_newline } ;
block_comment  = "/*" , { any_char } , "*/" ;   (* non-nesting; the "/*{{ ... }}*/"
                                                    doc-annotation convention seen in
                                                    the source is just ordinary block-
                                                    comment content, not a grammar rule *)

whitespace     = " " | "\t" | "\n" | "\r" ;
```

Keywords (reserved, cannot be used as plain identifiers):

```
local const function script if else while do for foreach in
break continue return null this true false
and or not
```

`YES` and `NO` are **not** keywords — they're ordinary predefined
identifiers/constants (defined via `const YES = true` / `const NO = false`
in `Dinky Scripts/Defines.dinky`, resolved at the interpreter/stdlib level) that
happen to be what nearly all game code actually writes. `true`/`false`
*are* real keyword literals (contrary to an earlier draft of this
document, which had only seen them in doc comments) — they're just rarely
written directly, since `YES`/`NO` are the idiomatic spelling everywhere
else.

## Syntax grammar

```ebnf
program     = { statement } ;

statement   = block
            | local_decl
            | const_decl
            | function_decl
            | script_decl
            | if_stmt
            | while_stmt
            | do_while_stmt
            | for_stmt
            | foreach_stmt
            | break_stmt
            | continue_stmt
            | return_stmt
            | expr_stmt
            | ";" ;                         (* empty statement *)

block       = "{" , { statement } , "}" ;

local_decl  = "local" , local_var , { "," , local_var } , [ ";" ] ;
local_var   = identifier , [ "=" , expression ] ;

const_decl  = "const" , identifier , "=" , expression , [ ";" ] ;
              (* only ever seen at root/file scope with a literal RHS
                 (number, hex, string, true/false, null) in this codebase,
                 but the grammar doesn't need to restrict the RHS to
                 literals — treat it as a real declaration, not a macro *)

function_decl = "function" , identifier , "(" , [ param_list ] , ")" , block ;
script_decl   = "script"   , identifier , "(" , [ param_list ] , ")" , block ;

param_list  = param , { "," , param } ;
param       = identifier , [ "=" , expression ] ;

if_stmt     = "if" , "(" , expression , ")" , statement ,
              [ "else" , statement ] ;
              (* "else if (...) {...}" chains fall out naturally: the
                 nested statement after "else" is itself an if_stmt *)

while_stmt    = "while" , "(" , expression , ")" , statement ;

do_while_stmt = "do" , statement , [ "while" , "(" , expression , ")" ] ;

for_stmt    = "for" , "(" , for_init , ";" , [ expression ] , ";" ,
              [ expr_list ] , ")" , statement
            | "for" , "(" , "local" , identifier , "=" ,
              expression , ".." , expression , ")" , statement ;
              (* second form is the integer-range shorthand,
                 e.g. for (local i = 0..10) { ... } *)

for_init    = "local" , local_var , { "," , local_var }
            | expr_list
            | (* empty *) ;

foreach_stmt = "foreach" , "(" , "local" , identifier ,
               [ "," , identifier ] , "in" , expression , ")" , statement ;
               (* one identifier = value-only iteration;
                  two identifiers = key, value iteration *)

break_stmt    = "break" , [ ";" ] ;
continue_stmt = "continue" , [ ";" ] ;
return_stmt   = "return" , [ expression ] , [ ";" ] ;
              (* "expression" here must only be attempted when the next
                 token is in FIRST(expression) -- see open question #6 above.
                 A parser that always tries to parse an expression after
                 "return" will break on "if (x) return\nif (y) ..." *)

expr_stmt   = expr_list , [ ";" ] ;
expr_list   = expression , { "," , expression } ;

expression  = assign_expr ;

assign_expr = ternary_expr , [ assign_op , assign_expr ] ;
assign_op   = "=" | "<-" | "+=" | "-=" | "*=" | "/=" | "%=" ;
              (* "=" assigns an existing slot; "<-" creates a new slot
                 (table/root newslot) *)

ternary_expr = logical_or_expr , [ "?" , expression , ":" , ternary_expr ] ;

logical_or_expr  = logical_and_expr , { ("||" | "or") , logical_and_expr } ;
logical_and_expr = bitwise_or_expr  , { ("&&" | "and") , bitwise_or_expr } ;
bitwise_or_expr  = bitwise_and_expr , { "|" , bitwise_and_expr } ;
bitwise_and_expr = equality_expr    , { "&" , equality_expr } ;
equality_expr    = relational_expr  , { ("==" | "!=") , relational_expr } ;
relational_expr  = in_expr          , { ("<" | ">" | "<=" | ">=") , in_expr } ;
in_expr          = additive_expr    , [ ("in" | "!in") , additive_expr ] ;
additive_expr    = multiplicative_expr , { ("+" | "-") , multiplicative_expr } ;
multiplicative_expr = unary_expr    , { ("*" | "/" | "%") , unary_expr } ;

unary_expr  = ("!" | "not" | "-" | "~" | "++" | "--") , unary_expr
            | postfix_expr ;
              (* "~" = bitwise complement, e.g. "x & ~1" to clear the low
                 bit; rare (one occurrence in the surveyed source) but real *)

postfix_expr = call_or_access_expr , [ "++" | "--" ] ;

call_or_access_expr = primary_expr , { trailer } ;
trailer     = "." , identifier
            | "?." , identifier
            | "[" , expression , "]"
            | "?[" , expression , "]"
            | "(" , [ arg_list ] , ")" ;

arg_list    = expression , { "," , expression } ;

primary_expr = identifier
             | "::" , identifier
             | int_literal | float_literal | char_literal | string_literal
             | "null" | "this" | "true" | "false"
             | array_literal
             | table_literal
             | lambda_expr
             | "(" , expression , ")" ;
              (* "::identifier" = explicit root-table access (Squirrel's
                 "::" sigil), e.g. "::currentRoom <- room",
                 "::keyDown(key, flags)". Normal trailers (".", "?.", "[",
                 "?[", "(") apply after it exactly as after a plain
                 identifier, since call_or_access_expr wraps primary_expr
                 uniformly. A bare "::" with no following identifier
                 (referring to the root table as a value) was not observed
                 in the surveyed source -- roottable() is the function used
                 for that instead. *)

array_literal = "[" , [ expression , { "," , expression } , [ "," ] ] , "]" ;
              (* commas are required between elements; a single trailing
                 comma after the last element is allowed *)

table_literal = "{" , [ table_entry , { "," , table_entry } , [ "," ] ] , "}" ;
table_entry   = ( string_literal | identifier ) , ( ":" | "=" ) , expression
              | "function" , identifier , "(" , [ param_list ] , ")" , block ;
              (* both "key": value and key = value forms are used,
                 sometimes within the same table literal; function members
                 are how "methods" are attached to table-based "objects".
                 commas are required between entries; a single trailing
                 comma after the last entry is allowed *)

lambda_expr = "@" , "(" , [ param_list ] , ")" , block
            | "@" , block
            | "@" , expression ;
              (* three forms, disambiguated by the token right after "@":
                 - "@(" ... ")" block   -- full closure with parameters
                 - "@{" ... "}"         -- zero-arg closure, statement body
                   (the common shorthand passed straight into
                   startthread(@{ ... }) or inputOff(@{ ... }))
                 - "@" anything else    -- zero-arg, IMPLICIT-RETURN thunk
                   whose body is a single expression, not a block. Used
                   pervasively for lazily-evaluated / deferred values, e.g.
                   "to_door = @Diner.MainStreetDoor" (the target room/door
                   may not exist yet at load time -- the thunk defers
                   lookup), or "name = @lights_on ? TEXT(...) : TEXT(...)"
                   (recomputed each time the field is read, not baked in
                   once). The "@" grabs a full expression (whatever
                   parse_expression consumes, e.g. an entire ternary chain),
                   not just a single primary/postfix term. *)
```

## Notes for an interpreter implementation

- **No `class` keyword.** OOP is table literals + `setdelegate(obj, proto)`
  prototype chaining (Squirrel-style delegation). An interpreter needs a
  runtime `Table` value type with a delegate/parent slot and Squirrel-style
  lookup fallthrough (`this.field` checks own slots, then walks the
  delegate chain) — this is a runtime/stdlib concern, not a grammar one.
- **`<-` vs `=`** is a runtime-semantics distinction (create-new-slot vs
  assign-existing-slot, and `=` on a non-existent slot should probably
  raise, matching Squirrel), not a parser one — both parse identically as
  `assign_expr` with a different operator token.
- **Macros split into two genuinely different kinds — see
  [Layer 0: Preprocessor](#layer-0-preprocessor).** `DEFINE_ROOM`,
  `DEFINE_ACTOR`, `DEFINE_OBJECT`, `DEFINE_INVENTORY` really are plain
  function calls after preprocessing (`#macro DEFINE_ROOM _defineRoom` is
  just a rename) — give those stdlib bindings as originally planned.
  Everything else that looks macro-like (`ROOT`, `GLOBAL`, `TEXT`, `SAY`,
  `SOUNDID`, `VERB`, `VERB_OK`, `DEFAULT_VERB`, `FLIPCOIN`, `ONCE`,
  `is_entity`, ...) is a **textual macro** that must be expanded before the
  core grammar even applies — they are not function calls at runtime at
  all in the reference implementation.
- **Threads/coroutines** (`script`, `startthread`, `breaktime`,
  `breakwhile*`, `stopthread`, `threadrunning`) are the one area where
  syntax (the `script` keyword) and runtime semantics (cooperative
  yielding) are entangled. Since the browser has no native coroutines
  compatible with this style, the practical implementation path is to
  desugar `script`/thread bodies into JS generator functions at
  AST-lowering time, and implement `breaktime`/`breakwhile*` as `yield`
  points the scheduler resumes on its own tick/condition-poll loop.
- **`import("File.dinky")`** is an ordinary call syntactically; resolving it
  means the loader must fetch and parse the named file (relative to some
  base script root) and splice its top-level statements into the current
  load — a module-loading concern for your fetch/compile pipeline, not the
  grammar.

## Layer 0: Preprocessor

Everything above describes the grammar of the token stream *after*
preprocessing. Raw `.dinky` files on disk go through a separate,
lower-level pass first — a real C-style compile-time macro preprocessor,
defined by example in `Dinky Scripts/Defines.dinky` (which is itself imported by
essentially everything, so its macros are globally in scope). This is not
optional: source like

```dinky
VERB(talkto) { startYack(selectedActor, sheriff, "Sheriff") }
```

is **not valid** under the core statement/expression grammar as written —
a call `VERB(talkto)` cannot be directly followed by a bare `{ }` block.
It only becomes parseable after macro expansion rewrites it to:

```dinky
verb_talkto <- function(noun2=null) { startYack(selectedActor, sheriff, "Sheriff") }
```

which *is* a valid statement (a newslot assignment whose RHS is a function
expression) under the core grammar. A from-scratch interpreter needs this
expansion pass to run first, or needs to special-case this exact macro set
at load time (functionally equivalent, but loses the general mechanism —
fine if you don't intend to support arbitrary user-defined `#macro`s
beyond the fixed set already in `Dinky Scripts/Defines.dinky`).

### Directive forms observed

```
#define NAME value              // simple textual constant, e.g. "#define DEBUGGING 1"
#macro NAME body                // zero-parameter macro (pure rename), e.g.
                                 //   #macro DEFINE_ROOM _defineRoom
#macro NAME($a, $b, ...) body   // parameterized macro; $a/$b/... are
                                 // substituted textually wherever they
                                 // appear in body, INCLUDING inside string
                                 // literals in body (see SAY/TEXT below)
#ifdef NAME
  ...
#else
  ...
#endif
```

Only `#ifdef`/`#else`/`#endif` were observed as conditional forms (in
`Dinky Scripts/Rooms/BookStore.dinky`, guarding `MOBILE`-only code); `#ifndef`
and `#elif` were not seen but would be unsurprising in the same family.
`#macro`/`#define` bodies run to end-of-line (no multi-line macro
continuation syntax observed).

Special compiler-provided tokens, expanded at macro-processing time
wherever they appear (documented directly in `Dinky Scripts/Defines.dinky`'s doc
comment, lines 173-177): `__LINE__`, `__FUNC__`, `__LOC__` (= `func:line`),
`__FILE__`, `__COMPILETIME__`.

### The macro catalog (`Dinky Scripts/Defines.dinky`), and what each one actually expands to

| Macro | Expansion | What it really is |
|---|---|---|
| `DEFINE_ROOM` / `DEFINE_ACTOR` / `DEFINE_OBJECT` / `DEFINE_INVENTORY` | `_defineRoom` / `_defineActor` / `::_defineObject` / `_defineInventory` | pure renames — genuinely ordinary function calls post-expansion |
| `ROOT($a)` | `::_r_$a` | root-table slot reference via a name-mangling prefix (`_r_`) |
| `GLOBAL($a)` | `::_g_$a` | same pattern, `_g_` prefix |
| `SETTING($a)` / `SETTING_FUNC($a)` | `::_s_$a` / `::_f_$a` | same pattern, different prefixes |
| `SOUNDID($a)` | `::_sid_$a` | same pattern, `_sid_` prefix |
| `YACK($a)` | `::_y_$a` | same pattern, `_y_` prefix |
| `DEBUG($a)` | `::_d_$a` | same pattern, `_d_` prefix |
| `SAY($a,$b)` / `TEXT($a,$b)` | `"$a:$b"` | expands to a **plain string literal** encoding `"id:fallback text"` — not a function call at all. The runtime presumably splits on the first `:` to recover the numeric translation id vs. the fallback text. |
| `VERB($a)` / `VERB_OK($a)` / `VERB_PRE($a)` | `verb_$a <- function(noun2=null)` / `okverb_$a <- function(noun2=null)` / `preverb_$a <- function(noun2=null)` | produces a **newslot + function-signature prefix**; the `{ ... }` body that follows it in real source is the ordinary function body syntax, attaching naturally only after expansion |
| `DEFAULT_VERB($a)` | `default_verb = "verb_$a"` | a full statement (key = string) |
| `FLIPCOIN($a,$b)` | `(randomodds(0.5)?($a):($b))` | expression-producing macro |
| `ONCE($a)` | `_once(__LOC__, ($a))` | wraps a call, injecting the compiler-provided `__LOC__` token |
| `is_entity($a)` | `(is_table($a) && ($a)?._id)` | expression-producing macro |
| `quickDelay($a,$b)` | `startthread(@() { breaktime($a); $b; })` | expands to a full statement using the closure/lambda syntax |
| `breakwhile($a)` | `{ while($a) { breaktime(0.5) } }` | expands to a full braced statement block |
| `MOD_NONE($a)` / `IS_BACK_BUTTON($a)` | boolean expressions over bitwise ops | expression-producing macros |
| `UNIQUE_THREAD($a)` / `LAZY_DEFINE($a,$b)` / `LAZY_FUNCTION($a,$b)` | multi-statement expansions using `;` to chain statements on one line | statement-sequence-producing macros |
| `warning($_)` / `dprint($a)` / `dprintx($a)` / `log($_)`/`log1`/`log2`/`log3`/`printlogfile($a)` | various, using `__LINE__`/`__LOC__` | debug/logging helpers |

Beyond the macro layer, `Dinky Scripts/Defines.dinky` also declares dozens of
plain `const NAME = literal` statements for engine-facing constants
(platform ids, button/key codes, direction flags, color constants, etc.) —
these are core-grammar `const_decl`s, not macros; see the ROOT-level
`const_decl` production above. Note `YES`/`NO`/`TRUE`/`FALSE` are
themselves defined this way (`const YES = true`, ...), not built into the
language — see the keyword-list note above.

### Practical implementation path

For a from-scratch interpreter, the pragmatic option is almost certainly
**not** to implement a general `#macro`/`$param`-substitution preprocessor
— it's a fixed, small, closed set of macros used throughout this specific
game's source, all cataloged above. Two viable approaches:
1. **Literal preprocessing pass**: a simple line/token-based textual
   substitution pass (mirroring the table above) that runs before the
   tokenizer in this document, producing the same expanded source the real
   compiler would see. Most faithful, reuses the core grammar as-is.
2. **Parser-level special-casing**: recognize `VERB(...)  { ... }`,
   `SAY(...)`, `TEXT(...)`, `ROOT(...)`, etc. directly as extra grammar
   productions/AST node types in the parser, skipping literal macro
   expansion entirely. Less faithful to the reference toolchain but avoids
   building a second mini-language just for macro substitution, and is
   probably the more practical choice if you don't expect to encounter
   `.dinky` source using macros outside this fixed catalog.
