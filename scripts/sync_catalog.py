#!/usr/bin/env python3
"""Validate the curated catalog and generate the Flutter asset/package queries."""
import argparse
import json
from pathlib import Path
import re
from urllib.parse import urlparse

root = Path(__file__).resolve().parents[1]
check = argparse.ArgumentParser()
check.add_argument('--check', action='store_true')
args = check.parse_args()
projects = json.loads((root / 'catalog/projects.json').read_text())
ids = set()
packages = set()
for project in projects:
    assert re.fullmatch(r'[a-z0-9_-]+', project['id']), 'Invalid project ID'
    assert project['id'] not in ids, 'Duplicate project ID'
    ids.add(project['id'])
    assert re.fullmatch(r'[\w.-]+/[\w.-]+', project['repository']), 'Invalid repository'
    assert project['name'] and project['description'], 'Name and description are required'
    if 'devSingleApkName' in project:
        assert 'singleApkAbis' in project and re.fullmatch(r'[A-Za-z0-9_.-]+[.]apk', project['devSingleApkName'])
    if 'singleApkAbis' in project:
        abis = project['singleApkAbis']
        assert isinstance(abis, list) and abis and set(abis) <= {'arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86', 'riscv64'}, 'Invalid APK architectures'
    if 'linuxX64' in project:
        linux = project['linuxX64']
        assert linux['schema'] == 1 and isinstance(linux['private'], bool)
        if 'developmentFeed' in linux:
            assert project['id'] == 'elemental' and project['repository'] == 'khonager/core'
            assert not linux['private'] and set(linux) == {'schema', 'asset', 'executable', 'files', 'private', 'developmentFeed'}
            prefix = 'Elemental-Crossing-v{version}-Linux'
            assert linux['asset'] == prefix + '.tar.gz' and linux['executable'] == prefix + '/elemental'
            assert linux['files'] == [prefix + '/' + name for name in (
                'elemental.pck', 'LICENSE', 'Asset Credits.txt', 'Audio-Credits.txt', 'ELEMENTAL-LAB.md')]
            seed = linux['developmentFeed']
            assert seed['version'] == '0.3.0' and type(seed['size']) is int and 0 < seed['size'] <= 512 * 1024 * 1024
            assert re.fullmatch(r'sha256:[a-f0-9]{64}', seed['digest'])
        else:
            assert re.fullmatch(r'[\w.-]+-\{version\}-Linux-x86_64\.tar\.gz', linux['asset'])
            assert isinstance(linux['files'], list)
            for path in [linux['executable'], *linux['files']]:
                assert re.fullmatch(r'[A-Za-z0-9_-][\w.-]*/[A-Za-z0-9_-][\w.-]*', path), 'Invalid Linux path'
        for release_key in ('distribution', 'publicRevision', 'nativeTar'):
            release = linux.get(release_key, {})
            if 'deltaDigest' in release:
                assert re.fullmatch(r'sha256:[0-9a-f]{64}', release['deltaDigest'])
        if 'iconDigest' in linux:
            assert re.fullmatch(r'sha256:[0-9a-f]{64}', linux['iconDigest'])
        if 'distribution' in linux or 'publicRevision' in linux:
            if 'publicRevision' in linux:
                hosted = linux['publicRevision']
                assert 'distribution' not in linux and linux['private']
                base = linux['nativeTar']
                assert 'branch' not in base and hosted['digest'] != base['digest']
                version = base['tag'].removeprefix('native-v')
                assert re.fullmatch(r'\d+\.\d+\.\d+', hosted['version'])
                assert tuple(map(int, hosted['version'].split('.'))) > tuple(map(int, version.split('.')))
            else:
                hosted = linux['distribution']
                assert project['repository'] == 'khonager/core' and not linux['private']
                assert not {'nativeZip', 'nativeTar'}.intersection(linux)
                assert re.fullmatch(r'[a-z][a-z0-9_-]*', project['id'])
                assert re.fullmatch(r'\d+\.\d+\.\d+', hosted['version'])
            assert hosted['tag'] == project['id'] + '-' + hosted['version']
            assert hosted['name'] == linux['asset'].replace('{version}', hosted['version'])
            assert type(hosted['id']) is int and hosted['id'] > 0
            assert type(hosted['size']) is int and 0 < hosted['size'] <= 512 * 1024 * 1024
            assert re.fullmatch(r'[a-f0-9]{40}', hosted['sha'])
            assert re.fullmatch(r'sha256:[a-f0-9]{64}', hosted['digest'])
        if 'nativeZip' in linux:
            spec = linux['nativeZip']
            assert re.fullmatch(r'native-v\d+\.\d+\.\d+', spec['tag'])
            assert re.fullmatch(r'[\w][\w.-]*-Linux-x86_64\.zip', spec['name'])
            assert type(spec['id']) is int and spec['id'] > 0
            assert type(spec['size']) is int and 0 < spec['size'] <= 512 * 1024 * 1024
            assert re.fullmatch(r'[a-f0-9]{40}', spec['sha'])
            assert re.fullmatch(r'sha256:[a-f0-9]{64}', spec['digest'])
            if 'localSize' in spec:
                assert 'localDigest' in spec and type(spec['localSize']) is int and 0 < spec['localSize'] <= 512 * 1024 * 1024
            if 'localDigest' in spec:
                assert re.fullmatch(r'sha256:[a-f0-9]{64}', spec['localDigest'])
        if 'nativeTar' in linux:
            tar = linux['nativeTar']
            assert re.fullmatch(r'native-v\d+\.\d+\.\d+', tar['tag'])
            assert re.fullmatch(r'[a-f0-9]{40}', tar['sha'])
            if 'branch' in tar:
                assert re.fullmatch(r'native/[a-z0-9][a-z0-9.-]*', tar['branch']) and '..' not in tar['branch']
            if 'nativeZip' in linux:
                archive = linux['nativeZip']
                def native_version(item):
                    return tuple(map(int, item['tag'].removeprefix('native-v').split('.')))
                assert native_version(tar) >= native_version(archive)
                assert tar['tag'] != archive['tag'] or tar['sha'] == archive['sha']
            assert tar['name'] == linux['asset'].replace('{version}', tar['tag'].removeprefix('native-v'))
            assert type(tar['size']) is int and 0 < tar['size'] <= 512 * 1024 * 1024
            assert type(tar['id']) is int and tar['id'] > 0
            assert re.fullmatch(r'sha256:[a-f0-9]{64}', tar['digest'])
        pinned = ([linux['bundled']] if 'bundled' in linux else []) + linux.get('previous', [])
        assert len({item['version'] for item in pinned}) == len(pinned)
        for bundled in pinned:
            assert re.fullmatch(r'\d+\.\d+\.\d+', bundled['version'])
            assert re.fullmatch(r'[\w.-]+-Linux-x86_64\.tar\.gz', bundled['name'])
            assert re.fullmatch(r'sha256:[0-9a-f]{64}', bundled['digest'])
            assert 0 < bundled['size'] <= 512 * 1024 * 1024
            if 'tag' in bundled:
                assert bundled['tag'] == project['id'] + '-' + bundled['version']
    if 'gameDelivery' in project:
        for platform, spec in project['gameDelivery'].items():
            if platform == 'testFlight':
                assert re.fullmatch(r'https://testflight\.apple\.com/join/[A-Za-z0-9]{8}', spec)
                continue
            suffix = {'windowsX64': r'-Windows-x86_64\.zip', 'macosUniversal': r'-macOS(?:-universal)?\.(zip|dmg)', 'androidPreview': r'-Android\.apk'}
            assert platform in suffix and re.fullmatch(r'[\w][\w.-]*' + suffix[platform], spec['name'])
            if platform == 'androidPreview':
                assert project.get('packageId') and project.get('singleApkAbis') and 'id' in spec
                if project['repository'] == 'khonager/core':
                    assert 'linuxX64' not in project
                    assert re.fullmatch(r'[a-z][a-z0-9_-]*', project['id'])
                    assert re.fullmatch(r'\d+\.\d+\.\d+(?:-[a-z0-9.]+)?', spec['version'])
                    if 'minSdk' in spec:
                        assert type(spec['minSdk']) is int and spec['minSdk'] >= 21
                        assert type(spec['versionCode']) is int and spec['versionCode'] > 0
                        assert re.fullmatch(r'[0-9a-f]{64}', spec['signer'])
                        assert re.fullmatch(r'distribution/[a-z0-9.-]+', spec['branch'])
                        assert project['packageId'] not in packages
                        assert sum(1 for row in projects if project['packageId'] in (row.get('packageId'), row.get('devPackageId'))) == 1
                    assert spec['tag'] == project['id'] + '-' + spec['version']
                    assert re.fullmatch(r'[a-f0-9]{40}', spec['sha'])
                else:
                    assert spec['tag'].startswith('native-v')
            if 'sha' in spec:
                assert re.fullmatch(r'[a-f0-9]{40}', spec['sha'])
            if 'id' in spec:
                assert type(spec['id']) is int and spec['id'] > 0
            metadata = project.get('linuxX64', {})
            stable_tag = metadata.get('distribution', metadata.get('bundled', {})).get('tag')
            if platform == 'windowsX64' and project['id'] == 'pocket-parade':
                # Independent of the Android companion's release and history.
                assert project['repository'] == 'khonager/core' and not metadata
                assert re.fullmatch(r'\d+\.\d+\.\d+-windows', spec['version'])
                stable_tag = project['id'] + '-' + spec['version']
                assert spec['tag'] == stable_tag and 'sha' in spec and 'id' in spec
                assert spec['name'] == 'PocketParade-' + spec['version'].removesuffix('-windows') + '-Windows-x86_64.zip'
            if platform == 'windowsX64' and 'publicRevision' in metadata:
                revision = metadata['publicRevision']
                stable_tag = revision['tag']
                assert spec['tag'] == stable_tag and spec['sha'] == revision['sha'] and 'id' in spec
                assert spec['name'] == revision['name'].replace('-Linux-x86_64.tar.gz', '-Windows-x86_64.zip')
            if 'distribution' in metadata:
                assert spec['tag'] == stable_tag and 'id' in spec
            assert (platform == 'androidPreview' and project['repository'] == 'khonager/core') or (stable_tag and spec['tag'] == stable_tag) or re.fullmatch(r'(?:native-)?v\d+\.\d+\.\d+(?:-[a-zA-Z0-9]+(?:[.-][a-zA-Z0-9]+)*)?', spec['tag'])
            assert re.fullmatch(r'sha256:[0-9a-f]{64}', spec['digest'])
            assert type(spec['size']) is int and spec['size'] > 0
    if project.get('windowsAsset'):
        assert re.fullmatch(r'windows-[\w.-]+/[\w.-]+-Windows-x64\.zip', project['windowsAsset']), 'Invalid Windows release asset'
    if project.get('website'):
        assert urlparse(project['website']).scheme == 'https', 'Websites must use HTTPS'
    if project.get('icon'):
        assert (root / 'apps/core' / project['icon']).is_file(), 'Icon is missing'
    for key in ('packageId', 'devPackageId'):
        if project.get(key):
            assert re.fullmatch(r'[A-Za-z][\w]*(\.[A-Za-z][\w]*)+', project[key]), 'Invalid Android package ID'
            packages.add(project[key])
asset = root / 'apps/core/assets/catalog.json'
manifest = root / 'apps/core/android/app/src/main/AndroidManifest.xml'
start, end = '<!-- catalog packages:start -->', '<!-- catalog packages:end -->'
block = '\n'.join(f'        <package android:name="{p}" />' for p in sorted(packages))
original = manifest.read_text()
updated = re.sub(re.escape(start) + r'.*?' + re.escape(end), start + '\n' + block + '\n        ' + end, original, flags=re.S)
assert start in original and end in original, 'Manifest catalog markers missing'
outputs = {asset: json.dumps(projects, indent=2) + '\n', manifest: updated}
for path, content in outputs.items():
    if args.check:
        assert path.read_text() == content, f'{path.relative_to(root)} is out of sync; run scripts/sync_catalog.py'
    else:
        path.write_text(content)
print(f'Catalog validated: {len(projects)} projects, {len(packages)} Android packages.')
