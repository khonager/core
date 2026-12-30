"""Reconstruct the verified Windows ZIP. All inputs are distributable runtime files."""
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import hashlib,sys,tarfile,json
root=Path(__file__).resolve().parent
manifest=json.loads((root/'inventory.json').read_text())
def check(b,expected):
 if hashlib.sha256(b).hexdigest()!=expected:raise ValueError('archive input or output differs')
 return b
old,linux,output=map(Path,sys.argv[1:])
check(old.read_bytes(),'a5948aef0dc7a493e59323633d64915fde8f335d19a6959650c4b85c5af52eae')
check(linux.read_bytes(),'9d3100d7a60a0830458041ecc35b172ff1edc620ddea5c43117b8ad99e758588')
dest=output/'ShadowStrikeArena-0.6.0-Windows-x86_64.zip'
prefix='ShadowStrikeArena-Windows/ShadowStrikeArena.'
with ZipFile(old) as z:exe=z.read(prefix+'exe')
with tarfile.open(linux,'r:gz') as t:pack=t.extractfile("ShadowStrikeArena-Linux/ShadowStrikeArena.pck").read()
with ZipFile(root/'runtime.zip') as r,ZipFile(dest,'x',ZIP_DEFLATED,compresslevel=6) as z:
 if len(r.infolist())!=14 or len(manifest['files'])!=16:raise ValueError('incomplete input')
 for path,m in manifest['files'].items():
  content=exe if path==prefix+'exe' else pack if path==prefix+'pck' else r.read(path)
  check(content,m['sha256'])
  entry=ZipInfo(path,tuple(m['date']))
  entry.create_system=0
  entry.external_attr=m['attr']
  z.writestr(entry,content,compress_type=ZIP_DEFLATED,compresslevel=6)
check(dest.read_bytes(),'3345635bd243645cdc1925b7613a40d62a604e17fa2d606477b34fe2f1b0c63a')
print("PASS exact 16-file Windows ZIP",dest.stat().st_size)
