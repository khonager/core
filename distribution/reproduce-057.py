"""Rebuild the three full 0.5.7 downloads from hash-pinned public binaries.
The zstd inputs are for packaging only. Clients receive complete archives.
"""
import gzip
import hashlib
import io
import json
from pathlib import Path
import stat
import subprocess
import tarfile
import tempfile
import zipfile

dist = Path('distribution/0.5.7')
out = Path('out')
out.mkdir()
name = 'ShadowStrikeArena'
base = name + '-0.5.7-'
linux, windows, mac = name+'-Linux/', name+'-Windows/', name+'.app/Contents/'
pack = name+'.pck'


def check(ok):
    if not ok:
        raise ValueError('Unexpected distribution input')


def verified(path, expected):
    check(hashlib.sha256(path.read_bytes()).hexdigest() == expected)
    return path


def restore(old, part, expected):
    with tempfile.TemporaryDirectory() as work:
        original, new = Path(work)/'base', Path(work)/'result'
        original.write_bytes(old)
        subprocess.run(['zstd', '-q', '-d', '--patch-from='+str(original), '--long=28',
                        str(dist/(part+'.zst')), '-o', new], check=True)
        return verified(new, expected).read_bytes()


def archive(path, members):
    with zipfile.ZipFile(out / path, 'x') as dest:
        for n, data in sorted(members.items()):
            entry = zipfile.ZipInfo(n)
            entry.create_system = 3
            executable = '/MacOS/' in n or n.endswith('.exe')
            entry.external_attr = (stat.S_IFREG | (0o755 if executable else 0o644)) << 16
            dest.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)


verified(dist/'pack.zst','4ce176c9affae38b6674d4df07b7130e3314ee0bd2edca6e8a1da21cd8432a67')
verified(dist/'mac-run.zst','5c9ba8aac66aa9072e7996b8d1a66ea7828642d817edef1a98a5d8cd718797c2')
with zipfile.ZipFile(verified(dist/'resources.zip','4a6b193b80df97ed5afd780f452ab05c52c0853e439e0bb95d78fed4197ac333')) as support:
    def resources(prefix):
        return {p: support.read(p) for p in support.namelist() if p.startswith(prefix)}
    files, win, apple = resources(linux), resources(windows), resources(mac)

with tarfile.open(verified(Path('base.tar.gz'),'f6e704cc55145a4ff1321069224c604a76ffa4faa88276e600f53824865441ef')) as src:
    payload = restore(src.extractfile(linux+pack).read(),'pack','7557b4c3f54611d1d30a7e4b2e0ab0ca4d4ccc64461b8617c8d65278a0fa6934')
    runner = linux + name + '.x86_64'
    files[runner] = src.extractfile(runner).read()
    files[linux+pack] = payload
with (out/(base+'Linux-x86_64.tar.gz')).open('xb') as dest, gzip.GzipFile(filename='',mode='wb',fileobj=dest,mtime=0,compresslevel=6) as stream, tarfile.open(fileobj=stream,mode='w|') as tar:
    root = tarfile.TarInfo(linux)
    root.type, root.mode = tarfile.DIRTYPE, 0o755
    tar.addfile(root)
    for n, body in sorted(files.items()):
        item = tarfile.TarInfo(n)
        item.size = len(body)
        item.mode = 0o755 if n == runner else 0o644
        tar.addfile(item, io.BytesIO(body))
del files
with zipfile.ZipFile(verified(Path('base.zip'),'0887db1c08b5276ec0e01aa27f8f951ccd305f8f0880a75022d07d7b30876bf5')) as src:
    exe = windows+name+'.exe'
    win[exe] = src.read(exe)
    win[windows+pack] = payload
archive(base+'Windows-x86_64.zip',win)
del win
with zipfile.ZipFile(verified(Path('mac.zip'),'0f010175b71d2648d175a6756ca0779706729ac776d7fbc1831afcada3612124')) as src:
    exe = mac+'MacOS/'+name
    apple[exe] = restore(src.read(exe),'mac-run','29acc3ac7c6c3f641943c8c2c15f27458680189188cbb8f95161e4c54921598f')
    apple[mac+'Resources/'+pack] = payload
archive(base+'macOS-universal.zip',apple)
manifest = json.loads(Path('distribution/shadow-strike-arena-0.5.7.json').read_bytes())
for n, data in manifest['assets'].items():
    check((out/n).stat().st_size == data['size'])
    verified(out/n,data['digest'].removeprefix('sha256:'))
    print('Verified', n)

