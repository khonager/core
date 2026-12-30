"""Rebuild the three full 0.5.8 downloads from hash-pinned public binaries.
The zstd inputs are for packaging only. The seven Linux delta files are individually checked before upload.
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

dist = Path('distribution/0.5.8')
out = Path('out')
out.mkdir()
name = 'ShadowStrikeArena'
base = name + '-0.5.8-'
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


verified(dist/'pack.zst','e632a0a4c1bbedabc23dca4af1b7be4a90fcd807b354fa8aee5c485574894d73')
verified(dist/'mac-run.zst','2b5d840af7fbd991fdb8d41557028af66a40a579e873c0aa36d0e0f3aa7f829e')
with zipfile.ZipFile(verified(dist/'resources.zip','8ada0c1b689f7df3589f3fe62f415963e2844b93fd0e0553c1fb845bf26f5c0a')) as support:
    def resources(prefix):
        return {p: support.read(p) for p in support.namelist() if p.startswith(prefix)}
    files, win, apple = resources(linux), resources(windows), resources(mac)

with tarfile.open(verified(Path('base.tar.gz'),'c5344edd5a907d06a8ea7b564ad074b411be76c1ab48f41333eb967e8749327f')) as src:
    payload = restore(src.extractfile(linux+pack).read(),'pack','e2965dc8cbaa3715823b6f96227efc0b336b3e92b4c60a244b1c6874f2de1a27')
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
with zipfile.ZipFile(verified(Path('base.zip'),'d41b043de26a2275475aee922a877f55a6e05f69d3a095d536b668d7322a5e58')) as src:
    exe = windows+name+'.exe'
    win[exe] = src.read(exe)
    win[windows+pack] = payload
archive(base+'Windows-x86_64.zip',win)
del win
with zipfile.ZipFile(verified(Path('mac.zip'),'72d9d5df1759137eaa9ff513f3c65f450ea2cf2d4e5083cb5456af8588e0bc68')) as src:
    exe = mac+'MacOS/'+name
    apple[exe] = restore(src.read(exe),'mac-run','8388924f4833c199bd17550cfe39a4121589252220b7c2574e73c0f8c6f7d0f6')
    apple[mac+'Resources/'+pack] = payload
archive(base+'macOS-universal.zip',apple)
for member in sorted((dist/'delta').iterdir()):
    check(member.is_file() and not member.is_symlink() and member.suffix in {'.coredelta','.json'})
    (out/member.name).write_bytes(member.read_bytes())
manifest = json.loads(Path('distribution/shadow-strike-arena-0.5.8.json').read_bytes())
for n, data in manifest['assets'].items():
    check((out/n).stat().st_size == data['size'])
    verified(out/n,data['digest'].removeprefix('sha256:'))
    print('Verified', n)
