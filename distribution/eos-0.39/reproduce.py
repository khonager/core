"""Replay the exact qualified 0.39 packages using only published release data."""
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
old_tar = check('Elemental-Crossing-v0.38-Linux.tar.gz','bc3090d9be1ad76df60865df95860a0dbfee0501282962b0f124c5cd30c3d992',328001555)
old_zip = check('Elemental-Crossing-v0.38-Windows.zip','904c6f0d60d94703d50e5595035f960db71cf3685dc08cf6e8464c8bb444a550',298332918)
patch = check('Elemental-Crossing-v0.38-to-v0.39.coredelta','a953270a87d16dd17b717cbc5073fa30d09f067017b268041d6d8e4ff88d3318',8339615)
credits = check('Elemental-Crossing-v0.39-Asset-Credits.txt','30abe3839440566b923e327bd16a16374ebcd3a63de64150afc46935c67c795d',3851)
notes = check('Elemental-Crossing-v0.39-LAB.md','719b20902d11ce92ce7e5087b72f0064eab0d97a33088dabd6121d15e6107e21',59425)
manifest = check('Elemental-Crossing-v0.39.delta.json','0cdfa2bc4e04ddbb55edd7623e3c04f86486bf76642eddbbf4fe6fb29d73f2e5',4403)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.38-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 345734024 and 0 < count <= 1000000)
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
verify(pack, 'f42e5c7b6c44139c8f0c8f12f810e86d8f6cc69ec377d4ddbe56cb56906d4359')
files = {'elemental.pck':pack,'ELEMENTAL-LAB.md':notes.read_bytes(),'Asset Credits.txt':credits.read_bytes()}
for platform in ['linux','windows']:
    spec = schema['platforms'][platform]
    with (tarfile.open(old_tar) if platform == 'linux' else zipfile.ZipFile(old_zip)) as old_archive:
        for item in spec['unchanged']:
            name = item['path']
            data = (old_archive.extractfile('Elemental-Crossing-v0.38-Linux/'+name).read() if platform=='linux'
                    else old_archive.read('Elemental-Crossing-v0.38-Windows/'+name))
            files[name] = verify(data, item['digest'][7:])

# Preserve original release headers including archive timestamps and permissions.
metadata = {
    '':1798418230, 'Asset Credits.txt':1798431453, 'Audio-Credits.txt':1798412638,
    'BOSS-DESIGN-NOTES.md':1798412638, 'ELEMENTAL-LAB.md':1798431453,
    'LICENSE':1798412638, 'TRAVELER-CREDITS.txt':1798412638,
    'elemental':1798384884, 'elemental.pck':1798431453, 'launch.sh':1798412638,
}
folder = 'Elemental-Crossing-v0.39-Linux'
with gzip.GzipFile(filename=folder+'.tar.gz',mode='wb',compresslevel=5,mtime=1798431615) as gz:
    with tarfile.open(fileobj=gz, mode='w',format=tarfile.USTAR_FORMAT) as tar:
        for name,time in metadata.items():
            hdr = tarfile.TarInfo(folder+'/'+name)
            hdr.uid = hdr.gid = 0
            hdr.mtime = time
            hdr.mode = 0o755 if name in ('','elemental','launch.sh') else 0o644
            if name:
                hdr.size = len(files[name])
            else:
                hdr.type = tarfile.DIRTYPE
            tar.addfile(hdr, io.BytesIO(files[name]) if name else None)

folder = 'Elemental-Crossing-v0.39-Windows'
with zipfile.ZipFile(folder+'.zip','w') as archive:
    for name in ['elemental.pck','ELEMENTAL-LAB.md','elemental.exe','BOSS-DESIGN-NOTES.md',
                 'TRAVELER-CREDITS.txt','Asset Credits.txt','Audio-Credits.txt','LICENSE']:
        sec = 34 if name in ('elemental.pck','ELEMENTAL-LAB.md','Asset Credits.txt') else 32
        hdr = zipfile.ZipInfo(folder+'/'+name,(2026,12,28,5,17,34) if sec == 34 else (2026,12,28,4,19,32))
        hdr.external_attr = 2175008768
        archive.writestr(hdr,files[name],compress_type=zipfile.ZIP_DEFLATED,compresslevel=5)

linux = check('Elemental-Crossing-v0.39-Linux.tar.gz', '2d99fc83c5cfd7cb0dc9f84951b31c24b12daaf0391bada5ec34edaadda1de20', 339197227)
windows = check('Elemental-Crossing-v0.39-Windows.zip', 'd849baeda5e2c464b66b4957e6fed4de7dff3a9444d8f5803b9afe1a42a67e58', 309528853)
# 0.38.1 corrected the Linux packaging only. Reuse exactly the same patch.
alt = json.loads(manifest.read_text())
alt['base_tag'] = 'elemental-0.38.1-dev.1'
alt['base_version'] = '0.38.1'
alt['platforms'].pop('windows')
alt['platforms']['linux']['base_archive'] = dict(path='Elemental-Crossing-v0.38.1-Linux.tar.gz',size=328000949,digest='sha256:ee61c6e50b836f74b332c8197695a41877ca172c74f01e2d7e34e4692011d2fd')
alt['platforms']['linux']['target_archive'] = dict(path=linux.name,size=339197227,digest='sha256:2d99fc83c5cfd7cb0dc9f84951b31c24b12daaf0391bada5ec34edaadda1de20')
altpatch = Path('Elemental-Crossing-v0.38.1-to-v0.39.coredelta')
altpatch.write_bytes(patch.read_bytes())
alt['patch']['asset'] = altpatch.name
altpatch.with_suffix('.delta.json').write_text(json.dumps(alt,indent=2)+'\n')
