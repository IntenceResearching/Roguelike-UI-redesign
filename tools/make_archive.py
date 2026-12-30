"""Build the distributable archive of the mod.

The archive contains exactly one folder - `roguelike_ui_redesign` - the
uid from mod_info.lua - so that dropping it into `...\mods\` and extracting it
gives FAF a working mod without the player renaming anything.

What goes in is only `mods/current/RoguelikeUI`: our own MIT-licensed code and
the icons this repository generates. Everything else in the repository stays
out, and that is deliberate:

  * `reference/roguelikemode-v32-ui/` - byte-for-byte copies of Nuggets'
    Roguelike Mode UI. They belong to the original author and are not ours to
    redistribute, so the archive refuses to include them (see the check below);
  * `preview/`, `docs/`, `tests/`, `tools/` - repository material, not mod files.

Usage:
    python3 tools/make_archive.py            # -> dist/RoguelikeUI-<version>.zip
"""

from pathlib import Path
import hashlib
import re
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / 'mods/current/RoguelikeUI'
DIST = ROOT / 'dist'

# Files that must never end up in a release archive.
FORBIDDEN = ('reference/', 'preview/', 'tests/', 'tools/', 'roguelikemode.rar', '.git')


def read_uid_and_version() -> tuple[str, int]:
    text = (MOD / 'mod_info.lua').read_text(encoding='utf-8')
    uid = re.search(r'uid\s*=\s*"([^"]+)"', text)
    version = re.search(r'version\s*=\s*(\d+)', text)
    if not uid or not version:
        raise SystemExit('mod_info.lua: uid or version not found')
    return uid.group(1), int(version.group(1))


def main() -> int:
    uid, version = read_uid_and_version()
    # The folder name is constant: a new version overwrites the old folder, the
    # player never deletes or renames anything. Only `version` and the digit in
    # `uid` change between releases.
    folder = uid.rsplit('_', 1)[0]

    files = sorted(p for p in MOD.rglob('*') if p.is_file())
    if not files:
        raise SystemExit('nothing to archive: %s is empty' % MOD)

    for path in files:
        relative = path.relative_to(MOD).as_posix()
        for bad in FORBIDDEN:
            if relative.startswith(bad):
                raise SystemExit('refusing to ship %s (see the module docstring)' % relative)

    if not (MOD / 'mod_info.lua').is_file():
        raise SystemExit('mod_info.lua is missing')
    if not list((MOD / 'textures').glob('*.dds')):
        raise SystemExit('no .dds icons: run tools/make_icons.py first')

    DIST.mkdir(exist_ok=True)
    destination = DIST / ('RoguelikeUI-%d.zip' % version)
    with zipfile.ZipFile(destination, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path in files:
            relative = path.relative_to(MOD).as_posix()
            info = zipfile.ZipInfo('%s/%s' % (folder, relative), date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            archive.writestr(info, path.read_bytes())

    digest = hashlib.sha256(destination.read_bytes()).hexdigest()
    total = sum(p.stat().st_size for p in files)
    icons = len(list((MOD / 'textures').glob('*.dds')))
    print('wrote %s' % destination.relative_to(ROOT))
    print('  folder inside: %s/' % folder)
    print('  files: %d (%d icons), %d KiB packed from %d KiB'
          % (len(files), icons, destination.stat().st_size // 1024, total // 1024))
    print('  sha256: %s' % digest)
    return 0


if __name__ == '__main__':
    sys.exit(main())
