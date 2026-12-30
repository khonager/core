"""Rebuild the three full 0.5.9 downloads from hash-pinned public binaries.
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

dist = Path('distribution/0.5.9')
out = Path('out')
out.mkdir()
name = 'ShadowStrikeArena'
base = name + '-0.5.9-'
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


verified(dist/'pack.zst','4394c175da4616c0877db867936a1ba15e09e9d228503538108783ba398b9c5c')
verified(dist/'mac-run.zst','05f8e873552b58ce8ef06b365ce2bfd35cd663fa526f4587b3bcbadbcd74f6fe')
with zipfile.ZipFile(verified(dist/'resources.zip','98a0e47b0bc71d653fa5c88a1175b199b675056c12560a46ef34365883f04658')) as support:
    def resources(prefix):
        return {p: support.read(p) for p in support.namelist() if p.startswith(prefix)}
    files, win, apple = resources(linux), resources(windows), resources(mac)
    # Match Core's required Windows guide inventory. Keep all packaged code intact.
    for guide in ('APPLE.md', 'ANDROID.md'):
        win[windows+guide] = files[linux+guide].replace(b'This Linux archive', b'This Windows archive')

with tarfile.open(verified(Path('base.tar.gz'),'576e57b95eaeef2b7eca0a3f8b62a124ba303ddfcda5aae8e9ccadc0d8a6dabe')) as src:
    payload = restore(src.extractfile(linux+pack).read(),'pack','18cbc362f323ec511833452f2e60fc9b34f1c8f99f71e265459b6bd3c1ffb916')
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
with zipfile.ZipFile(verified(Path('base.zip'),'5fc437035b59598ff025f6bffc890d2039fdb13d5ff140ade8a0f79f73afd6ea')) as src:
    exe = windows+name+'.exe'
    win[exe] = src.read(exe)
    win[windows+pack] = payload
archive(base+'Windows-x86_64.zip',win)
del win
with zipfile.ZipFile(verified(Path('mac.zip'),'240f99253ed43b0373c7563881c2859aeb089a6edf62ec87dfacf98a33bb81e3')) as src:
    exe = mac+'MacOS/'+name
    apple[exe] = restore(src.read(exe),'mac-run','444999be5f321671638d7dfe944ca593eea0ef24486f5d7787ac33ecfed64cba')
    apple[mac+'Resources/'+pack] = payload
archive(base+'macOS-universal.zip',apple)
for member in sorted((dist/'delta').iterdir()):
    check(member.is_file() and not member.is_symlink() and member.suffix in {'.coredelta','.json'})
    (out/member.name).write_bytes(member.read_bytes())
manifest = json.loads(Path('distribution/shadow-strike-arena-0.5.9.json').read_bytes())
for n, data in manifest['assets'].items():
    check((out/n).stat().st_size == data['size'])
    verified(out/n,data['digest'].removeprefix('sha256:'))
    print('Verified', n)

check(manifest['protocol']==8 and manifest['version']=='0.5.9' and manifest['channel']=='development')
check(len(manifest['assets'])==10 and set(manifest['assets'])=={p.name for p in out.iterdir()})
