"""Build a Universal Mac app from each pinned public game pack. Requires macOS."""
import concurrent.futures
import hashlib
import io
import json
from pathlib import Path
import platform
import plistlib
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zipfile

GAMES = json.loads(Path(__file__).with_name("games.json").read_text())
TPZ = "Godot_v4.8-stable_export_templates.tpz"
TEMPLATE = ("https://github.com/godotengine/godot-builds/releases/download/4.8-stable/" + TPZ,
            TPZ, 1351038273, "b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78")
ARCHES = {
    "arm64": "6daf29e72ac0d77c2125573208bbf5e65692dcad419b9f6293208bb897f9d782",
    "x86_64": "ed7a129d338004cfd5e1a30ad3e062c88ed546ee59595a394d596d827362d406",
}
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


def runtime(scratch):
    with zipfile.ZipFile(CACHE / TPZ) as tpz:
        mac = read_member(tpz, "templates/macos.zip", 125000000)
    with zipfile.ZipFile(io.BytesIO(mac)) as zip_in:
        slices = []
        for arch, expected in ARCHES.items():
            key = "macos_template.app/Contents/MacOS/godot_macos_release." + arch
            path = scratch / arch
            path.write_bytes(read_member(zip_in, key, 90000000))
            check(digest(path) == expected, arch)
            slices.append(path)
        run("lipo", "-create", *slices, "-output", scratch / "engine")
        return read_member(zip_in, "macos_template.app/Contents/Resources/icon.icns", 1000000)


def resources(game, dest):
    # Import only the exact PCK and notices. Do not extract foreign executables.
    with zipfile.ZipFile(CACHE / game["asset"]) as source:
        pck = dest / (game["name"] + ".pck")
        with source.open(game["pack"]) as src, pck.open("xb") as target:
            shutil.copyfileobj(src, target, 1 << 20)
        check(digest(pck) == game["packSha256"], "PCK SHA-256")
        with pck.open("rb") as src:
            check(struct.unpack("<4sIIII", src.read(20)) == (b"GDPC", 4, 4, 8, 0), "PCK version")
        for notice in game["documents"]:
            key = game["pack"].rsplit("/", 1)[0] + "/" + notice
            check(Path(notice).name == notice, "Unexpected notice path")
            (dest / notice).write_bytes(read_member(source, key, 2000000))
    # Include the matching engine license with every bundle, also for Elemental.
    with zipfile.ZipFile(CACHE / GAMES[1]["asset"]) as source:
        for file in ("Godot-License.txt", "Godot-Notices.txt"):
            (dest / file).write_bytes(read_member(source, "ShadowStrikeArena-Windows/" + file, 2000000))


def make_app(game, scratch, icon):
    name = game["name"]
    app = scratch / (name + ".app")
    root = app / "Contents"
    exe = root / "MacOS" / name
    data = root / "Resources"
    data.mkdir(parents=True)
    exe.parent.mkdir()
    shutil.copyfile(scratch / "engine", exe)
    exe.chmod(0o755)
    resources(game, data)
    (data / "icon.icns").write_bytes(icon)
    info = dict(CFBundleIdentifier="org.khonager." + name.lower(),
                CFBundleVersion=str(game["build"]), CFBundleExecutable=name,
                CFBundleShortVersionString=game["version"],
                CFBundleDisplayName=game["displayName"], CFBundleName=name,
                CFBundlePackageType="APPL", CFBundleSupportedPlatforms=["MacOSX"],
                CFBundleIconFile="icon.icns", CFBundleInfoDictionaryVersion="6.0",
                NSPrincipalClass="NSApplication", NSHighResolutionCapable=True,
                LSMinimumSystemVersion="13.0", LSApplicationCategoryType="public.app-category.games")
    if name in ("Elemental", "ShadowStrikeArena", "PocketParade"):
        info["NSLocalNetworkUsageDescription"] = "Connect to other players on your local network."
    (root / "Info.plist").write_bytes(plistlib.dumps(info))
    (root / "PkgInfo").write_bytes(b"APPL????")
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


def verify(game, packed, smoke):
    with tempfile.TemporaryDirectory() as folder:
        base = Path(folder)
        app = base / (game["name"] + ".app")
        exe = app / "Contents" / "MacOS" / game["name"]
        run("/usr/bin/ditto", "-x", "-k", packed, folder)
        check(list(base.iterdir()) == [app], "Unexpected top-level entry")
        check(digest(app / "Contents" / "Resources" / (game["name"] + ".pck")) == game["packSha256"],
              "Re-extracted pack mismatch")
        run("plutil", "-lint", app / "Contents" / "Info.plist")
        run("lipo", exe, "-verify_arch", "arm64", "x86_64")
        run("codesign", "--verify", "--deep", "--strict", "--all-architectures", app)
        if not smoke:
            return
        # No --main-pack here. The app must find its own shipped data without a project tree.
        result = subprocess.run([exe, "--headless", "--fixed-fps", "60", "--quit-after", "60"],
                                cwd=folder, timeout=150, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True)
        print(game["name"], platform.machine(), result.returncode, result.stdout[:2500], flush=True)
        check(result.returncode == 0 and "Godot Engine v4.8.stable" in result.stdout
              and "ERROR:" not in result.stdout and "Failed to load" not in result.stdout,
              "Mac runtime smoke failed for " + game["name"])


def main(smoke):
    CACHE.mkdir()
    OUT.mkdir()
    specs = [TEMPLATE]
    for g in GAMES:
        specs.append((f"https://github.com/khonager/core/releases/download/{g['tag']}/{g['asset']}",
                      g["asset"], g["size"], g["sha256"]))
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(fetch, specs))
    lines = []
    with tempfile.TemporaryDirectory() as folder:
        scratch = Path(folder)
        icon = runtime(scratch)
        for game in GAMES:
            path = archive(game, make_app(game, scratch, icon))
            verify(game, path, smoke)
            lines.append(f"{digest(path)}  {path.name}\n")
            print(path.name, path.stat().st_size, lines[-1], flush=True)
    (OUT / "SHA256SUMS").write_text("".join(lines))
    print("Universal packages checksum file digest", digest(OUT / "SHA256SUMS"))


if __name__ == "__main__":
    check(sys.argv[1:] in (["test"], ["rebuild"]), "Specify test or rebuild")
    main(sys.argv[1] == "test")
