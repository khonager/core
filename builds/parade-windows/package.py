"""Assemble a Windows x64 build from the pinned Core Godot runtime and game pack."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

def checked(data, digest):
    if sha256(data).hexdigest() != digest:
        raise ValueError('Unexpected build input')
    return data

engine = checked(Path('runtime.zip').read_bytes(), '75ef399ef251525a08b846f84e5c5567b8ae0afca537e1407eeb19c717eb877b')
with ZipFile('runtime.zip') as runtime:
    files = {
        'PocketParade.exe': checked(runtime.read('Glowferry-Windows/Glowferry.exe'), '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb'),
        'PocketParade.pck': checked(Path('PocketParade.pck').read_bytes(), '22e813fb565cc1cdd021f007204735876fcd26e606fdc348b5d51c718efa39cd'),
        'Godot-License.txt': runtime.read('Glowferry-Windows/Godot-License.txt'),
        'Godot-Notices.txt': runtime.read('Glowferry-Windows/Godot-Notices.txt'),
        'Apache-2.0.txt': checked(Path('Apache-2.0.txt').read_bytes(), 'cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30'),
        'OpenSans-license.txt': checked(Path('OpenSans-license.txt').read_bytes(), '94d4b78643f99d7cfa872145b38da578299f401405ca5cba66a5c95bf13933b0'),
    }
output = Path('PocketParade-0.1.0-Windows-x86_64.zip')
with ZipFile(output, 'w') as archive:
    for name, data in sorted(files.items()):
        entry = ZipInfo('PocketParade-Windows/' + name, (2026, 12, 26, 12, 0, 0))
        entry.create_system = 3
        entry.external_attr = 0o100644 << 16
        archive.writestr(entry, data, compress_type=ZIP_DEFLATED, compresslevel=6)
with ZipFile(output) as archive:
    if archive.testzip() or len(archive.namelist()) != len(files):
        raise ValueError('Unexpected ZIP contents')
    for name, data in files.items():
        if archive.read('PocketParade-Windows/' + name) != data:
            raise ValueError(name)
digest = sha256(output.read_bytes()).hexdigest()
output.with_suffix('.zip.sha256').write_bytes(f'{digest}  {output.name}\n'.encode('ascii'))
print(output.stat().st_size, digest)
