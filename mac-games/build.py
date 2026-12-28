"""Build a Universal Mac app from each pinned public game pack. Requires macOS."""
import concurrent.futures
import hashlib
import io
import json
from pathlib import Path
import plistlib
import shutil
import stat
import subprocess
import tempfile
import zipfile

from pack import convert

GAMES = json.loads(Path(__file__).with_name("games.json").read_text())

TPZ = "Godot_v4.6.3-stable_export_templates.tpz"
TEMPLATE = ("https://github.com/godotengine/godot-builds/releases/download/4.6.3-stable/" + TPZ,
            TPZ, 1255918323, "3fbe2c0e2dec9d537ab9ec97bcf8da91dcf23357fc51f67092dd068d839290a8")
LICENSES = [
    ("LICENSE.txt", "Godot-License.txt", 1149, "b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80"),
    ("COPYRIGHT.txt", "Godot-Notices.txt", 99790, "b3330849267d56ddd3d62a513817506606c2195034411fe05859f0140bff9d8a"),
]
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
        mac = read_member(tpz, "templates/macos.zip", 127052403)
    check(hashlib.sha256(mac).hexdigest() == "700a5759952b2260b7d894dc9bc4908d99ce9abe2964a76c6d2bddd4af4738b2",
          "Template archive mismatch")
    with zipfile.ZipFile(io.BytesIO(mac)) as z:
        data = read_member(z, "macos_template.app/Contents/MacOS/godot_macos_release.universal", 184757632)
        check(hashlib.sha256(data).hexdigest() == "5a65c5e1fc81bb7816b03e1be1f902de58c1ff4b71b9a83973665f35d4f4e737",
              "Engine mismatch")
        (scratch / "engine").write_bytes(data)
        return read_member(z, "macos_template.app/Contents/Resources/icon.icns", 67500)


def resources(game, dest):
    pck = dest / (game["name"] + ".pck")
    convert(CACHE / game["asset"], pck)
    check(digest(pck) == game["packSha256"], "Pack mismatch")
    for _, name, _, _ in LICENSES:
        shutil.copyfile(CACHE / name, dest / name)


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


def verify(game, packed):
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
        run("codesign", "--verify", "--strict", "--all-architectures", "--deep", app)
        # First launch the exact final archive. Exported Godot apps need not
        # allow an external --script, so drive the menu from a disposable
        # copy with one additional autoload. Do not edit the archive itself.
        def check_launch(binary, frames, marker):
            result = subprocess.run([binary, "--headless", "--fixed-fps", "60",
                                     "--quit-after", str(frames)],
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    text=True, timeout=155, cwd=folder)
            print(result.stdout[-3000:], flush=True)
            check(result.returncode == 0 and marker in result.stdout and
                  "ERROR:" not in result.stdout and "Failed to load" not in result.stdout,
                  "Mac smoke failed for " + game["name"])

        check_launch(exe, 120, "Godot Engine v4.6.3.stable")
        with tempfile.TemporaryDirectory() as checkdir:
            copy = Path(checkdir) / app.name
            shutil.copytree(app, copy)
            pack = copy / "Contents" / "Resources" / (game["name"] + ".pck")
            pack.unlink()
            convert(CACHE / game["asset"], pack, test_only=True)
            run("codesign", "--force", "--timestamp=none", "--sign", "-", copy)
            run("codesign", "--verify", "--strict", "--all-architectures", "--deep", copy)
            check_launch(copy / "Contents" / "MacOS" / game["name"], 490, "WITNESS PASS:")
        check(digest(app / "Contents" / "Resources" / (game["name"] + ".pck")) == game["packSha256"],
              "Final pack changed")


def main():
    CACHE.mkdir()
    OUT.mkdir()
    specs = [TEMPLATE]
    for file, name, size, sha in LICENSES:
        specs.append(("https://raw.githubusercontent.com/godotengine/godot/4.6.3-stable/" + file, name, size, sha))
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
            verify(game, path)
            lines.append(f"{digest(path)}  {path.name}\n")
            print(path.name, path.stat().st_size, lines[-1], flush=True)
    (OUT / "SHA256SUMS").write_text("".join(lines))
    print("Universal packages checksum file digest", digest(OUT / "SHA256SUMS"))


if __name__ == "__main__":
    main()
