"""Replay the exact qualified 0.45 packages using only published release data."""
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

old_tar = check('Elemental-Crossing-v0.44-Linux.tar.gz','d664669ff647bce85d2c4cd388c3e4cfb2bac8c0e186a81675d35a7c72c34880',342512111)
old_zip = check('Elemental-Crossing-v0.44-Windows.zip','069ff5b91121da592776b87e2eb5fa222b06fcefb8e747515fcaf4dfc836c014',312859691)
patch = check('Elemental-Crossing-v0.44-to-v0.45.coredelta','dcd6bfd2a1705749cc6965944d32c2420e0155eb9103920b8041a39c2f5eaf38',281285)
manifest = check('Elemental-Crossing-v0.45.delta.json','c13d1deba0ab35668d0424d920269df9fe220e70bc4c51882a96c9dcd24bab68',4152)
notes = check('Elemental-Crossing-v0.45-LAB.md','62238ec0dd721e3bcbbee98fc7327f3f6bd5e40fbbb55547639355c6b76f75d4',66741)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.44-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 349783960 and 0 < count <= 100000)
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
verify(pack, 'f92e43c8c6ab44e32cb7b56ad3698f606ccfab0b656329ad7b2cb69d4c9a4772')

def payload(entry):
    if entry.endswith('/elemental.pck'):
        return io.BytesIO(pack)
    if entry.endswith('/ELEMENTAL-LAB.md'):
        return notes.open('rb')
    return None


# Keep validated member order, permissions, timestamps and ZIP metadata.
# The Linux client accepts strict USTAR with no links or PAX headers.
oldprefix = 'Elemental-Crossing-v0.44'
newprefix = 'Elemental-Crossing-v0.45'
with tarfile.open(old_tar, 'r|gz') as src, open('Elemental-Crossing-v0.45-Linux.tar.gz', 'xb') as raw, \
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
check('Elemental-Crossing-v0.45-Linux.tar.gz','6ca0c6f433ef5c9fa8ba0e05646bfd347a1d5de7c4a4478c18ee400227959ded',342530289)

with zipfile.ZipFile(old_zip) as src, zipfile.ZipFile('Elemental-Crossing-v0.45-Windows.zip', 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out:
    for item in src.infolist():
        require(item.filename.startswith(oldprefix+'-Windows'))
        n = copy.copy(item)
        n.filename = item.filename.replace(oldprefix, newprefix, 1)
        if item.is_dir():
            out.writestr(n, b'')
            continue
        with (payload(item.filename) or src.open(item)) as stream, out.open(n, 'w') as dest:
            shutil.copyfileobj(stream, dest, 1 << 20)
check('Elemental-Crossing-v0.45-Windows.zip','12b95d669cd188653d7bd4751cd1dc5836d3c3c6c687df737a3b18f4277b3783',312876938)
