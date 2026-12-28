"""Repackage only verified public 0.38 Linux bytes for Core's strict tar reader."""
import copy
import gzip
import hashlib
import json
import struct
import tarfile
from pathlib import Path

name = 'Elemental-Crossing-v'
old = name + '0.38'
new = name + '0.38.1'
out = Path('out')
out.mkdir(exist_ok=True)
archive = Path(old + '-Linux.tar.gz')
source = Path(old + '.delta.json')
previous_patch = Path(name + '0.37-to-v0.38.coredelta')

def digest(path):
    with path.open('rb') as f:
        return 'sha256:' + hashlib.file_digest(f, 'sha256').hexdigest()

def spec(path):
    return dict(size=path.stat().st_size, digest=digest(path))

assert digest(archive) == 'sha256:bc3090d9be1ad76df60865df95860a0dbfee0501282962b0f124c5cd30c3d992'
assert digest(source) == 'sha256:b9ff852dce61db0c20c0ed07b868b2b11d34c523957812a2245bdd928f79d574'
assert digest(previous_patch) == 'sha256:c450dbaff2e300518348bf6cd2aef1c52860d8354efeb2ff58a755f284c16c75'
m = json.loads(source.read_bytes())
linux = m['platforms']['linux']
credit = linux['replacements'][0]['target']
members = {a['path']: a for a in linux['unchanged']+[credit, m['target_pck'], m['readme']]}
assert len(members) == 9
folder = new + '-Linux'
full = out / (folder + '.tar.gz')
# Copy only known regular files. Never extract or execute a source path.
with tarfile.open(archive) as src, full.open('wb') as raw:
    assert len([e for e in src if e.isfile()]) == len(members)
    with gzip.GzipFile(filename='', mode='wb', fileobj=raw, compresslevel=5, mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode='w', format=tarfile.USTAR_FORMAT) as dst:
            for path, row in sorted(members.items()):
                assert '/' not in path and path not in ('.','..')
                entry = src.getmember(old+'-Linux/'+path)
                assert entry.isfile() and entry.size == row['size']
                with src.extractfile(entry) as f:
                    body = f.read()
                assert 'sha256:'+hashlib.sha256(body).hexdigest() == row['digest']
                hdr = tarfile.TarInfo(folder+'/'+path)
                hdr.mode = 0o755 if path in ('elemental','launch.sh') else 0o644
                assert entry.mode & 0o777 == hdr.mode
                hdr.size = len(body)
                import io
                dst.addfile(hdr, io.BytesIO(body))
                if path in ('Asset Credits.txt','ELEMENTAL-LAB.md'):
                    (out / (new+('-Asset-Credits.txt' if path == 'Asset Credits.txt' else '-LAB.md'))).write_bytes(body)
assert len([x for x in tarfile.open(full) if x.isfile() and not x.pax_headers]) == 9
m.update(target_version='0.38.1', target_tag='elemental-0.38.1-dev.1', platforms={'linux':linux})
m['readme']['asset'] = new+'-LAB.md'
credit['asset'] = new+'-Asset-Credits.txt'
linux['target_archive'] = dict(path=full.name, **spec(full))
linux['base_archive'] = dict(path=name+'0.37-Linux.tar.gz', digest='sha256:cd7dede476e684e50f93be89b409b37fa17424552541d70d82bcdbe0d727576a',size=327030571)
def write_delta(data, before, payload, alt=False):
    stem = name+before+'-to-v0.38.1'
    patch = out / (stem+'.coredelta')
    patch.write_bytes(payload)
    data['patch'] = dict(asset=patch.name, **spec(patch))
    (out / ((stem if alt else new)+'.delta.json')).write_text(json.dumps(data,indent=2)+'\n')
write_delta(m,'0.37',previous_patch.read_bytes())
# An existing 0.38 installation has the exact target PCK. Reuse all bytes.
alt = copy.deepcopy(m)
alt.update(base_tag='elemental-0.38.0-dev.1', base_version='0.38.0', base_pck=alt['target_pck'])
l = alt['platforms']['linux']
l['base_archive'] = dict(path=archive.name, **spec(archive))
l['base_readme'] = {k:v for k,v in alt['readme'].items() if k!='asset'}
l['unchanged'].append({k:v for k,v in l.pop('replacements')[0]['target'].items() if k!='asset'})
n = alt['target_pck']['size']
h = bytes.fromhex(alt['target_pck']['digest'][7:])
delta = struct.pack('<8sQQ32s32sIBQQ', b'COREDEL1',n,n,h,h,1,0,0,n)
# Use the same gzip header on all supported Python versions.
buf = io.BytesIO()
with gzip.GzipFile(mode='wb', fileobj=buf,mtime=0) as gz:
    gz.write(delta)
write_delta(alt,'0.38',buf.getvalue(),True)
paths=sorted(out.glob('Elemental-*'))
assert len(paths)==7
for p in paths:
    print(digest(p)[7:]+'  '+p.name)
