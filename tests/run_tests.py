"""Test entry point.

1. Static Lua 5.0 guard (works with plain Python, no Lua needed).
2. Mock-MAUI smoke test: loads every shipped file, builds the panel, drives the
   cutscene/hide/card states. Needs a Lua interpreter: `lupa` (pip install
   lupa) is used when present, otherwise the test is reported as skipped.

The mock run says nothing about native engine behaviour; it proves the shipped
files parse and that our own state machine does what the tests assert. Real
behaviour must still be confirmed in a game (see docs/EVIDENCE.md).

Usage:
    python3 tests/run_tests.py
"""

from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / 'mods/current/RoguelikeUI'


def run_guard() -> bool:
    print('== Lua 5.0 syntax guard')
    result = subprocess.run([sys.executable, str(ROOT / 'tools/lua50_guard.py')], cwd=ROOT)
    return result.returncode == 0


def run_scope_lint() -> bool:
    print('== scope lint (a local used outside its block would read an undeclared global)')
    result = subprocess.run([sys.executable, str(ROOT / 'tools/scope_lint.py')], cwd=ROOT)
    return result.returncode == 0


def run_smoke() -> bool:
    print('== mock MAUI smoke test')
    try:
        import lupa.lua51 as lupa  # older lupa exposes a 5.1 build
    except ImportError:
        try:
            import lupa
        except ImportError:
            print('SKIP  lupa is not installed (pip install lupa); smoke test not run')
            return True
    runtime = lupa.LuaRuntime(unpack_returned_tuples=True)
    runtime.globals()['MOD_ROOT'] = str(MOD)
    try:
        runtime.execute(open(ROOT / 'tests/ui_smoke.lua', encoding='utf-8').read())
    except Exception as exc:  # noqa: BLE001 - report any Lua error verbatim
        print('FAIL  ' + str(exc))
        return False
    return True


def main() -> int:
    results = [run_guard(), run_scope_lint(), run_smoke()]
    print()
    print('ALL PASS' if all(results) else 'FAILURES ABOVE')
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
