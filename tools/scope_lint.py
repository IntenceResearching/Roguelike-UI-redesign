"""Catch a local name used outside the block that declares it.

FAF raises `access to nonexistent global variable "x"` for a name that was never
declared, and our render runs inside a pcall - so one such line turns a working
sheet into a header with an empty body. It happened in ui.lua RenderHeader, which
read `plan` while the only `local plan` lived in RebuildPlan, a hundred lines
away (game_238023_28346884.log:2499).

The mock MAUI smoke test cannot see this: its per-module environment does not
actually isolate module globals in the Lua build lupa ships, so the read quietly
returns nil there and only the game complains.

This check is source level and deliberately narrow. It relies on the style the
mod is written in - every block closes with `end` at the indent of the line that
opened it - and treats a `local` (or a function parameter) as visible from its
declaration until the first later line indented less than the declaration.

Usage:
    python3 tools/scope_lint.py
    python3 tools/scope_lint.py --explain
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOD_LUA = ROOT / 'mods/current/RoguelikeUI/lua'

KEYWORDS = {
    'and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for', 'function',
    'if', 'in', 'local', 'nil', 'not', 'or', 'repeat', 'return', 'then', 'true',
    'until', 'while',
}
IDENT = re.compile(r'[A-Za-z_]\w*')

DECL_LOCAL = re.compile(r'^local\s+function\s+([A-Za-z_]\w*)')
DECL_LOCAL_VARS = re.compile(r'^local\s+([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s*(?:=|$)')
FUNC_HEADER = re.compile(r'(?:local\s+)?function\s*([\w.:]*)\s*\(([^)]*)\)')
ANON_FUNC = re.compile(r'function\s*\(([^)]*)\)')
FOR_HEADER = re.compile(r'^for\s+(.+?)\s+(?:in\s|=)')


def strip_comments_and_strings(text: str) -> str:
    out, i, n = [], 0, len(text)
    while i < n:
        if text.startswith('--', i):
            m = re.match(r'--\[(=*)\[', text[i:])
            if m:
                close = ']' + m.group(1) + ']'
                end = text.find(close, i + len(m.group(0)))
                end = n if end < 0 else end + len(close)
                out.append('\n' * text.count('\n', i, end))
                i = end
                continue
            end = text.find('\n', i)
            end = n if end < 0 else end
            out.append(' ' * (end - i))
            i = end
            continue
        m = re.match(r'\[(=*)\[', text[i:]) if text[i] == '[' else None
        if m:
            close = ']' + m.group(1) + ']'
            end = text.find(close, i + len(m.group(0)))
            end = n if end < 0 else end + len(close)
            out.append('\n' * text.count('\n', i, end))
            i = end
            continue
        ch = text[i]
        if ch in '"\'':
            j = i + 1
            while j < n and text[j] != ch and text[j] != '\n':
                j += 2 if text[j] == '\\' else 1
            out.append(' ' * (min(j, n) - i))
            i = j + 1 if j < n else n
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


def scopes_of(lines: list[tuple[int, str]]) -> list[tuple[str, int, int]]:
    """(name, first line, last line) for every local and parameter."""
    spans: list[tuple[str, int, int]] = []

    def last_line(indent: int, start: int) -> int:
        for number in range(start + 1, len(lines) + 1):
            other_indent, text = lines[number - 1]
            if not text:
                continue
            if other_indent < indent:
                return number - 1
        return len(lines)

    for number, (indent, text) in enumerate(lines, 1):
        if not text:
            continue
        end = None
        names: list[str] = []

        m = DECL_LOCAL.match(text)
        if m:
            names.append(m.group(1))
        else:
            m = DECL_LOCAL_VARS.match(text)
            if m:
                names.extend(n.strip() for n in m.group(1).split(','))

        m = FOR_HEADER.match(text)
        if m:
            names.extend(IDENT.findall(m.group(1)))

        header = FUNC_HEADER.search(text)
        params = header.group(2) if header else (ANON_FUNC.search(text).group(1)
                                                 if ANON_FUNC.search(text) else '')
        names.extend(p.strip() for p in params.split(',') if p.strip())

        if not names:
            continue
        end = last_line(indent, number)
        for name in names:
            spans.append((name, number, end))
    return spans


def check(path: Path) -> list[str]:
    raw = strip_comments_and_strings(path.read_text(encoding='utf-8'))
    numbered = []
    for line in raw.splitlines():
        if not line.strip():
            numbered.append((0, ''))
            continue
        indent = len(line) - len(line.lstrip())
        numbered.append((indent, line.strip()))

    spans = scopes_of(numbered)
    # Only names that the file declares as a local (or parameter) are interesting:
    # a name that is never declared locally is an engine/Lua global by design.
    local_names = {name for name, _, _ in spans}
    problems: list[str] = []

    for number, (indent, text) in enumerate(numbered, 1):
        if not text:
            continue

        declared_here = set()
        for name, first, last in spans:
            if first == number:
                declared_here.add(name)
        # names declared by this very line also show up as reads in the header
        m = FUNC_HEADER.search(text) or ANON_FUNC.search(text)
        if m:
            for param in m.group(1).split(','):
                declared_here.add(param.strip())
        m = DECL_LOCAL.match(text) or DECL_LOCAL_VARS.match(text)
        if m:
            declared_here.add(m.group(1).strip())
        m = FOR_HEADER.match(text)
        if m:
            declared_here.update(IDENT.findall(m.group(1)))

        key_positions = {mm.start(2) for mm in re.finditer(r'([{,;])\s*([A-Za-z_]\w*)\s*=', text)}
        # a table constructor field can start its own line: the separator is then
        # at the end of the previous non-empty line
        if re.match(r'^[A-Za-z_]\w*\s*=', text):
            for back in range(number - 1, 0, -1):
                previous = numbered[back - 1][1]
                if previous:
                    if previous.endswith((',', '{', ';')):
                        key_positions.add(0)
                    break

        for mm in IDENT.finditer(text):
            name = mm.group(0)
            start = mm.start()
            if name in KEYWORDS or name in declared_here or start in key_positions:
                continue
            if name not in local_names:
                continue
            before = text[start - 1] if start else ' '
            if before in '.:':
                continue
            if text[mm.end():mm.end() + 1] == ':' and before != ' ':
                continue
            # is it visible here?
            visible = any(n == name and first <= number <= last and first != number
                          for n, first, last in spans)
            if visible:
                continue
            # a global function definition or a file-level name is fine
            if start == 0 and text[mm.end():mm.end() + 1] == '=':
                continue
            problems.append(
                f'{path.name}:{number}: "{name}" is used outside the block that declares it '
                f'- in game this reads an undeclared global and raises')
    return problems


def main(argv: list[str]) -> int:
    files = sorted(MOD_LUA.glob('*.lua'))
    problems: list[str] = []
    for path in files:
        found = check(path)
        if '--explain' in argv and found:
            print(f'-- {path.name}')
        problems.extend(found)
    if problems:
        for line in problems:
            print('  ' + line)
        print(f'scope lint: {len(problems)} problem(s)')
        return 1
    print(f'scope lint: {len(files)} file(s) clean')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
