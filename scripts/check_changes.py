"""Validate the Git index locally or the checked-out revision in Actions."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def git(*args):
    return subprocess.check_output(['git', *args])


def paths(*args):
    return [os.fsdecode(p) for p in git(*args).split(b'\0') if p]


def docs_only(names):
    return bool(names) and all(name in ('README.md', 'CONTRIBUTING.md', 'Artwork/README.md')
                               or (name.startswith('docs/') and name.endswith('.md'))
                               for name in names)


def scope(base=None, staged=False):
    if staged:
        diff = ['diff', '--cached']
    elif base and git_exists(base):
        diff = ['diff', base, 'HEAD']
    else:
        return True
    subprocess.run(['git', *diff, '--check'], stdout=sys.stderr, check=True)
    # Both sides of a rename matter, including a runtime file moved into docs.
    names = paths(*diff, '--no-renames', '--name-only', '-z')
    return not docs_only(names)


def git_exists(base):
    return subprocess.run(['git', 'cat-file', '-e', base + '^{commit}'],
                          stderr=subprocess.DEVNULL).returncode == 0


def validate(root, compiler, tag, archive):
    def run(*args):
        subprocess.run(args, cwd=root, check=True)

    def python(script, *args):
        run(sys.executable, '-B', 'scripts/' + script + '.py', *args)

    lua = ['./' + name for name in paths('ls-files', '-z', '--', '*.lua')]
    if not lua or any((root / name).is_symlink() for name in lua):
        raise ValueError('Expected regular tracked Lua sources')
    # The auditor parses each file with luac -p -l -l.
    python('check_lua_upvalues', '--luac', compiler, '--', *lua)
    run('luacheck', '--no-color', '-q', '--', *lua)
    python('validate_project')
    python('validate_archive', '--build', tag, archive)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--staged', action='store_true')
    mode.add_argument('--scope', metavar='BASE')
    parser.add_argument('--luac', default=shutil.which('luac5.1') or 'luac')
    parser.add_argument('--tag', default='dev-local')
    parser.add_argument('--archive', type=Path)
    args = parser.parse_args()
    if args.scope is not None:
        print('full=' + str(scope(args.scope)).lower())
        return
    with tempfile.TemporaryDirectory() as tmp:
        root = Path.cwd()
        if args.staged:
            if not scope(staged=True):
                print('Documentation only. Whitespace checked.')
                return
            root = Path(tmp) / 'index'
            git('checkout-index', '--all', '--prefix=' + str(root) + '/')
        validate(root, args.luac, args.tag, args.archive or Path(tmp) / 'LuaWorkbench.zip')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f'Validation failed: {error}')
