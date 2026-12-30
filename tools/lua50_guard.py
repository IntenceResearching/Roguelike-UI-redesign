"""Static guard: the mod must stay inside stock Lua 5.0 syntax.

The game ships LuaPlus 5.01 "FAF version", which treats '#' as a comment and
'^' as XOR (docs/ENGINE-RULES.md E-42 in PlatoonSquadGenerator), while the CI
mock runs on a modern Lua. A construct that only the modern interpreter accepts
passes every mock test and silently changes behaviour in game. This guard reads
the shipped files, strips comments and string literals, and then looks for the
forbidden vocabulary.

Usage:
    python3 tools/lua50_guard.py
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / 'mods/current/RoguelikeUI'

# token -> why it is forbidden
TOKENS = {
    '#': "length operator / LuaPlus line comment",
    '//': 'integer division (5.3+)',
    '!=': 'LuaPlus-only inequality, stock 5.0 wants ~=',
    'goto': 'no goto in 5.0',
    'continue': 'LuaPlus-only continue',
    '&': 'LuaPlus bitwise operator',
    '|': 'LuaPlus bitwise operator (bit32 is absent too)',
    '<<': 'LuaPlus shift',
    '>>': 'LuaPlus shift',
}

FORBIDDEN_CALLS = [
    'string.match', 'string.gmatch', 'math.huge', 'math.fmod', 'math.type',
    'table.unpack', 'table.pack', 'table.maxn', 'rawlen', 'os.time', 'io.',
]

FORBIDDEN_CALLS_RE = [
    (r'\bselect\s*\(', 'select() is absent in stock Lua 5.0 (use arg or varargs)'),
    (r'\bmodule\s*\(', 'module() is absent in stock Lua 5.0'),
    (r'(?<![\w])load\s*\(', 'load() is absent in stock Lua 5.0'),
    (r'\bloadstring\s*\(', 'loadstring() is absent in stock Lua 5.0'),
]

# '%' is legal inside a format string, illegal as an operator.
PERCENT_HINT = 'modulo is missing in stock Lua 5.0 (E-41)'


def strip_code(text: str) -> str:
    """Remove comments and string literals, keep newlines for line numbers."""
    out = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        two = text[i:i + 2]
        if two == '--':
            # long comment or line comment
            if text[i:i + 4] == '--[[':
                end = text.find(']]', i + 4)
                if end == -1:
                    end = n
                out.append('\n' * text[i:end].count('\n'))
                i = end + 2
                continue
            end = text.find('\n', i)
            if end == -1:
                break
            out.append('\n')
            i = end + 1
            continue
        if ch in ('"', "'"):
            quote = ch
            j = i + 1
            while j < n:
                if text[j] == '\\':
                    j += 2
                    continue
                if text[j] == quote:
                    j += 1
                    break
                j += 1
            out.append('""')
            i = j
            continue
        if text[i:i + 3] == '[[[':
            pass
        if text[i:i + 2] == '[[':
            end = text.find(']]', i + 2)
            if end == -1:
                end = n
            out.append('\n' * text[i:end].count('\n'))
            i = end + 2
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


def check_file(path: Path) -> list:
    problems = []
    code = strip_code(path.read_text(encoding='utf-8'))
    for line_no, line in enumerate(code.split('\n'), start=1):
        for token, why in TOKENS.items():
            index = line.find(token)
            while index != -1:
                problems.append(f'{path.relative_to(ROOT)}:{line_no}: "{token}" - {why}')
                index = line.find(token, index + len(token))
        if '%' in line:
            problems.append(f'{path.relative_to(ROOT)}:{line_no}: "%" - {PERCENT_HINT}')
        for call in FORBIDDEN_CALLS:
            if call in line:
                problems.append(f'{path.relative_to(ROOT)}:{line_no}: "{call}" is not in stock Lua 5.0')
        for pattern, why in FORBIDDEN_CALLS_RE:
            if re.search(pattern, line):
                problems.append(f'{path.relative_to(ROOT)}:{line_no}: {why}')
    return problems


def main() -> int:
    files = sorted(MOD.rglob('*.lua'))
    problems = []
    for path in files:
        problems.extend(check_file(path))
    if problems:
        print('Lua 5.0 guard: %d problem(s)' % len(problems))
        for problem in problems:
            print('  ' + problem)
        return 1
    print('Lua 5.0 guard: %d file(s) clean' % len(files))
    return 0


if __name__ == '__main__':
    sys.exit(main())
