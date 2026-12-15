#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 Andrea Mazzucchi <andrea.mazzucchi@tutamail.com>
# SPDX-FileCopyrightText: 2026 Francesco Quaglia <francesco.quaglia@uniroma2.it>
#
# SPDX-License-Identifier: GPL-3.0-or-later

if [ $# -ne 1 ]; then
  echo "Usage: $0 input.c" >&2
  exit 2
fi

python3 - "$1" <<'PY' || exit 1

import re
import sys

INSTR = "INSTRUMENT;"
STEP = "    "

CALL_RE = re.compile(r"\b(?:fprintf|printf|malloc|calloc|realloc|memcpy|memmove|memset)\s*\(")
ADDR_OR_ARROW_RE = re.compile(r"->|(?<!&)&(?!&)")
ASSIGN_RE = re.compile(r"(?<![=!<>])=(?!=)")

MASK_RE = re.compile(
    r"//[^\n]*"                                   # line comment
    r"|/\*.*?\*/"                                 # block comment
    r'|"(?:\\.|[^"\\\n])*"'                       # string literal
    r"|'(?:\\.|[^'\\\n])*'"                       # char literal
    r"|^[ \t]*\#(?:[^\n]*\\\n)*[^\n]*",           # preprocessor (+ continuations)
    re.S | re.M,
)
TOKEN_RE = re.compile(r"\w+|->|\S")

DIRECTIVE_RE = re.compile(r"[ \t]*#[ \t]*(\w+)")
BRANCH_OPEN = {"if", "ifdef", "ifndef", "elif", "elifdef", "elifndef", "else"}
INDENT_RE = re.compile(r"[ \t]*")


def mask(src):
    return MASK_RE.sub(lambda m: re.sub(r"[^\n]", " ", m.group()), src)


def is_interesting(seg):
    if CALL_RE.search(seg):
        return True
    return bool(ADDR_OR_ARROW_RE.search(seg) and ASSIGN_RE.search(seg))


def instrument(src):
    masked = mask(src)
    T = [(m.group(), m.start(), m.end()) for m in TOKEN_RE.finditer(masked)]
    EOF = ("\0", len(src), len(src))
    T += [EOF] * 4
    ins = []          # (offset, text)
    fresh = False     # current basic block already has INSTRUMENT

    # preprocessor directives: (start, end, keyword); real ones only
    D = []
    for m in MASK_RE.finditer(src):
        d = DIRECTIVE_RE.match(m.group())
        if d:
            D.append((m.start(), m.end(), d.group(1)))
    di = 0            # next unprocessed directive
    last_end = 0      # end offset of the last consumed construct

    def indent_of(off):
        ls = src.rfind("\n", 0, off) + 1
        return INDENT_RE.match(src, ls).group()

    def directives(upto):
        """Process directives that sit between last_end and offset `upto`."""
        nonlocal di, fresh
        while di < len(D) and D[di][0] < upto:
            start, end, kind = D[di]
            di += 1
            if start < last_end:                    # inside a statement/header
                continue
            if kind in BRANCH_OPEN:
                ins.append((end, "\n" + indent_of(upto) + INSTR))
                fresh = True
            elif kind == "endif":
                fresh = False

    def skip_parens(j):
        if T[j][0] != "(":
            return j
        depth = 0
        while T[j][0] != "\0":
            if T[j][0] == "(":
                depth += 1
            elif T[j][0] == ")":
                depth -= 1
                if depth == 0:
                    return j + 1
            j += 1
        return j

    def block(i, mode):
        """T[i] is '{'. mode: 'eager' (branch body), 'lazy' (function), 'plain'."""
        nonlocal fresh, last_end
        if mode == "eager":
            ins.append((T[i][2], "\n" + indent_of(T[i][1]) + STEP + INSTR))
            fresh = True
        elif mode == "lazy":
            fresh = False
        last_end = T[i][2]
        i += 1
        while T[i][0] not in ("}", "\0"):
            i = stmt(i)
        directives(T[i][1])                         # e.g. #else/#endif before '}'
        fresh = False
        last_end = T[i][2]
        return i + 1

    def body(i, ind):
        """Body of if/for/while/do/else: braced or single statement (gets wrapped)."""
        nonlocal fresh, di
        if T[i][0] == "{":
            return block(i, "eager")
        # unbraced body is wrapped in {}: a marker emitted before it by a
        # directive would become the body itself, so skip those directives
        while di < len(D) and D[di][0] < T[i][1]:
            di += 1
        ind2 = ind + STEP
        ins.append((T[i][1], "{\n" + ind2 + INSTR + "\n" + ind2))
        fresh = True
        j = stmt(i)
        ins.append((T[j - 1][2], "\n" + ind + "}"))
        fresh = False
        return j

    def stmt(i):
        nonlocal fresh, last_end
        directives(T[i][1])
        t = T[i][0]
        ind = indent_of(T[i][1])

        if t == "{":
            return block(i, "plain")

        if t in ("if", "for", "while"):
            p = skip_parens(i + 1)
            last_end = T[p - 1][2]
            j = body(p, ind)
            if t == "if" and T[j][0] == "else":
                last_end = T[j][2]
                j += 1
                j = stmt(j) if T[j][0] == "if" else body(j, ind)
            fresh = False
            return j

        if t == "do":
            last_end = T[i][2]
            j = body(i + 1, ind)
            if T[j][0] == "while":
                j = skip_parens(j + 1)
                if T[j][0] == ";":
                    j += 1
                last_end = T[j - 1][2]
            fresh = False
            return j

        if t == "switch":
            p = skip_parens(i + 1)
            last_end = T[p - 1][2]
            j = stmt(p)
            fresh = False
            return j

        if t in ("case", "default"):
            j = i + 1
            while T[j][0] not in (":", "\0"):
                j += 1
            ins.append((T[j][2], "\n" + ind + STEP + INSTR))
            fresh = True
            last_end = T[j][2]
            return j + 1

        # simple statement: up to ';' at depth 0 (or an unmatched '}')
        j, depth = i, 0
        while T[j][0] != "\0":
            x = T[j][0]
            if x in ("(", "[", "{"):
                depth += 1
            elif x in (")", "]", "}"):
                if depth == 0:
                    break
                depth -= 1
            elif x == ";" and depth == 0:
                j += 1
                break
            j += 1
        if j == i:
            j = i + 1
        if not fresh and is_interesting(masked[T[i][1]:T[j - 1][2]]):
            ins.append((T[i][1], INSTR + "\n" + ind))
            fresh = True
        last_end = T[j - 1][2]
        return j

    # ---- file scope ----
    i, depth = 0, 0
    while T[i][0] != "\0":
        x = T[i][0]
        if x == "(":
            depth += 1
        elif x == ")":
            depth -= 1
        elif x == "{" and depth == 0:
            if T[i - 1][0] == ")":                  # function definition
                i = block(i, "lazy")
                continue
            d = 0                                   # struct/enum/initializer: skip
            while T[i][0] != "\0":
                d += T[i][0] == "{"
                d -= T[i][0] == "}"
                i += 1
                if d == 0:
                    break
            continue
        i += 1

    out, last = [], 0
    for off, text in [x[1] for x in sorted(enumerate(ins), key=lambda e: (e[1][0], e[0]))]:
        out.append(src[last:off])
        out.append(text)
        last = off
    out.append(src[last:])
    return "".join(out)


with open(sys.argv[1]) as f:
    sys.stdout.write(instrument(f.read()))

PY