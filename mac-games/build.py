"""Build a Universal Mac app from each pinned public game pack. Requires macOS."""
import concurrent.futures
import hashlib
import ctypes
import json
from pathlib import Path
import platform
import plistlib
import shutil
import stat
import struct
import subprocess
import tempfile
import time
import zipfile

GAMES = json.loads(Path(__file__).with_name("games.json").read_text())
BASE = ("https://github.com/khonager/core/releases/download/mac-games-preview-13/"
        "Elemental-0.47.0-macOS-universal.zip", "Elemental-0.47.0-macOS-universal.zip",
        333001469, "70713478459bc8fa891824eff53cb194dba2bd654da9181d0e16c6523009fd03")
BASE_PACK = "051e7958bcf52cd21c91086b52bf559500ab794628480d88297d6ebc3b9d350c"
# Ad-hoc code signatures can change the binary bytes between builds.
# Pin the previous signed binary through its exact authenticated ZIP and compare the
# independently extracted member before copying the runtime.
def previous_engine():
    with zipfile.ZipFile(CACHE / BASE[1]) as archive:
        member = "Elemental.app/Contents/MacOS/Elemental"
        entries = [item for item in archive.infolist() if item.filename == member]
        check(len(entries) == 1 and 0 < entries[0].file_size < 512 << 20, "Engine member")
        h = hashlib.sha256()
        with archive.open(entries[0]) as stream:
            for data in iter(lambda: stream.read(1 << 20), b""):
                h.update(data)
        print("Pinned previous signed engine", h.hexdigest())
        return h.hexdigest()


OUT = Path("mac-dist").resolve()
CACHE = Path("mac-inputs").resolve()


def check(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def run(*cmd):
    subprocess.run(cmd, check=True)


def fetch(spec):
    url, name, size, sha = spec
    path = CACHE / name
    for attempt in range(5):
        offset = path.stat().st_size if path.is_file() else 0
        if offset == size:
            break
        check(0 <= offset < size, "Oversized download")
        print("Fetching", name, "from byte", offset, "attempt", attempt + 1, flush=True)
        result = subprocess.run([
            "curl", "--fail", "--location", "--silent", "--show-error",
            "--proto", "=https", "--proto-redir", "=https",
            "--connect-timeout", "15", "--max-time", "150", "--speed-limit", "32768",
            "--speed-time", "25", "--max-filesize", str(size), "--continue-at", str(offset),
            "--output", path, url,
        ])
        if result.returncode == 0:
            break
        if result.returncode == 33 and offset:
            # A server that ignores Range can only supply a fresh verified file.
            path.unlink()
        if attempt < 4:
            time.sleep(2 ** attempt)
    check(path.stat().st_size == size and digest(path) == sha, name)
    print("Validated release input", name, sha, flush=True)


def read_member(archive, key, maximum):
    entries = [x for x in archive.infolist() if x.filename == key]
    check(len(entries) == 1 and 0 < entries[0].file_size <= maximum, key)
    return archive.read(entries[0])


def resources(game, dest):
    # Import only the exact PCK and notices. Do not extract foreign executables.
    with zipfile.ZipFile(CACHE / game["asset"]) as source:
        pck = dest / (game["name"] + ".pck")
        packs = [x for x in source.infolist() if x.filename == game["pack"]]
        check(len(packs) == 1 and packs[0].file_size == game["packSize"], "PCK member")
        with source.open(packs[0]) as src, pck.open("xb") as target:
            shutil.copyfileobj(src, target, 1 << 20)
        check(pck.stat().st_size == game["packSize"] and digest(pck) == game["packSha256"], "PCK SHA-256")
        with pck.open("rb") as src:
            check(struct.unpack("<4sIIII", src.read(20)) == (b"GDPC", 4, 4, 8, 0), "PCK version")
        for notice in game["documents"]:
            key = game["pack"].rsplit("/", 1)[0] + "/" + notice
            check(Path(notice).name == notice, "Unexpected notice path")
            (dest / notice).write_bytes(read_member(source, key, 2000000))
    # Keep the engine license, notices and app icon from the verified 0.47 Mac release.
    with zipfile.ZipFile(CACHE / BASE[1]) as source:
        for file in ("Godot-License.txt", "Godot-Notices.txt", "icon.icns"):
            (dest / file).write_bytes(read_member(source, "Elemental.app/Contents/Resources/" + file, 2000000))


def make_app(game, scratch, old):
    app = scratch / "Elemental.app"
    root = app / "Contents"
    exe = root / "MacOS" / "Elemental"
    data = root / "Resources"
    data.mkdir(parents=True)
    exe.parent.mkdir()
    prior = old / "Contents"
    check(digest(prior / "MacOS" / "Elemental") == previous_engine(), "Previous engine")
    shutil.copyfile(prior / "MacOS" / "Elemental", exe)
    exe.chmod(0o755)
    resources(game, data)
    info = plistlib.loads((prior / "Info.plist").read_bytes())
    info.update(CFBundleVersion=str(game["build"]), CFBundleShortVersionString=game["version"])
    (root / "Info.plist").write_bytes(plistlib.dumps(info))
    shutil.copyfile(prior / "PkgInfo", root / "PkgInfo")
    run("codesign", "--force", "--timestamp=none", "--sign", "-", app)
    run("codesign", "--verify", "--strict", "--deep", app)
    return app


def archive(game, app):
    # Single root, no extended attributes, links, hidden files, ZIP64 or metadata forks.
    path = OUT / f"{game['name']}-{game['version']}-macOS-universal.zip"
    with zipfile.ZipFile(path, "x", allowZip64=False) as z:
        for p in sorted(app.rglob("*")):
            check(not p.is_symlink(), "Link in bundle")
            if p.is_dir():
                continue
            check(p.is_file() and not p.name.startswith("."), "Invalid bundle member")
            info = zipfile.ZipInfo(str(p.relative_to(app.parent)))
            info.create_system = 3
            mode = 0o755 if p.parent.name == "MacOS" else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            with p.open("rb") as src, z.open(info, "w") as dest:
                shutil.copyfileobj(src, dest, 1 << 20)
    return path


def verify(app, version, build, pack):
    exe = app / "Contents/MacOS/Elemental"
    check(digest(app / "Contents/Resources/Elemental.pck") == pack, "Game pack mismatch")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    check(info["CFBundleIdentifier"] == "org.khonager.elemental" and
          info["CFBundleExecutable"] == "Elemental" and
          info["CFBundleShortVersionString"] == version and
          info["CFBundleVersion"] == str(build), "Unexpected bundle identity")
    run("lipo", exe, "-verify_arch", "arm64", "x86_64")
    run("codesign", "--verify", "--deep", "--strict", "--all-architectures", app)


def smoke(app):
    # Let the real app find its own game data, without --main-pack or a source tree.
    result = subprocess.run([app / "Contents/MacOS/Elemental", "--headless", "--fixed-fps", "60",
                             "--quit-after", "60"], cwd=app.parent, timeout=180,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    ready = "PROBE READY Element of Survival shared world two players" in result.stdout
    print("Native launch", platform.machine(), result.returncode, "world ready:", ready, flush=True)
    check(ready and result.returncode == 0 and "Godot Engine v4.8.stable" in result.stdout
          and "ERROR:" not in result.stdout and "Failed to load" not in result.stdout,
          "Mac runtime smoke failed")


def swap(a, b):
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    rename.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    check(rename(bytes(a), bytes(b), 2) == 0, "Darwin RENAME_SWAP failed")


def main():
    CACHE.mkdir()
    OUT.mkdir()
    g, = GAMES
    spec = (f"https://github.com/khonager/core/releases/download/{g['tag']}/{g['asset']}",
            g["asset"], g["size"], g["sha256"])
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(fetch, [BASE, spec]))
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        live = root / "Applications" / "Elemental.app"
        staged = root / "Staged" / "Elemental.app"
        save = root / "Application Support" / "test-save"
        save.parent.mkdir()
        staged.parent.mkdir()
        live.parent.mkdir()
        save.write_bytes(b"untouched test fixture")
        run("ditto", "-x", "-k", CACHE / BASE[1], live.parent)
        verify(live, "0.47.0", 9, BASE_PACK)
        packed = archive(g, make_app(g, root / "Build", live))
        expected = digest(packed)
        run("ditto", "-x", "-k", packed, staged.parent)
        check(list(staged.parent.iterdir()) == [staged], "Unexpected top-level entry")
        verify(staged, g["version"], g["build"], g["packSha256"])
        smoke(staged)
        swap(staged, live)
        verify(live, g["version"], g["build"], g["packSha256"])
        verify(staged, "0.47.0", 9, BASE_PACK)
        smoke(live)
        swap(staged, live)
        verify(live, "0.47.0", 9, BASE_PACK)
        check(save.read_bytes() == b"untouched test fixture", "Save fixture")
        check(digest(packed) == expected, "Archive changed during launch")
        (OUT / "SHA256SUMS").write_text(f"{expected}  {packed.name}\n")
        print("Verified Mac upgrade and rollback", packed.name, packed.stat().st_size, expected)


if __name__ == "__main__":
    main()
