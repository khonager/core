#!/usr/bin/env python3
"""Build optional Core release assets from two reviewed Linux archives."""
import argparse
import gzip
import hashlib
import json
import mmap
from pathlib import Path
import re
import shutil
import struct
import tarfile
import tempfile

MIB = 1 << 20
ANCHOR = re.compile(rb'[\x00-\x03][\x40-\x43]')
COMPONENT = re.compile(r'[a-zA-Z0-9_][a-zA-Z0-9_.+ -]{0,127}')


def require(ok, why):
    if not ok:
        raise ValueError(why)


def info(path):
    with path.open('rb') as src:
        hasher = hashlib.sha256()
        for chunk in iter(lambda: src.read(MIB), b''):
            hasher.update(chunk)
        digest = hasher.hexdigest()
    return dict(size=path.stat().st_size, digest='sha256:' + digest)


def blocks(data):
    """Content-based boundaries resynchronize after an insertion."""
    start = 0
    while start < len(data):
        stop = min(start + 65536, len(data))
        match = ANCHOR.search(data, start + 2048, stop)
        end = match.end() if match else stop
        yield start, end - start, hashlib.sha256(data[start:end]).digest()
        start = end


def make_patch(base, target, out):
    a, b = info(base), info(target)
    require(0 < min(a['size'], b['size']) <= max(a['size'], b['size']) <= 512*MIB, 'file size')
    with base.open('rb') as left, target.open('rb') as right, \
            mmap.mmap(left.fileno(), 0, access=mmap.ACCESS_READ) as old, \
            mmap.mmap(right.fileno(), 0, access=mmap.ACCESS_READ) as new:
        index = {h: i for i, _, h in blocks(old)}
        ops = []
        for pos, size, key in blocks(new):
            offset = index.get(key)
            copy = offset is not None and old[offset:offset+size] == new[pos:pos+size]
            kind, start = (0, offset) if copy else (1, pos)
            if ops and ops[-1][0] == kind and sum(ops[-1][1:]) == start:
                ops[-1][2] += size
            else:
                ops.append([kind, start, size])
        require(len(ops) <= 100000, 'too many operations')
        with out.open('xb') as raw, gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0, compresslevel=6) as dst:
            dst.write(struct.pack('<8sQQ32s32sI', b'COREDEL1', len(old), len(new),
                                  bytes.fromhex(a['digest'][7:]), bytes.fromhex(b['digest'][7:]), len(ops)))
            for kind, start, length in ops:
                if kind == 0:
                    dst.write(struct.pack('<BQQ', 0, start, length))
                else:
                    dst.write(struct.pack('<BQ', 1, length))
                    for i in range(start, start+length, MIB):
                        dst.write(new[i:min(i+MIB, start+length)])


def unpack(archive, dest, required):
    require(0 < archive.stat().st_size <= 512*MIB, 'archive size')
    files = {}
    total = 0
    with tarfile.open(archive, 'r|gz') as src:
        for i, item in enumerate(src):
            path = item.name
            total += item.size
            require(i < 4096 and 0 <= item.size <= 512*MIB and total <= 1024*MIB and
                    len(path) <= 255 and all(COMPONENT.fullmatch(x) for x in path.split('/')), 'unsafe archive')
            if item.isdir():
                continue
            require(item.isfile() and not item.issparse(), 'unsafe archive member')
            if path not in required and not path.endswith(('.txt', '.md')):
                continue
            require(path not in files and len(files) < 64 and item.size > 0, 'unsupported inventory')
            target = dest / str(i)
            with src.extractfile(item) as f, target.open('xb') as out:
                shutil.copyfileobj(f, out)
            files[path] = target
    require(required <= files.keys(), 'missing required files')
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('project', 'base_version', 'target_version', 'target_tag'):
        parser.add_argument(name)
    for name in ('base', 'target', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--channel', choices=['development', 'stable'], default='development')
    args = parser.parse_args()
    catalog = Path(__file__).resolve().parents[1] / 'catalog/projects.json'
    spec = next(p['linuxX64'] for p in json.loads(catalog.read_text()) if p['id'] == args.project)
    exe = spec['executable']
    required = {exe, *spec['files']}
    require('{' not in exe and args.base_version != args.target_version and
            re.fullmatch(r'[a-z0-9_-]+', args.project) and
            re.fullmatch(r'[a-zA-Z0-9][a-zA-Z0-9._+-]{0,100}', args.target_tag), 'unsupported release')
    args.output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temp:
        folders = [Path(temp) / name for name in ['before', 'after']]
        for folder in folders:
            folder.mkdir()
        old, new = [unpack(a, d, required) for a, d in zip([args.base, args.target], folders)]
        require(old.keys() == new.keys(), 'file set changed, use full build')
        rows = []
        cost = 0
        for i, name in enumerate(sorted(old)):
            a, b = info(old[name]), info(new[name])
            row = dict(path=name, base=a, target=b)
            if a != b:
                require(name != exe, 'runner changed, use full build')
                patch = args.output / f'{args.project}-{i}.coredelta'
                make_patch(old[name], new[name], patch)
                row['patch'] = info(patch)
                cost += patch.stat().st_size
            rows.append(row)
        manifest = dict(schema='core-files-1', project=args.project, channel=args.channel,
                        base=dict(version=args.base_version, **info(args.base)),
                        target=dict(version=args.target_version, tag=args.target_tag, **info(args.target)),
                        files=rows)
        output = args.output / f'{args.project}.delta.json'
        output.write_text(json.dumps(manifest, sort_keys=True, indent=2) + '\n')
        require(0 < cost <= 32*MIB and output.stat().st_size <= 65536 and
                cost + output.stat().st_size < args.target.stat().st_size, 'use full build')
        print('deltaDigest', info(output)['digest'], 'bytes', cost + output.stat().st_size)


if __name__ == '__main__':
    main()
