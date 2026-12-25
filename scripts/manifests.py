"""One runtime file selection for source checks, deployment and distribution."""
from pathlib import Path
import re

EDITOR = '!!!LuaWorkbench'
CAPTURE = EDITOR + '_Capture'
DIAGNOSTICS = EDITOR + '_Diagnostics'
# SavedVariables and ordered OptionalDeps are the only cross-addon contracts here.
MODULES = {
    CAPTURE: ('LuaWorkbenchCaptureDB', []),
    DIAGNOSTICS: ('LuaWorkbenchDiagnosticsDB', [CAPTURE, '!BugGrabber']),
    EDITOR: ('LuaWorkbenchDB', [CAPTURE, DIAGNOSTICS]),
}
LIBRARIES = [f'libs/{name}/{name}.lua' for name in
             ('LibStub', 'CallbackHandler-1.0', 'LibDataBroker-1.1', 'LibDBIcon-1.0')]
INTERFACES = {16001, 16002, 20506, 120100, 120105, 120107, 120200}


def manifest(name, text, version):
    database, optional = MODULES[name]

    def header(key):
        values = re.findall(r'^##[ \t]*' + key + r'[ \t]*:[ \t]*(.*)$', text, re.M | re.I)
        if len(values) != 1:
            raise ValueError(f'{name}: expected one {key} header')
        return values[0].strip()

    if header('Version') != version or header('SavedVariables') != database:
        raise ValueError(f'{name}: incorrect Version or SavedVariables')
    if set(map(int, header('Interface').split(','))) != INTERFACES:
        raise ValueError(f'{name}: incorrect client list')
    if re.search(r'^##\s*(Dependencies|RequiredDeps|Deps|SavedVariablesPerCharacter)\s*:', text, re.M | re.I):
        raise ValueError(f'{name}: unexpected dependency or database')
    if optional:
        if [v.strip() for v in header('OptionalDeps').split(',')] != optional:
            raise ValueError(f'{name}: incorrect OptionalDeps')
    elif re.search(r'^##\s*OptionalDeps\s*:', text, re.M | re.I) or header('LoadSavedVariablesFirst') != '1':
        raise ValueError('Capture must start independently with its saved settings')

    files = [line.strip().replace('\\', '/') for line in text.splitlines()
             if line.strip() and not line.lstrip().startswith('#')]
    if len(set(files)) != len(files):
        raise ValueError(f'{name}: duplicate TOC entry')
    for path in files:
        if path not in LIBRARIES and not re.fullmatch(r'[!a-zA-Z0-9_]+\.lua', path):
            raise ValueError(f'{name}: invalid runtime path {path}')
    if name == CAPTURE:
        if files != ['NativeErrors.lua', 'ReportText.lua', 'CaptureLocale.lua']:
            raise ValueError('Unexpected Capture load order or dependencies')
    else:
        if files[:len(LIBRARIES)] != LIBRARIES:
            raise ValueError(f'{name}: missing libraries or incorrect load order')
        if not {'Launcher.lua', 'Localization.lua', 'UI.lua', 'ReportText.lua'}.issubset(files):
            raise ValueError(f'{name}: missing shared UI code')
        if files.index('Launcher.lua') < files.index('Localization.lua'):
            raise ValueError(f'{name}: launcher must load after localization')
        if {'NativeErrors.lua', 'CaptureLocale.lua'}.intersection(files):
            raise ValueError('Only Capture may load the collector')
        files.append('THIRD_PARTY.md')
    if header('IconTexture').replace('\\', '/') != f'Interface/AddOns/{name}/Assets/Icon.tga':
        raise ValueError(f'{name}: unexpected icon path')
    return files + ['Assets/Icon.tga', 'LICENSE']


def runtime_files(root, version):
    """Read and validate every module before touching any installed file."""
    root = Path(root).resolve(strict=True)
    if not re.fullmatch(r'[a-zA-Z0-9_.-]+', version):
        raise ValueError('Invalid version')
    files = {}
    for name in MODULES:
        folder = Path(name)
        toc = name + '.toc'
        if (root / toc).is_symlink():
            raise ValueError(f'Unexpected symlink in source: {toc}')
        source = (root / toc).read_text()
        paths = manifest(name, source, '@project-version@')
        for path in paths:
            src = root / path
            if src.resolve() != src.absolute():
                raise ValueError(f'Unexpected symlink in source: {path}')
            files[folder / path] = src.read_bytes()
        files[folder / toc] = source.replace('@project-version@', version).encode()
    return files
