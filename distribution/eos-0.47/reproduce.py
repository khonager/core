"""Replay the exact qualified 0.47 packages using only published release data."""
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

old_tar = check('Elemental-Crossing-v0.46-Linux.tar.gz','a8c181e19ed9641024640737c441652834e7e9820556fd7ee627b3b31070ddb0',342579338)
old_zip = check('Elemental-Crossing-v0.46-Windows.zip','071d38117ad584804dd80b0fada91ce990146c8db1015f549f98ce8898c9cc49',312929850)
patch = check('Elemental-Crossing-v0.46-to-v0.47.coredelta','ecc05c6202fb7ec7eecb6fbde888cfa0fcfa97615caf45600cdf1f998de54534',386022)
manifest = check('Elemental-Crossing-v0.47.delta.json','bcc28eb48b1a168144f6eb944bfa7bf47f24825031f6444d96b6928f735ca1e6',4152)
notes = check('Elemental-Crossing-v0.47-LAB.md','5ab7698686eb3d4f2dc1569a9d21c6a9d91d5ab8e2a75fc1208600e572b704e2',68629)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.46-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 349942660 and 0 < count <= 100000)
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
verify(pack, '051e7958bcf52cd21c91086b52bf559500ab794628480d88297d6ebc3b9d350c')

def payload(entry):
    if entry.endswith('/elemental.pck'):
        return io.BytesIO(pack)
    if entry.endswith('/ELEMENTAL-LAB.md'):
        return notes.open('rb')
    return None


# Keep validated member order, permissions, timestamps and ZIP metadata.
# The Linux client accepts strict USTAR with no links or PAX headers.
oldprefix = 'Elemental-Crossing-v0.46'
newprefix = 'Elemental-Crossing-v0.47'
with tarfile.open(old_tar, 'r|gz') as src, open('Elemental-Crossing-v0.47-Linux.tar.gz', 'xb') as raw, \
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
check('Elemental-Crossing-v0.47-Linux.tar.gz','f7acd5295a0970fa32a62f9436430016e637631eba2bd25fdbfe6310ea921729',342634279)

with zipfile.ZipFile(old_zip) as src, zipfile.ZipFile('Elemental-Crossing-v0.47-Windows.zip', 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out:
    for item in src.infolist():
        require(item.filename.startswith(oldprefix+'-Windows'))
        n = copy.copy(item)
        n.filename = item.filename.replace(oldprefix, newprefix, 1)
        if item.is_dir():
            out.writestr(n, b'')
            continue
        with (payload(item.filename) or src.open(item)) as stream, out.open(n, 'w') as dest:
            shutil.copyfileobj(stream, dest, 1 << 20)
check('Elemental-Crossing-v0.47-Windows.zip','9cff3435853fac5feaf34e59ce7c31315390a3671aaa5d86caf11f75f1b6fac1',312982892)
