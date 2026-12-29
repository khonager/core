"""Replay the exact qualified 0.44 packages using only published release data."""
import gzip, hashlib, json, struct, tarfile, zipfile, zlib
from pathlib import Path

def require(ok):
    if not ok:
        raise ValueError('Release verification failed')

def check(path, digest, size):
    path = Path(path)
    with path.open('rb') as f:
        result = hashlib.file_digest(f, 'sha256').hexdigest()
    print(path, path.stat().st_size, result, flush=True)
    require(path.stat().st_size == size and result == digest)
    return path

def verify(data, digest):
    require(hashlib.sha256(data).hexdigest() == digest)
    return data

print('zlib', zlib.ZLIB_RUNTIME_VERSION, flush=True)
import copy, io, shutil

old_tar = check('Elemental-Crossing-v0.43-Linux.tar.gz','f3aa7843933e5b60d581e1f14f8f06afdf7a663a6de435aa8512dae76a474571',342477594)
old_zip = check('Elemental-Crossing-v0.43-Windows.zip','aec8c15274f93c521fd40233840714b975dde6bf5247cb807f8420968824f3f7',312824659)
patch = check('Elemental-Crossing-v0.43-to-v0.44.coredelta','119db44f5c72253e6861a861204d821340a64fe1ff33a0993747537a7b5ca936',170654)
manifest = check('Elemental-Crossing-v0.44.delta.json','eeb9686d025eee900fdc63635440e2405d772a111d45efce80b7c4c396233a32',4152)
notes = check('Elemental-Crossing-v0.44-LAB.md','6a263aa6ba51e74f2da76ae126a8e1669b8907cd029f4bceb4602be40e2af857',65899)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.43-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 349764776 and 0 < count <= 100000)
    require(base_sha.hex() == schema['base_pck']['digest'][7:])
    require(target_sha.hex() == schema['target_pck']['digest'][7:])
    pack = bytearray()
    for _ in range(count):
        code = stream.read(1)
        if code == b'\x00':
            offset, length = struct.unpack('<QQ',stream.read(16))
            require(0 < length <= after-len(pack) and offset + length <= len(old))
            pack.extend(memoryview(old)[offset:offset+length])
        else:
            require(code == b'\x01')
            length, = struct.unpack('<Q',stream.read(8))
            require(0 < length <= after-len(pack))
            pack.extend(stream.read(length))
    require(not stream.read(1) and len(pack) == after)
del old
verify(pack, 'fe458115c2abe1e73c434546ba52302e7be0b4ddbab0c6959a7bc7e1ffa9e1fe')

def payload(entry):
    if entry.endswith('/elemental.pck'):
        return io.BytesIO(pack)
    if entry.endswith('/ELEMENTAL-LAB.md'):
        return notes.open('rb')
    return None


# Keep validated member order, permissions, timestamps and ZIP metadata.
# The Linux client accepts strict USTAR with no links or PAX headers.
oldprefix = 'Elemental-Crossing-v0.43'
newprefix = 'Elemental-Crossing-v0.44'
with tarfile.open(old_tar, 'r|gz') as src, open('Elemental-Crossing-v0.44-Linux.tar.gz', 'xb') as raw, \
        gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0, compresslevel=6) as gz, \
        tarfile.open(fileobj=gz, mode='w|', format=tarfile.USTAR_FORMAT) as out:
    for item in src:
        require(item.isdir() or item.isfile())
        require(not item.issparse() and item.name.startswith(oldprefix+'-Linux'))
        n = copy.copy(item)
        n.name = item.name.replace(oldprefix, newprefix, 1)
        n.mtime = int(item.mtime)
        n.pax_headers = {}
        n.uid = n.gid = 0
        n.uname = n.gname = ''
        if n.isdir():
            out.addfile(n)
            continue
        f = payload(item.name)
        if f:
            n.size = len(pack) if item.name.endswith('/elemental.pck') else notes.stat().st_size
        with f or src.extractfile(item) as stream:
            out.addfile(n, stream)
check('Elemental-Crossing-v0.44-Linux.tar.gz','d664669ff647bce85d2c4cd388c3e4cfb2bac8c0e186a81675d35a7c72c34880',342512111)

with zipfile.ZipFile(old_zip) as src, zipfile.ZipFile('Elemental-Crossing-v0.44-Windows.zip', 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out:
    for item in src.infolist():
        require(item.filename.startswith(oldprefix+'-Windows'))
        n = copy.copy(item)
        n.filename = item.filename.replace(oldprefix, newprefix, 1)
        if item.is_dir():
            out.writestr(n, b'')
            continue
        with (payload(item.filename) or src.open(item)) as stream, out.open(n, 'w') as dest:
            shutil.copyfileobj(stream, dest, 1 << 20)
check('Elemental-Crossing-v0.44-Windows.zip','069ff5b91121da592776b87e2eb5fa222b06fcefb8e747515fcaf4dfc836c014',312859691)
