#!/usr/bin/env python3
"""Deploy the three LuaWorkbench addons to an existing client Interface/AddOns directory."""
import argparse
import hashlib
from pathlib import Path

from manifests import EDITOR, MODULES, runtime_files

FLAVORS = ('retail', 'forever', 'tbc', 'xptr')


def deploy(root, target, flavor, version='dev-local'):
    root = Path(root).resolve(strict=True)
    target = Path(target).expanduser().resolve(strict=True)
    if target.name != 'AddOns' or target.parent.name != 'Interface' or not target.is_dir():
        raise ValueError('Target must be an existing Interface/AddOns directory')
    for name in MODULES:
        destination = target / name
        if destination.is_symlink() or destination == root or destination in root.parents:
            raise ValueError('Unsafe deployment destination')
    if flavor not in FLAVORS:
        raise ValueError('Unsupported deployment flavor')
    files = runtime_files(root, version)
    # Old client-specific TOCs override the shared TOC, so remove only our legacy manifests.
    legacy_tocs = [target / EDITOR / (EDITOR + suffix + '.toc') for suffix in ('_Camelot', '_TBC')]
    if any(path.is_symlink() for path in legacy_tocs):
        raise ValueError('Refusing symlink legacy TOC')
    for relative in files:
        path = target / relative
        if path.is_symlink() or (path.exists() and not path.is_file()):
            raise ValueError('Refusing unsafe destination file')
        if any(parent.is_symlink() or (parent.exists() and not parent.is_dir()) for parent in path.parents):
            raise ValueError('Refusing unsafe destination directory')
    for relative, data in files.items():
        path = target / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    for path in legacy_tocs:
        path.unlink(missing_ok=True)
    for relative, data in files.items():
        if hashlib.sha256((target / relative).read_bytes()).digest() != hashlib.sha256(data).digest():
            raise RuntimeError(f'Deployment verification failed: {relative}')
    print(f'Verified {len(files)} files in {len(MODULES)} addons: {target} ({flavor})')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--flavor', choices=FLAVORS, required=True)
    parser.add_argument('--target', type=Path, required=True)
    parser.add_argument('--version', default='dev-local')
    args = parser.parse_args()
    deploy(Path(__file__).resolve().parent.parent, args.target, args.flavor, args.version)
