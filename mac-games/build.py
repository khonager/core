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
import zipfile

GAMES = json.loads(Path(__file__).with_name("games.json").read_text())
BASE = ("https://github.com/khonager/core/releases/download/mac-games-preview-3/"
        "ShadowStrikeArena-0.5.5-macOS-universal.zip", "ShadowStrikeArena-0.5.5-macOS-universal.zip",
        63983199, "943e8456a76d638c38a9dc20d2f94a05234dbe62bacb5ae53b1d964689c19db0")
BASE_PACK = "7c82653921c45967e8dfcab1b09d26dd92e03551e3382ccc0dbbe27ff656120a"
BASE_ENGINE = "697e3c5d343cac7406460e919cd1cbb465d67249af5f8228d2a8b75df72a3d81"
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
    if not path.exists():
        run("curl", "--fail", "--location", "--silent", "--show-error",
            "--proto", "=https", "--proto-redir", "=https", "--retry", "3",
            "--max-time", "600", "--max-filesize", str(size), "-o", path, url)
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
        with source.open(game["pack"]) as src, pck.open("xb") as target:
            shutil.copyfileobj(src, target, 1 << 20)
        check(pck.stat().st_size == 7523192 and digest(pck) == game["packSha256"], "PCK SHA-256")
        with pck.open("rb") as src:
            check(struct.unpack("<4sIIII", src.read(20)) == (b"GDPC", 4, 4, 8, 0), "PCK version")
        for notice in game["documents"]:
            key = game["pack"].rsplit("/", 1)[0] + "/" + notice
            check(Path(notice).name == notice, "Unexpected notice path")
            # Keep upstream desktop archive notes distinct from Mac setup guidance.
            folder = dest / "Desktop Release Notices" if notice in {"ANDROID.md", "APPLE.md"} else dest
            folder.mkdir(exist_ok=True)
            (folder / notice).write_bytes(read_member(source, key, 2000000))
    # Keep the engine license, notices and app icon from the verified 0.5.5 Mac release.
    with zipfile.ZipFile(CACHE / BASE[1]) as source:
        for file in ("Godot-License.txt", "Godot-Notices.txt", "icon.icns"):
            (dest / file).write_bytes(read_member(source, "ShadowStrikeArena.app/Contents/Resources/" + file, 2000000))


def make_app(game, scratch, old):
    app = scratch / "ShadowStrikeArena.app"
    root = app / "Contents"
    exe = root / "MacOS" / "ShadowStrikeArena"
    data = root / "Resources"
    data.mkdir(parents=True)
    exe.parent.mkdir()
    prior = old / "Contents"
    check(digest(prior / "MacOS" / "ShadowStrikeArena") == BASE_ENGINE, "Previous engine")
    shutil.copyfile(prior / "MacOS" / "ShadowStrikeArena", exe)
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
    exe = app / "Contents/MacOS/ShadowStrikeArena"
    check(digest(app / "Contents/Resources/ShadowStrikeArena.pck") == pack, "Game pack mismatch")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    check(info["CFBundleIdentifier"] == "org.khonager.shadowstrikearena" and
          info["CFBundleExecutable"] == "ShadowStrikeArena" and
          info["CFBundleShortVersionString"] == version and
          info["CFBundleVersion"] == str(build), "Unexpected bundle identity")
    run("lipo", exe, "-verify_arch", "arm64", "x86_64")
    run("codesign", "--verify", "--deep", "--strict", "--all-architectures", app)


def smoke(app):
    # Let the real app find its own game data, without --main-pack or a source tree.
    result = subprocess.run([app / "Contents/MacOS/ShadowStrikeArena", "--headless", "--fixed-fps", "60",
                             "--", "--verify"], cwd=app.parent, timeout=180,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    print("Native launch", platform.machine(), result.returncode, flush=True)
    check(result.returncode == 0 and "Godot Engine v4.8.stable" in result.stdout
          and "SSA_VERIFY PASS tick=300" in result.stdout and "ERROR:" not in result.stdout and "Failed to load" not in result.stdout,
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
        live = root / "Applications" / "ShadowStrikeArena.app"
        staged = root / "Staged" / "ShadowStrikeArena.app"
        save = root / "Application Support" / "test-save"
        save.parent.mkdir()
        staged.parent.mkdir()
        live.parent.mkdir()
        save.write_bytes(b"untouched test fixture")
        run("ditto", "-x", "-k", CACHE / BASE[1], live.parent)
        verify(live, "0.5.5", 2, BASE_PACK)
        packed = archive(g, make_app(g, root / "Build", live))
        expected = digest(packed)
        run("ditto", "-x", "-k", packed, staged.parent)
        check(list(staged.parent.iterdir()) == [staged], "Unexpected top-level entry")
        verify(staged, g["version"], g["build"], g["packSha256"])
        smoke(staged)
        swap(staged, live)
        verify(live, g["version"], g["build"], g["packSha256"])
        verify(staged, "0.5.5", 2, BASE_PACK)
        smoke(live)
        swap(staged, live)
        verify(live, "0.5.5", 2, BASE_PACK)
        check(save.read_bytes() == b"untouched test fixture", "Save fixture")
        check(digest(packed) == expected, "Archive changed during launch")
        (OUT / "SHA256SUMS").write_text(f"{expected}  {packed.name}\n")
        print("Verified Mac upgrade and rollback", packed.name, packed.stat().st_size, expected)


if __name__ == "__main__":
    main()
