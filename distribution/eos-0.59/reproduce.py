"""Reproduce Elements of Survival 0.59 on public, unmodified 0.58 desktop runtimes."""
import argparse, copy, gzip, hashlib, io, json, shutil, struct, tarfile, zipfile
from pathlib import Path

OLD="Elemental-Crossing-v0.58"
NEW="Elemental-Crossing-v0.59"
PATCH=OLD+"-to-v0.59.coredelta"
DOC=NEW+"-LAB.md"
LINUX=NEW+"-Linux.tar.gz"
WINDOWS=NEW+"-Windows.zip"
META=NEW+".delta.json"
OLDLINUX=OLD+"-Linux.tar.gz"
OLDWINDOWS=OLD+"-Windows.zip"
BASE={"linux":(344240617,"e54704d1f8a7f89c13f870af576ddf859604714dc84386c466625c92428c214b"),
      "windows":(314593562,"cde7dbf104a43d3889bf539e7ee568d342b182cd665a3747c94b95e53647737f")}
MODE={"linux":"Linux","windows":"Windows"}

def check(ok, item):
    if not ok: raise ValueError("Failed release check: "+str(item))
def fileinfo(path):
    with Path(path).open('rb') as f:
        return {"size":Path(path).stat().st_size,"digest":"sha256:"+hashlib.file_digest(f,'sha256').hexdigest()}
def load_inputs():
    b=Path('inputs.json').read_bytes()
    record=json.loads(b)
    check(record['schema']=='core-delta-1' and record['game']=='Element of Survival' and record['base_tag']=='elemental-0.58.0-dev.1' and record['base_version']=='0.58.0' and record['target_version']=='0.59.0' and record['target_tag']=='elemental-0.59.0-dev.1','schema')
    for file,key,limit in [(PATCH,'patch',64<<20),(DOC,'readme',1<<20)]:
        s=record[key]
        check(0<s['size']<=limit and s['asset']==file and all(s[k]==v for k,v in fileinfo(file).items()),file)
    check(record['base_pck']['digest']=='sha256:5f672ed1ba59f5c9dbafe57e264a66582e7420e6e3a8138007cbe4ff7fd39e9e','base pack')
    return record
def reconstruct(old, m):
    check(hashlib.sha256(old).hexdigest()==m['base_pck']['digest'][7:],'base PCK digest')
    with gzip.open(PATCH,'rb') as stream:
        magic, before, after, base_sha, target_sha, count = struct.unpack('<8sQQ32s32sI', stream.read(92))
        check(magic==b'COREDEL1' and before==len(old)==m['base_pck']['size'] and 0<after==m['target_pck']['size']<=512<<20 and 0<count<=100000,'delta header')
        check(base_sha.hex()==m['base_pck']['digest'][7:] and target_sha.hex()==m['target_pck']['digest'][7:],'delta pins')
        pack=bytearray()
        for _ in range(count):
            opcode=stream.read(1)
            if opcode==b'\x00':
                offset,length=struct.unpack('<QQ',stream.read(16))
                check(0<length<=after-len(pack) and offset+length<=len(old),'copy bounds')
                pack.extend(memoryview(old)[offset:offset+length])
            else:
                check(opcode==b'\x01','operation code')
                length,=struct.unpack('<Q',stream.read(8))
                check(0<length<=after-len(pack),'literal bounds')
                pack.extend(stream.read(length))
        check(not stream.read(1) and len(pack)==after and pack[:4]==b'GDPC' and hashlib.sha256(pack).digest()==target_sha,'reconstructed PCK')
        print("PCK verified",len(pack),target_sha.hex(),flush=True)
    return pack
def expect(m, platform, old):
    spec=m['platforms'][platform]
    expected={x['path']:x for x in spec['unchanged']}
    expected.update({'ELEMENTAL-LAB.md':spec['base_readme'] if old else m['readme'],'elemental.pck':m['base_pck' if old else 'target_pck']})
    return expected
def inventory(path, m, platform, old, get_pack=False):
    if old:
        n,h=BASE[platform]
        check(fileinfo(path)==dict(size=n,digest='sha256:'+h),path)
    root=(OLD if old else NEW)+'-'+MODE[platform]
    expected=expect(m,platform,old)
    pack=None; seen=set()
    def member(name, directory, size, f):
        nonlocal pack
        check(name not in seen and (name==root if directory else name.startswith(root+'/')),name)
        seen.add(name)
        if directory: return
        key=name[len(root)+1:]
        spec=expected.pop(key)
        check(size==spec['size'],name)
        with f() as stream:
            if get_pack and key=='elemental.pck':
                pack=stream.read(); h=hashlib.sha256(pack)
            else:
                h=hashlib.file_digest(stream,'sha256')
        check('sha256:'+h.hexdigest()==spec['digest'],name)
    if platform=='linux':
        with tarfile.open(path,'r|gz') as archive:
            for item in archive:
                check((item.isdir() or item.isfile()) and not item.issparse() and not item.pax_headers and item.type in [b'0',b'5',b'\x00'],item.name)
                if item.name==root+'/elemental':check(item.mode & 0o111,'executable bit')
                member(item.name,item.isdir(),item.size,lambda:archive.extractfile(item))
    else:
        with zipfile.ZipFile(path) as archive:
            for item in archive.infolist():
                check((item.external_attr>>16)&0o170000 in [0,0o100000,0o040000],item.filename)
                member(item.filename.rstrip('/'),item.is_dir(),item.file_size,lambda:archive.open(item))
    check(not expected,sorted(expected))
    print("Verified all members of",path,flush=True)
    return pack
def payload(name,pack):
    if name.endswith('/elemental.pck'):return io.BytesIO(pack)
    if name.endswith('/ELEMENTAL-LAB.md'):return open(DOC,'rb')
    return None
def linux(path, pack):
    with tarfile.open(path,'r|gz') as src,open(LINUX,'xb') as raw, \
         gzip.GzipFile(filename='',mode='wb',fileobj=raw,mtime=0,compresslevel=6) as gz, \
         tarfile.open(fileobj=gz,mode='w|',format=tarfile.USTAR_FORMAT) as out:
        for item in src:
            n=copy.copy(item)
            n.name=item.name.replace(OLD,NEW,1)
            n.mtime=int(item.mtime)
            n.pax_headers={}
            n.uid=n.gid=0
            n.uname=n.gname=''
            if n.isdir():
                out.addfile(n);continue
            f=payload(item.name,pack)
            if f:n.size=len(pack) if item.name.endswith('/elemental.pck') else Path(DOC).stat().st_size
            with f or src.extractfile(item) as stream:out.addfile(n,stream)
def windows(path,pack):
    with zipfile.ZipFile(path) as src,zipfile.ZipFile(WINDOWS,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=6,allowZip64=False) as out:
        for item in src.infolist():
            n=copy.copy(item)
            n.filename=item.filename.replace(OLD,NEW,1)
            if item.is_dir():
                out.writestr(n,b'');continue
            with (payload(item.filename,pack) or src.open(item)) as stream,out.open(n,'w') as dest:shutil.copyfileobj(stream,dest,1<<20)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--linux',default=OLDLINUX)
    p.add_argument('--windows',default=OLDWINDOWS)
    options=p.add_mutually_exclusive_group()
    options.add_argument('--linux-only',action='store_true')
    options.add_argument('--windows-only',action='store_true')
    args=p.parse_args()
    m=load_inputs()
    files=[PATCH,DOC]
    if args.windows_only:
        pack=reconstruct(inventory(args.windows,m,'windows',True,True),m)
    else:
        pack=reconstruct(inventory(args.linux,m,'linux',True,True),m)
        linux(args.linux,pack)
        inventory(LINUX,m,'linux',False)
        m['platforms']['linux']['target_archive']={**fileinfo(LINUX),'path':LINUX}
        with open(META,'x',encoding='utf-8',newline='\n') as f:f.write(json.dumps(m,indent=2)+'\n')
        files.extend([LINUX,META])
        if not args.linux_only: inventory(args.windows,m,'windows',True)
    if not args.linux_only:
        windows(args.windows,pack)
        inventory(WINDOWS,m,'windows',False)
        files.append(WINDOWS)
    with open('SHA256SUMS','x',encoding='ascii',newline='\n') as sums:
        for name in sorted(files):
            obj=fileinfo(name)
            print(name,obj,flush=True)
            sums.write(obj['digest'][7:]+'  '+name+'\n')
if __name__=='__main__':main()
