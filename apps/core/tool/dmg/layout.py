"""Create and independently read back a Core installer volume without scripting Finder."""
import hashlib
import json
import os
import plistlib
import stat
import subprocess
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias

ICONS = {"Core.app": (172, 185), "Applications": (508, 185)}
WINDOW = {
    "WindowBounds": "{{140, 120}, {680, 442}}",
    "ShowStatusBar": False, "ShowToolbar": False, "ShowSidebar": False,
    "ContainerShowSidebar": False, "ShowPathbar": False, "ShowTabView": False,
    "PreviewPaneVisibility": False, "SidebarWidth": 0,
}
VIEW = {
    "viewOptionsVersion": 1, "backgroundType": 2, "arrangeBy": "none",
    "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
    "labelOnBottom": True, "showIconPreview": True, "showItemInfo": False,
    "textSize": 14.0, "iconSize": 104.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
}
BACKGROUND = ".background/Core.tiff"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def manifest(app):
    require(not app.is_symlink() and app.is_dir() and app.name == "Core.app", "Bad Core.app")
    app = app.resolve(strict=True)
    entries = {}
    for path in [app, *app.rglob("*")]:
        name = path.relative_to(app).as_posix()
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            target = os.readlink(path)
            require(not os.path.isabs(target) and ".." not in Path(target).parts,
                    f"Unsafe link {name}")
            require(path.resolve(strict=True).is_relative_to(app), f"External link {name}")
            entries[name] = ["link", target]
        elif stat.S_ISDIR(mode):
            require(mode & stat.S_IXUSR, f"Inaccessible directory {name}")
            entries[name] = ["dir", mode & 0o111]
        else:
            require(stat.S_ISREG(mode) and not mode & 0o6000, f"Invalid member {name}")
            entries[name] = ["file", mode & 0o111, digest(path)]

    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == "dev.khonager.core" and
            info["CFBundleExecutable"] == "Core", "Unexpected Core identity")
    runners = [app / "Contents/MacOS/Core"]
    for framework in (app / "Contents/Frameworks").glob("*.framework"):
        runners.append(framework / "Versions/A" / framework.stem)
    require(len(runners) > 1, "Missing Flutter frameworks")
    # App.framework is a dynamically loaded library and can legitimately be 0644.
    require(os.access(runners[0], os.X_OK), "Core is not executable")
    for runner in runners:
        require(stat.S_ISREG(runner.lstat().st_mode), f"Missing code {runner.name}")
        subprocess.run(["/usr/bin/lipo", runner, "-verify_arch", "arm64", "x86_64"], check=True)
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict",
                    "--all-architectures", "--verbose=2", app], check=True)
    print(f"Build {info['CFBundleVersion']}, {len(entries)} entries, "
          f"{len(runners)} universal executables, "
          f"{sum(v[0] == 'link' for v in entries.values())} links")
    return entries


def write_layout(volume):
    alias = Alias.for_file(str(volume / BACKGROUND))
    # Do not serialize the build runner's temporary mount path.
    alias.volume.posix_path = "/Volumes/Install Core"
    with DSStore.open(str(volume / ".DS_Store"), "w+") as store:
        store["."]["vSrn"] = (b"long", 1)
        store["."]["bwsp"] = WINDOW
        store["."]["icvp"] = {**VIEW, "backgroundImageAlias": alias.to_bytes()}
        store["."]["icvl"] = (b"type", b"icnv")
        for name, position in ICONS.items():
            store[name]["Iloc"] = position


def inspect_layout(volume, work):
    visible = {p.name for p in volume.iterdir() if not p.name.startswith(".")}
    require(visible == set(ICONS), f"Unexpected installer items {visible}")
    require(os.readlink(volume / "Applications") == "/Applications", "Wrong shortcut")
    image = volume / BACKGROUND
    require(not image.is_symlink() and image.is_file() and image.stat().st_size > 0
            and digest(image) == digest(work / "Core.tiff"), "Background changed")
    with DSStore.open(str(volume / ".DS_Store"), "r") as store:
        require(store["."]["icvl"] == (b"type", b"icnv"), "Icon view missing")
        require(store["."]["bwsp"] == WINDOW, "Finder window changed")
        view = store["."]["icvp"]
        alias = Alias.from_bytes(view.pop("backgroundImageAlias"))
        require(view == VIEW, "Finder settings changed")
        require(alias.target.posix_path == "/" + BACKGROUND
                and alias.volume.name == "Install Core"
                and alias.target.cnid == Alias.for_file(str(image)).target.cnid, "Broken Finder background alias")
        for name, position in ICONS.items():
            require(store[name]["Iloc"] == position, f"Wrong position for {name}")


def main(action, path, work):
    receipt = work / "source.json"
    if action == "source":
        receipt.write_text(json.dumps(manifest(path), sort_keys=True))
        return
    require(os.path.ismount(path), "Expected a mounted disk image")
    readonly = bool(os.statvfs(path).f_flag & os.ST_RDONLY)
    if action == "layout":
        require(not readonly, "Expected staging mount")
        write_layout(path)
    else:
        require(action == "verify" and readonly, "Expected read-only installer mount")
    inspect_layout(path, work)
    original = json.loads(receipt.read_text())
    packaged = manifest(path / "Core.app")
    changed = sorted(k for k in original.keys() | packaged.keys() if original.get(k) != packaged.get(k))
    require(not changed, f"Packaged app differs from source at {changed[:5]}")
    print(f"{action} passed. Finder layout, Applications link and Core match.")


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]))
