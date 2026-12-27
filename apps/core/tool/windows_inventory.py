"""Offline, no release writes. Input metadata comes from the reviewed GitHub asset."""
import argparse, hashlib, json, pathlib, re, stat, struct, zipfile

def check(valid):
    if not valid:
        raise ValueError('Unsupported Windows package')

def inventory(path, exe):
    files = {}
    names = {}
    total = 0
    with zipfile.ZipFile(path) as archive:
        check(1 <= len(archive.infolist()) <= 2048)
        for info in archive.infolist():
            name = info.filename.removesuffix('/')
            check(info.orig_filename == info.filename and len(name) <= 220)
            check(not info.flag_bits & ~0x806 and info.compress_type in (0,8))
            mode = stat.S_IFMT(info.external_attr >> 16)
            check(mode in (0,stat.S_IFDIR if info.is_dir() else stat.S_IFREG) and not info.external_attr & 1024)
            if exe=='trans.exe' and name=='data/flutter_assets/.env':
                check(not info.is_dir() and info.file_size==331 and name not in files)
                digest=hashlib.sha256(archive.read(info)).hexdigest()
                check(digest=='1d048d7fe748216413044e864b77211def64378a448d0778ed604840cef389ff')
                files[name]='sha256:'+digest
                continue
            if exe=='majika.exe' and name in ('jre/.extracted','jre/.jre_installed'):
                check(not info.is_dir() and info.file_size==0 and name not in files)
                files[name]='sha256:'+hashlib.sha256(archive.read(info)).hexdigest()
                continue
            parts = name.split('/')
            for i,part in enumerate(parts):
                check(re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_.+ -]{0,127}',part) and not part.endswith((' ','.')))
                check(not re.fullmatch(r'CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9]',part.split('.')[0].rstrip().upper()))
                prefix = '/'.join(parts[:i+1])
                check(names.setdefault(prefix.lower(),prefix) == prefix)
            if info.is_dir():
                continue
            check(name not in files and 0 < info.file_size <= 536870912)
            total += info.file_size
            check(total <= 1073741824)
            with archive.open(info) as f:
                digest = hashlib.file_digest(f,'sha256').hexdigest()
            files[name] = 'sha256:' + digest
        with archive.open(exe) as f:
            head = f.read(65536)
            check(head[:2]==b'MZ')
            offset = struct.unpack_from('<I',head,60)[0]
            check(head[offset:offset+6]==b'PE\0\0d\x86')
    return files

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('zip',type=pathlib.Path)
    p.add_argument('exe')
    p.add_argument('sha256')
    a=p.parse_args()
    check(a.zip.stat().st_size<=536870912)
    with a.zip.open('rb') as f:
        check(hashlib.file_digest(f,'sha256').hexdigest()==a.sha256)
    text=json.dumps(inventory(a.zip,a.exe),sort_keys=True,separators=(',',':'))
    check(len(text)<=256*1024)
    print(text,end='')
