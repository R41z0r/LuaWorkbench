#!/usr/bin/env python3
"""Validate locales, runtime manifests and standalone packaging contracts."""
from pathlib import Path
import re
import struct

from manifests import CAPTURE, EDITOR, MODULES, runtime_files

LOCALES = {'enUS', 'deDE', 'esES', 'esMX', 'frFR', 'itIT', 'koKR', 'ptBR', 'ruRU', 'zhCN', 'zhTW'}


def validate_locales(locale_path, sources):
    blocks = re.findall(r'\t(\w+) = \{\n(.*?)\n\t\},', locale_path.read_text(), re.S)
    assert len(blocks) == len(LOCALES) and {locale for locale, _ in blocks} == LOCALES, locale_path
    expected = None
    for locale, body in blocks:
        keys = re.findall(r'\["(.*?)"\] = ', body)
        assert keys and keys == sorted(set(keys)), f'Unsorted or duplicate keys: {locale_path} {locale}'
        assert expected is None or keys == expected, f'Key mismatch: {locale_path} {locale}'
        expected = keys
    refs = set()
    for path in sources:
        refs.update(re.findall(r'\bL\.([a-zA-Z][a-zA-Z0-9_]*)', path.read_text()))
        refs.update(re.findall(r'\bL\["([^"\n]+)"\]', path.read_text()))
    assert refs <= set(expected), 'Missing locale keys: ' + str(refs - set(expected))


def validate(root):
    root = Path(root)
    assert {p.stem for p in root.glob('*.toc')} == set(MODULES)
    assert sorted(p.name for p in root.glob('CHANGELOG*.md')) == ['CHANGELOG.md']
    files = runtime_files(root, 'dev-validation')
    runtime = {path.name for path in files if path.suffix == '.lua' and len(path.parts) == 2}
    assert runtime == {p.name for p in root.glob('*.lua')}, 'Unassigned Lua file'
    for name in MODULES:
        text = (root / (name + '.toc')).read_text()
        if name == EDITOR:
            assert '## X-Wago-ID: EGPaBWN1' in text and '## X-Curse-Project-ID: 1736834' in text
            assert '## X-WoWI-ID: 27254' in text
        assert '## Category: Development Tools' in text and '## X-License: MIT' in text
        for locale in LOCALES - {'enUS'}:
            assert '## Notes-' + locale + ':' in text and '## Category-' + locale + ':' in text
        sources = [root / p.name for p in files if p.parent == Path(name) and p.suffix == '.lua']
        locale_path = root / ('CaptureLocale.lua' if name == CAPTURE else 'Localization.lua')
        assert locale_path in sources
        validate_locales(locale_path, sources)
    image = (root / 'Assets/Icon.tga').read_bytes()
    width, height, depth = struct.unpack_from('<HHB', image, 12)
    assert (width, height, depth) == (128, 128, 32) and image[2] == 2, 'Invalid runtime icon'
    assert '/build.sh' in (root / '.gitignore').read_text()
    print('PASS: 11 locales, referenced keys, three shared TOCs, dependencies, databases and runtime icon')


if __name__ == '__main__':
    validate(Path(__file__).resolve().parent.parent)
