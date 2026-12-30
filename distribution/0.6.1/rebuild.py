"""Only public compiled binary content. Verify baseline and every output byte."""
from pathlib import Path
from zipfile import ZipFile,ZipInfo,ZIP_DEFLATED
from hashlib import sha256
import lzma,tarfile,struct,sys,json,subprocess,os
root=Path(__file__).resolve().parent
spec=json.loads((root/'inventory.json').read_text())
platform=sys.argv[1]
def checked(data,digest):
 if sha256(data).hexdigest()!=digest:raise ValueError('binary input or output hash mismatch')
 return data
def restore(base):
 delta=lzma.decompress(checked((root/'pack.xz').read_bytes(),spec['delta']))
 number=struct.unpack_from('<I',delta)[0]
 offsets=struct.unpack_from('<%di'%number,delta,4)
 idx=4+4*number
 result=bytearray()
 for off in offsets:
  if off<0:
   result+=delta[idx:idx+16384];idx+=16384
  else:result+=base[off:off+16384]
 return checked(bytes(result),spec['current'])
def emit(folder,rel,content):
 row=spec['files'][rel]
 dest=folder/rel
 dest.parent.mkdir(parents=True,exist_ok=True)
 if sha256(content).hexdigest()!=row['sha256']:raise ValueError('hash mismatch in '+rel+' / bytes '+str(len(content)))
 dest.write_bytes(content)
 if len(content)!=row['size']:raise ValueError('size')
 if rel.endswith('.x86_64'):dest.chmod(0o755)
 else:dest.chmod(0o644)
def output(linux,win,output_dir):
 folder=Path(output_dir)
 folder.mkdir(exist_ok=True)
 checked(linux.read_bytes(),'9d3100d7a60a0830458041ecc35b172ff1edc620ddea5c43117b8ad99e758588')
 with tarfile.open(linux,'r:gz') as t:
  pack=restore(checked(t.extractfile('ShadowStrikeArena-Linux/ShadowStrikeArena.pck').read(),spec['original']))
  if platform=='Linux':
   for rel in spec['files']:
    if not rel.startswith('ShadowStrikeArena-Linux/'):continue
    data=pack if rel.endswith('.pck') else (root/'Linux.md').read_bytes() if rel.endswith('PLAY.md') else t.extractfile(rel).read()
    emit(folder,rel,data)
   subprocess.run(['bash',str(root/'pack.sh'),str(folder),str(folder/'ShadowStrikeArena-0.6.1-Linux-x86_64.tar.gz')],check=True)
 with ZipFile(win) as z:
  digest=sha256(win.read_bytes()).hexdigest()
  if digest not in ['3345635bd243645cdc1925b7613a40d62a604e17fa2d606477b34fe2f1b0c63a','a5948aef0dc7a493e59323633d64915fde8f335d19a6959650c4b85c5af52eae']:raise ValueError('Windows input mismatch')
  support=z if digest.startswith('334563') else ZipFile(root/'runtime.zip')
  dest=folder/'ShadowStrikeArena-0.6.1-Windows-x86_64.zip'
  with ZipFile(dest,'w') as result:
   for rel in spec['files']:
    if not rel.startswith('ShadowStrikeArena-Windows/'):continue
    data=pack if rel.endswith('.pck') else (root/'Windows.md').read_bytes().replace(b'\r\n',b'\n') if rel.endswith('PLAY.md') else z.read(rel) if rel.endswith('.exe') else support.read(rel)
    emit(folder,rel,data)
    info=ZipInfo(rel,(2026,1,1,0,0,0))
    info.create_system=0;info.external_attr=0o100644<<16
    result.writestr(info,data,compress_type=ZIP_DEFLATED,compresslevel=6)
  if support is not z:support.close()
 print('Verified',platform,'native payload',spec['current'])
if __name__=='__main__':output(Path(sys.argv[2]),Path(sys.argv[3]),sys.argv[4])
