"""Replay the exact qualified 0.42 packages using only published release data."""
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

old_tar = check('Elemental-Crossing-v0.41-Linux.tar.gz','aa20d26c969b3e47633401c44387dded64454aeea0dfca26fc3f090c95d4cc42',342452939)
old_zip = check('Elemental-Crossing-v0.41-Windows.zip','40670b4879fa123038f14fe96679940b6bb3b035ddefed967f6479ff45967720',312800403)
patch = check('Elemental-Crossing-v0.41-to-v0.42.coredelta','750812709ee84edbd6c80977f479d338ffe3d1e7531821b3b3efc45bb4bfca3d',900679)
manifest = check('Elemental-Crossing-v0.42.delta.json','7444b9c7dbc70a8f1e16633205f956f87afcaafcb76b9091768c09a27cb81385',4152)
notes = check('Elemental-Crossing-v0.42-LAB.md','eff258d98143d09703d7ef4bb78eb5135376f726a60831cb00d0160cb575bf07',64319)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.41-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 349718092 and 0 < count <= 100000)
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
verify(pack, '467cbb0f2da2d2d94e370d742d4207aa844fb5d20849b7f1764024db5f715a65')

def payload(entry):
    if entry.endswith('/elemental.pck'):
        return io.BytesIO(pack)
    if entry.endswith('/ELEMENTAL-LAB.md'):
        return notes.open('rb')
    return None


# Keep validated member order, permissions, timestamps and ZIP metadata.
# The Linux client accepts strict USTAR with no links or PAX headers.
oldprefix = 'Elemental-Crossing-v0.41'
newprefix = 'Elemental-Crossing-v0.42'
with tarfile.open(old_tar, 'r|gz') as src, open('Elemental-Crossing-v0.42-Linux.tar.gz', 'xb') as raw, \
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
check('Elemental-Crossing-v0.42-Linux.tar.gz','509d8f01f36c2b67c712335e5cc7fcbeb20d7cd041c7da65dba21dd0d1a7b5d2',342466313)

with zipfile.ZipFile(old_zip) as src, zipfile.ZipFile('Elemental-Crossing-v0.42-Windows.zip', 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out:
    for item in src.infolist():
        require(item.filename.startswith(oldprefix+'-Windows'))
        n = copy.copy(item)
        n.filename = item.filename.replace(oldprefix, newprefix, 1)
        if item.is_dir():
            out.writestr(n, b'')
            continue
        with (payload(item.filename) or src.open(item)) as stream, out.open(n, 'w') as dest:
            shutil.copyfileobj(stream, dest, 1 << 20)
check('Elemental-Crossing-v0.42-Windows.zip','1da47c46783f48533bc83d9753c1d629907c435c09f3234b3b8eb36c1beaace9',312813094)
