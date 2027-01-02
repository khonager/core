"""Reconstruct only the compiled Development package from verified 0.6.19 binaries."""
from hashlib import sha256
from pathlib import Path
import json, lzma, os, struct, subprocess, sys, tarfile, zipfile

ROOT = Path(__file__).resolve().parent
OLD_LINUX = 'ebdd45a25f91873bd22ceefc20a3fb35b35cdc9cb996e68e7041f73e6da4b6a1'
OLD_WINDOWS = 'dae5b5c27cf38fc5afce4c5d306475931e9142c9560a7578b812fb62f1635a3e'
OLD_PACK = '0778d5a8f075f366865fa17743b368ce3b96f8df101c35dddcd2dc73825a7c69'
PREFIX = 'ShadowStrikeArena-0.6.20-'
STEP = 16384

def checked(b, digest, name):
    if sha256(b).hexdigest() != digest:
        raise ValueError('SHA-256 mismatch for ' + str(name))
    return b

def restore(old, patch, size):
    data = lzma.decompress(patch)
    count, = struct.unpack_from('<I', data)
    if count != (size + STEP - 1) // STEP:
        raise ValueError('Unexpected block count')
    pos = 4 + 4 * count
    out = bytearray()
    for off in struct.unpack_from('<%di' % count, data, 4):
        length = min(STEP, size - len(out))
        if off == -1:
            out.extend(data[pos:pos + length])
            pos += length
        elif 0 <= off <= len(old) - length:
            out.extend(old[off:off + length])
        else:
            raise ValueError('Invalid copy offset')
    if pos != len(data) or len(out) != size:
        raise ValueError('Trailing or truncated data')
    return bytes(out)

def assemble(platform, linux, windows, out):
    os.umask(0o022)
    spec = json.loads((ROOT / 'inventory.json').read_bytes())
    if platform not in ('Linux', 'Windows') or spec['original'] != OLD_PACK:
        raise ValueError('Unexpected platform or pack')
    checked(linux.read_bytes(), OLD_LINUX, linux)
    checked(windows.read_bytes(), OLD_WINDOWS, windows)
    patch = checked((ROOT / 'pack.xz').read_bytes(), spec['delta'], 'pack.xz')
    out.mkdir()
    with tarfile.open(linux, 'r:gz') as a, zipfile.ZipFile(windows) as b:
        files = [p.name for p in a if p.isfile()] + b.namelist()
        if len(files) != 32 or sorted(files) != sorted(spec['files']):
            raise ValueError('Inventory changed')
        old = checked(b.read('ShadowStrikeArena-Windows/ShadowStrikeArena.pck'), OLD_PACK, 'Windows pack')
        checked(a.extractfile('ShadowStrikeArena-Linux/ShadowStrikeArena.pck').read(), OLD_PACK, 'Linux pack')
        new = checked(restore(old, patch, spec['bytes']), spec['current'], 'new pack')
        for rel in sorted(files):
            win = rel.startswith('ShadowStrikeArena-Windows/')
            if not win and platform == 'Windows':
                continue
            if rel.endswith('/ShadowStrikeArena.pck'):
                data = new
            elif rel.endswith('/PLAY.md'):
                data = (ROOT / ('Windows.md' if win else 'Linux.md')).read_bytes()
            else:
                data = b.read(rel) if win else a.extractfile(rel).read()
            row = spec['files'][rel]
            checked(data, row['sha256'], rel)
            if len(data) != row['size']:
                raise ValueError('Size mismatch for ' + rel)
            dest = out / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
            dest.chmod(0o755 if rel.endswith('.x86_64') else 0o644)
    if platform == 'Linux':
        archive = out / (PREFIX + 'Linux-x86_64.tar.gz')
        subprocess.run(['bash', str(ROOT / 'pack.sh'), str(out), str(archive)], check=True)
        with zipfile.ZipFile(out / (PREFIX + 'Windows-x86_64.zip'), 'w') as z:
            for rel in sorted(files):
                if rel.startswith('ShadowStrikeArena-Windows/'):
                    info = zipfile.ZipInfo(rel, (2026, 1, 1, 0, 0, 0))
                    info.create_system = 0
                    info.external_attr = 0o100644 << 16
                    z.writestr(info, (out / rel).read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
    print('Verified', platform, 'native payload', spec['current'])

if __name__ == '__main__':
    assemble(sys.argv[1], *map(Path, sys.argv[2:]))
