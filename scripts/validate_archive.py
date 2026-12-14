#!/usr/bin/env python3
"""Build and check the exact three-addon ZIP from a source checkout."""
import argparse
from pathlib import Path
import tempfile
import zipfile

from manifests import EDITOR, runtime_files
from prepare_release import release_notes

ROOT = Path(__file__).resolve().parent.parent


def contents(root, tag):
    files = {path.as_posix(): data for path, data in runtime_files(root, tag).items()}
    if not tag.startswith('dev-'):
        notes = release_notes(root, tag).encode()
        if notes != (root / 'PACKAGE_CHANGELOG.md').read_bytes() or b'[Unreleased]' in notes:
            raise ValueError('Prepare release notes for this tag first')
        files[f'{EDITOR}/PACKAGE_CHANGELOG.md'] = notes
    return files


def validate(path, tag, root=ROOT):
    expected = contents(root, tag)
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(set(names)) != len(names) or set(names) != set(expected):
            raise ValueError(f'Duplicate, missing or unexpected entries: {set(names) ^ set(expected)}')
        for entry in archive.infolist():
            data = expected[entry.filename]
            if ((entry.external_attr >> 16) & 0o170000) not in (0, 0o100000):
                raise ValueError(f'Unexpected file type: {entry.filename}')
            if entry.file_size != len(data) or archive.read(entry) != data:
                raise ValueError(f'Content mismatch: {entry.filename}')
    print(f'Verified {len(expected)} files: {Path(path).name} ({tag})')


def build(path, tag, root=ROOT):
    path = Path(path)
    if path.suffix != '.zip' or path.is_symlink():
        raise ValueError('Expected a regular .zip output path')
    files = contents(root, tag)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        staged = Path(tmp) / path.name
        with zipfile.ZipFile(staged, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            for name, data in sorted(files.items()):
                archive.writestr(zipfile.ZipInfo(name), data, compress_type=zipfile.ZIP_DEFLATED)
        validate(staged, tag, root)
        staged.replace(path)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', action='store_true')
    parser.add_argument('tag')
    parser.add_argument('archive', type=Path)
    args = parser.parse_args()
    (build if args.build else validate)(args.archive, args.tag)
