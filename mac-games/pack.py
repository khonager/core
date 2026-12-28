"""Repack the public Witness preview's Godot 4.6.3 resources for desktop.
Only the exported sparse pack is read. No Android libraries or user files.
"""
import hashlib
from pathlib import Path
import struct
import zipfile


def require(condition):
    if not condition:
        raise ValueError('Unexpected public Witness preview payload')


def convert(archive, target, *, test_only=False):
    require(archive.stat().st_size == 32392366)
    require(hashlib.sha256(archive.read_bytes()).hexdigest() ==
            '10d5517f1b709bead4434752fba4a536de4bf8d5cf0921560870d62b620b0bf8')
    with zipfile.ZipFile(archive) as src:
        require(len(set(src.namelist())) == len(src.infolist()))
        index = src.read('assets/assets.sparsepck')
        require(len(index) == 15396 and struct.unpack_from('<4sIIIIIQQ', index) ==
                (b'GDPC', 3, 4, 6, 3, 6, 0, 104))
        require(index[40:104] == bytes(64))
        count, = struct.unpack_from('<I', index, 104)
        require(count == 190)
        pos = 108
        files = {}
        for _ in range(count):
            n, = struct.unpack_from('<I', index, pos)
            pos += 4
            require(0 < n <= 256 and n % 4 == 0)
            key = index[pos:pos+n].rstrip(b'\0').decode('ascii')
            pos += n
            require(not any(p in ('', '.', '..') for p in key.split('/')))
            require(not set(':\\\0').intersection(key) and key not in files)
            off, size, checksum, flags = struct.unpack_from('<QQ16sI', index, pos)
            pos += 36
            require(off == flags == 0 and src.getinfo('assets/' + key).file_size == size <= 32 << 20)
            data = src.read('assets/' + key)
            require(hashlib.md5(data).digest() == checksum)  # Standard Godot file table.
            files[key] = data
        require(pos == len(index) and 'project.binary' in files and 'override.cfg' not in files)
    files['override.cfg'] = b'''[application]
config/name="Gram Witness"
config/use_custom_user_dir=true
config/custom_user_dir_name="org.khonager.gramwitness"
[xr]
openxr/enabled=false
[rendering]
renderer/rendering_method="gl_compatibility"
'''
    # Only an independently signed, disposable CI copy gets the input driver.
    if test_only:
        files['override.cfg'] += b'[autoload]\nWitnessCheck="*res://witness_check.gd"\n'
        files['witness_check.gd'] = Path(__file__).with_name('test.gd').read_bytes()
    with target.open('xb') as out:
        out.write(struct.pack('<4sIIIIIQQ', b'GDPC', 3, 4, 6, 3, 2, 112, 0))
        out.write(bytes(72))
        directory = bytearray(struct.pack('<I', len(files)))
        for name, data in files.items():
            key = name.encode('ascii')
            key += bytes(-len(key) % 4)
            directory.extend(struct.pack('<I', len(key)) + key)
            directory.extend(struct.pack('<QQ16sI', out.tell() - 112, len(data),
                                         hashlib.md5(data).digest(), 0))
            out.write(data)
            out.write(bytes(-len(data) % 16))
        offset = out.tell()
        out.write(directory)
        out.seek(32)
        out.write(struct.pack('<Q', offset))


if __name__ == '__main__':
    import sys
    convert(Path(sys.argv[1]), Path(sys.argv[2]))
