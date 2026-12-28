"""Replay the exact qualified 0.40 packages using only published release data."""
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
import base64, subprocess

old_tar = check('Elemental-Crossing-v0.39-Linux.tar.gz','2d99fc83c5cfd7cb0dc9f84951b31c24b12daaf0391bada5ec34edaadda1de20',339197227)
old_zip = check('Elemental-Crossing-v0.39-Windows.zip','d849baeda5e2c464b66b4957e6fed4de7dff3a9444d8f5803b9afe1a42a67e58',309528853)
patch = check('Elemental-Crossing-v0.39-to-v0.40.coredelta','c4ec5ed2963bba2d77a40817bbb80baad9c3638f0f693dd11134aa45fa31fcff',1016287)
manifest = check('Elemental-Crossing-v0.40.delta.json','92afca9a4c97c770c7273870adfcff1a352bc0b45b80393106cfabe6289de0d4',4153)
notes = check('Elemental-Crossing-v0.40-LAB.md','b03d861a913f057674513b62e5bd41d3a5107b9f4fd78a7b6d9f23e334071309',61517)
schema = json.loads(manifest.read_text())
with tarfile.open(old_tar) as archive:
    old = archive.extractfile('Elemental-Crossing-v0.39-Linux/elemental.pck').read()
verify(old, schema['base_pck']['digest'][7:])
with gzip.open(patch,'rb') as stream:
    magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
    require(magic == b'COREDEL1' and before == len(old) and after == 345817028 and 0 < count <= 1000000)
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
verify(pack, '6944b7c2d7aed84a1466fcff315b057e01de157b1921952e6f59e8b25f61e27e')

for platform in ['linux', 'windows']:
    spec = schema['platforms'][platform]
    name = 'Linux' if platform == 'linux' else 'Windows'
    folder = Path('Elemental-Crossing-v0.40-'+name)
    folder.mkdir(mode=0o755)
    folder.chmod(0o755)
    files = {'elemental.pck':pack,'ELEMENTAL-LAB.md':notes.read_bytes()}
    with (tarfile.open(old_tar) if platform == 'linux' else zipfile.ZipFile(old_zip)) as source:
        for item in spec['unchanged']:
            file = item['path']
            require(Path(file).name == file and file not in ('','.','..'))
            key = 'Elemental-Crossing-v0.39-'+name+'/'+file
            raw = source.extractfile(key).read() if platform == 'linux' else source.read(key)
            files[file] = verify(raw, item['digest'][7:])
    for file, raw in files.items():
        target = folder / file
        target.write_bytes(raw)
        target.chmod(0o755 if file in ('elemental','launch.sh') else 0o644)

folder = 'Elemental-Crossing-v0.40-Linux'
with open(folder+'.tar.gz','xb') as out:
    with subprocess.Popen(['tar','--format=ustar','--sort=name','--mtime=@1798460000',
                           '--owner=0','--group=0','--numeric-owner','-cf','-',folder],stdout=subprocess.PIPE) as tar:
        subprocess.run(['gzip','-n','-6'],stdin=tar.stdout,stdout=out,check=True)
        require(tar.wait()==0)
check(folder+'.tar.gz','78fe5abdc0001a96d79dd16810c012d69939b78f4f16d0331b43124feab0a8d7',338429474)

# Rebuild the Windows ZIP using Info-ZIP and the exact qualified directory
# metadata (including the export time). Only file data is recompressed.
folder = 'Elemental-Crossing-v0.40-Windows'
headers, directory = json.loads(Path('windows-headers.json').read_text())
names = ['elemental.pck','ELEMENTAL-LAB.md','elemental.exe','BOSS-DESIGN-NOTES.md',
         'TRAVELER-CREDITS.txt','Asset Credits.txt','Audio-Credits.txt','LICENSE']
require(list(headers) == [folder+'/'+name for name in ['']+names])
subprocess.run(['zip','-q','-6','-X','compressed.zip',*[folder+'/'+x for x in names]],check=True)
with zipfile.ZipFile('compressed.zip') as z, open('compressed.zip','rb') as stream, open(folder+'.zip','xb') as out:
    for path, (length, raw) in headers.items():
        h = base64.b64decode(raw,validate=True)
        require(h[:4] == b'PK\x03\x04' and h[30:30+len(path)] == path.encode())
        out.write(h)
        if path.endswith('/'):
            require(length == 0)
            continue
        info = z.getinfo(path)
        require(info.compress_size == length and info.CRC == struct.unpack_from('<I',h,14)[0])
        stream.seek(info.header_offset)
        local = stream.read(30)
        stream.seek(sum(struct.unpack_from('<HH', local,26)), 1)
        while length:
            part = stream.read(min(length,1048576))
            require(len(part)>0)
            out.write(part)
            length -= len(part)
    out.write(base64.b64decode(directory,validate=True))
windows = check('Elemental-Crossing-v0.40-Windows.zip', '4a169cc9548b5edfcb54d6e53200e274d751d429e55c67ef250dc983f372e5e6', 308780675)
