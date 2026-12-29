"""Reproduce the approved desktop packages from published 0.5.5 and verified COREDEL1 files."""
import gzip
import hashlib
import io
import json
from pathlib import Path
import struct
import tarfile
import zipfile

delta = Path('distribution/0.5.6')
out = Path('out')
out.mkdir(exist_ok=True)

def require(ok):
    if not ok:
        raise ValueError("Package verification failed")

def sha(data):
    return hashlib.sha256(data).hexdigest()

def check(data, receipt):
    require(len(data) == receipt['size'] and 'sha256:' + sha(data) == receipt['digest'])

def apply(original, patch):
    data = io.BytesIO(gzip.decompress(patch))
    magic, size, goal, a, b, count = struct.unpack('<8sQQ32s32sI', data.read(92))
    require(magic == b'COREDEL1' and size == len(original) and sha(original) == a.hex())
    require(0 < count <= 200000 and 0 < goal <= 8388608)
    output = bytearray()
    for _ in range(count):
        opcode = data.read(1)
        if opcode == b'\x00':
            start, n = struct.unpack('<QQ', data.read(16))
            require(start + n <= size)
            block = original[start:start+n]
        else:
            require(opcode == b'\x01')
            n, = struct.unpack('<Q', data.read(8))
            require(n <= goal)
            block = data.read(n)
        require(n > 0 and len(block) == n and len(output) + n <= goal)
        output.extend(block)
    require(len(output) == goal and not data.read(1) and sha(output) == b.hex())
    return bytes(output)

manifest = 'shadow-strike-arena.delta.json'
raw = (delta / manifest).read_bytes()
require(sha(raw) == 'ef7ac16cbf619edf5beb7234e3adb2097c4fae6ee0462a43936e020fe32fceaa')
(out / manifest).write_bytes(raw)
info = json.loads(raw)
check(Path('base.tar.gz').read_bytes(), info['base'])
require(sha(Path('base.zip').read_bytes()) == 'a2e719374672f597da973ffeb78ac34efe906dccdc606455422f46b964341150')
files = {}
with tarfile.open('base.tar.gz') as archive:
    for i, entry in enumerate(info['files']):
        path = entry['path']
        require(path.startswith('ShadowStrikeArena-Linux/') and path.count('/') == 1)
        require(archive.getmember(path).isfile())
        body = archive.extractfile(path).read()
        check(body, entry['base'])
        if 'patch' in entry:
            name = f'shadow-strike-arena-{i}.coredelta'
            data = (delta / name).read_bytes()
            check(data, entry['patch'])
            body = apply(body, data)
            (out / name).write_bytes(data)
        check(body, entry['target'])
        files[path.split('/')[1]] = body
require(len(files) == 14 and sha(files['ShadowStrikeArena.pck']) == 'c309bb685f8863736907347b78b4c103c95bce69c2d9c50280b8c3c8ff5853c5')

linux = out / 'ShadowStrikeArena-0.5.6-Linux-x86_64.tar.gz'
with linux.open('wb') as dest, gzip.GzipFile(filename='',mode='wb',fileobj=dest,mtime=0,compresslevel=6) as stream, tarfile.open(fileobj=stream,mode='w|',format=tarfile.USTAR_FORMAT) as tar:
    root = tarfile.TarInfo('ShadowStrikeArena-Linux/')
    root.type = tarfile.DIRTYPE
    root.mode = 0o755
    tar.addfile(root)
    for name, body in sorted(files.items()):
        entry = tarfile.TarInfo(root.name + name)
        entry.size = len(body)
        entry.mode = 0o755 if name == 'ShadowStrikeArena.x86_64' else 0o644
        tar.addfile(entry, io.BytesIO(body))
check(linux.read_bytes(), info['target'])

del files['ShadowStrikeArena.x86_64'], files['TEST.md']
files['APPLE.md'] = files['APPLE.md'].replace(b'This Linux archive', b'This Windows archive')
with zipfile.ZipFile('base.zip') as original:
    runner = original.read('ShadowStrikeArena-Windows/ShadowStrikeArena.exe')
    require(sha(runner) == '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb')
    files['ShadowStrikeArena.exe'] = runner
windows = out / 'ShadowStrikeArena-0.5.6-Windows-x86_64.zip'
with zipfile.ZipFile(windows,'w') as zipout:
    for name, body in sorted(files.items()):
        entry = zipfile.ZipInfo('ShadowStrikeArena-Windows/' + name)
        entry.create_system = 3
        entry.external_attr = (0o100755 if name == 'ShadowStrikeArena.exe' else 0o100644) << 16
        zipout.writestr(entry, body, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
for asset in sorted(out.iterdir()):
    print(sha(asset.read_bytes()), asset.name, sep='  ')
