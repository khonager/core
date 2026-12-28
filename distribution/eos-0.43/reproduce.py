"""Replay the exact qualified 0.43 packages using only published release data."""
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

old_tar = check('Elemental-Crossing-v0.42-Linux.tar.gz','509d8f01f36c2b67c712335e5cc7fcbeb20d7cd041c7da65dba21dd0d1a7b5d2',342466313)
old_zip = check('Elemental-Crossing-v0.42-Windows.zip','1da47c46783f48533bc83d9753c1d629907c435c09f3234b3b8eb36c1beaace9',312813094)
patch = check('Elemental-Crossing-v0.42-to-v0.43.coredelta','0530e48b980127d0b4b69e7eb11d1ef9c5ed7035df701a10bcb67ffa16b5265f',333960)
manifest = check('Elemental-Crossing-v0.43.delta.json','3a10e47552f7358c0013f75ad0d25fbe8443543df977c2293d000b4901f87b47',4152)
notes = check('Elemental-Crossing-v0.43-LAB.md','9f383209e03f7b3242c9781d3d3e8958c305190f061c0d88694768e84c8cd6c3',64959)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.42-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 349729856 and 0 < count <= 100000)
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
verify(pack, 'faf71bec8489e11ce8318773d6415e1e65a903ea035c9538f26d579b3e3a76c5')

def payload(entry):
    if entry.endswith('/elemental.pck'):
        return io.BytesIO(pack)
    if entry.endswith('/ELEMENTAL-LAB.md'):
        return notes.open('rb')
    return None


# Keep validated member order, permissions, timestamps and ZIP metadata.
# The Linux client accepts strict USTAR with no links or PAX headers.
oldprefix = 'Elemental-Crossing-v0.42'
newprefix = 'Elemental-Crossing-v0.43'
with tarfile.open(old_tar, 'r|gz') as src, open('Elemental-Crossing-v0.43-Linux.tar.gz', 'xb') as raw, \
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
check('Elemental-Crossing-v0.43-Linux.tar.gz','f3aa7843933e5b60d581e1f14f8f06afdf7a663a6de435aa8512dae76a474571',342477594)

with zipfile.ZipFile(old_zip) as src, zipfile.ZipFile('Elemental-Crossing-v0.43-Windows.zip', 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out:
    for item in src.infolist():
        require(item.filename.startswith(oldprefix+'-Windows'))
        n = copy.copy(item)
        n.filename = item.filename.replace(oldprefix, newprefix, 1)
        if item.is_dir():
            out.writestr(n, b'')
            continue
        with (payload(item.filename) or src.open(item)) as stream, out.open(n, 'w') as dest:
            shutil.copyfileobj(stream, dest, 1 << 20)
check('Elemental-Crossing-v0.43-Windows.zip','aec8c15274f93c521fd40233840714b975dde6bf5247cb807f8420968824f3f7',312824659)
