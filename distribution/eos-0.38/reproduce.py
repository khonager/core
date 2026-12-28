"""Replay the exact qualified 0.38 packages using only published release data."""
import gzip, hashlib, io, json, struct, tarfile, zipfile, zlib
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
old_tar = check('Elemental-Crossing-v0.37-Linux.tar.gz','cd7dede476e684e50f93be89b409b37fa17424552541d70d82bcdbe0d727576a',327030571)
old_zip = check('Elemental-Crossing-v0.37-Windows.zip','fe1769b8ae2dbf343d571e8c1943659a14d808ddfe0187542db14821750c5e00',297374460)
patch = check('Elemental-Crossing-v0.37-to-v0.38.coredelta', 'c450dbaff2e300518348bf6cd2aef1c52860d8354efeb2ff58a755f284c16c75', 313939)
credits = check('Elemental-Crossing-v0.38-Asset-Credits.txt', 'eb19a701604b68e883e3a255d657414ea3f01b7d584818d14241b22ef81654f7', 3539)
notes = check('Elemental-Crossing-v0.38-LAB.md', '073420c9181f7802daa8669cf14aab124204804b21d91861ed7758041e012fcc', 58067)
manifest = check('Elemental-Crossing-v0.38.delta.json', 'b9ff852dce61db0c20c0ed07b868b2b11d34c523957812a2245bdd928f79d574', 4402)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.37-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 334235112 and 0 < count <= 1000000)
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
verify(pack, '2dbe4530872775594ee21b220cc4a67c4d46d623d77f939ed4fb8c05a54221b2')
files = {'elemental.pck':pack,'ELEMENTAL-LAB.md':notes.read_bytes(),'Asset Credits.txt':credits.read_bytes()}
for platform in ['linux','windows']:
    spec = schema['platforms'][platform]
    with (tarfile.open(old_tar) if platform == 'linux' else zipfile.ZipFile(old_zip)) as old_archive:
        for item in spec['unchanged']:
            name = item['path']
            data = (old_archive.extractfile('Elemental-Crossing-v0.37-Linux/'+name).read() if platform=='linux'
                    else old_archive.read('Elemental-Crossing-v0.37-Windows/'+name))
            files[name] = verify(data, item['digest'][7:])

# Preserve original release headers including archive timestamps and permissions.
metadata = {
    '':1798418230.0, 'Asset Credits.txt':1798427973.610014, 'Audio-Credits.txt':1798412638.0,
    'BOSS-DESIGN-NOTES.md':1798412638.0, 'ELEMENTAL-LAB.md':1798427973.6098678,
    'LICENSE':1798412638.0, 'TRAVELER-CREDITS.txt':1798412638.0,
    'elemental':1798384884.0, 'elemental.pck':1798427973.5042048, 'launch.sh':1798412638.0,
}
folder = 'Elemental-Crossing-v0.38-Linux'
with gzip.GzipFile(filename=folder+'.tar.gz',mode='wb',compresslevel=5,mtime=1798427975) as gz:
    with tarfile.open(fileobj=gz, mode='w',format=tarfile.PAX_FORMAT) as tar:
        for name,time in metadata.items():
            hdr = tarfile.TarInfo(folder+'/'+name)
            hdr.uid = hdr.gid = 1000
            hdr.uname = hdr.gname = 'agent'
            hdr.mtime = time
            hdr.mode = 0o755 if name in ('','elemental','launch.sh') else 0o644
            if name:
                hdr.size = len(files[name])
            else:
                hdr.type = tarfile.DIRTYPE
            tar.addfile(hdr, io.BytesIO(files[name]) if name else None)

folder = 'Elemental-Crossing-v0.38-Windows'
with zipfile.ZipFile(folder+'.zip','w') as archive:
    for name in ['elemental.pck','ELEMENTAL-LAB.md','elemental.exe','BOSS-DESIGN-NOTES.md',
                 'TRAVELER-CREDITS.txt','Asset Credits.txt','Audio-Credits.txt','LICENSE']:
        sec = 34 if name in ('elemental.pck','ELEMENTAL-LAB.md','Asset Credits.txt') else 32
        hdr = zipfile.ZipInfo(folder+'/'+name,(2026,12,28,4,19,sec))
        hdr.external_attr = 2175008768
        archive.writestr(hdr,files[name],compress_type=zipfile.ZIP_DEFLATED,compresslevel=5)

check('Elemental-Crossing-v0.38-Linux.tar.gz', 'bc3090d9be1ad76df60865df95860a0dbfee0501282962b0f124c5cd30c3d992', 328001555)
check('Elemental-Crossing-v0.38-Windows.zip', '904c6f0d60d94703d50e5595035f960db71cf3685dc08cf6e8464c8bb444a550', 298332918)
