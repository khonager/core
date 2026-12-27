"""Manual, per-user Core installs for x86_64 NixOS."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile

HERE = Path(__file__).resolve().parent
DATA = Path(os.getenv("XDG_DATA_HOME") or Path.home() / ".local/share")
ROOT = DATA / "khonager-core"
APPS = {
    "core": "core", "trans": "Trans", "typesync": "TypeSync",
    "trace": "Trace", "majika": "Majika", "dreamcord": "dreamcord",
    "gram": "gram", "riverfold": "Riverfold", "tipstroke": "pantheon",
    "adwise": "adwise", "roid": "roid", "unai": "UNAI",
}


def run(*args, cwd=None):
    sp.run(args, cwd=cwd, stdout=sys.stderr, check=True)


def nix_package(app):
    # Only match known package executables, never unrelated commands like trace.
    if app not in ("typesync", "tipstroke"):
        return None
    command = shutil.which(app)
    if not command:
        return None
    binary = Path(command).resolve()
    if not binary.is_relative_to("/nix/store"):
        return None
    return binary


def tipstroke_channel():
    saved = ROOT / "tipstroke/current/channel"
    if saved.is_file():
        return saved.read_text().strip()
    return "unstable" if "-tipstroke-unstable-" in str(nix_package("tipstroke")) else "stable"


def refresh_launcher():
    # The user's QuickShell app-launcher caches XDG entries. Other desktops
    # discover the .desktop files themselves.
    launcher = shutil.which("app-launcher")
    if launcher and (Path.home() / ".cache/app-launcher.cache.version").exists():
        try:
            sp.run([launcher, "--refresh-cache"], stdout=sp.PIPE, stderr=sp.STDOUT)
        except OSError as error:
            print(error, file=sys.stderr)


def flutter(app, source, dest):
    tools = source / "scripts/linux" if app == "core" else HERE
    project = source / "apps/core" if app == "core" else source
    if app == "dreamcord":
        run("bash", "tools/prepare-transcription-model.sh", cwd=source)
    if app == "trans":
        config = ROOT / "trans/.env"
        if config.is_file():
            shutil.copyfile(config, source / ".env")
        else:
            (source / ".env").touch()
    if app == "core":
        runner = project / "linux/runner/my_application.cc"
        runner.write_text(runner.read_text().replace('"Core Dev"', '"Core"'))
        (dest / "manager").mkdir()
        for name in ("manager.py", "flake.nix", "flake.lock"):
            shutil.copyfile(tools / name, dest / "manager" / name)
    # Keep the toolchain's shared libraries live across nix-collect-garbage.
    shell = app if app in ("trace", "trans", "dreamcord", "majika") else "default"
    run("nix", "develop", f"path:{tools}#{shell}", "--profile", dest / "environment",
        "-c", "flutter", "build", "linux", "--release", cwd=project)
    bundle = project / "build/linux/x64/release/bundle"
    binary = next(p.name for p in bundle.iterdir() if p.is_file() and os.access(p, os.X_OK))
    shutil.copytree(bundle, dest / "bundle")
    return [f"bundle/{binary}"]


def build(app, source, dest):
    if app in ("typesync", "tipstroke"):
        target = "default"
        if app == "tipstroke":
            target = "tipstroke-unstable" if tipstroke_channel() == "unstable" else "tipstroke"
            (dest / "channel").write_text(tipstroke_channel())
        run("nix", "build", "--out-link", dest / "package", f".#{target}", cwd=source)
        return [f"package/bin/{app}"]
    if app in ("gram", "riverfold"):
        run("nix", "build", "--out-link", dest / "engine", f"path:{HERE}#godot")
        game = source if app == "gram" else source / "RiverfoldPrototype"
        shutil.copytree(game, dest / "game", ignore=shutil.ignore_patterns(".git"))
        run(dest / "engine/bin/godot", "--headless", "--path", dest / "game", "--import")
        return ["engine/bin/godot", "--path", "game"]
    return flutter(app, source, dest)


def activate(app, dest, revision, argv):
    home = dest.parent
    if not os.access(dest / argv[0], os.X_OK):
        raise RuntimeError("Missing executable in build output")
    (dest / "revision").write_text(revision)
    (dest / "argv.json").write_text(json.dumps(argv))
    core = ROOT / "core/current"
    manager = core / "manager/manager.py"
    icons = core / "bundle/data/flutter_assets/assets/icons"
    icon = icons / f"{app}.png"
    name = {"core": "Core", "tipstroke": "TipStroke", "adwise": "AdWise"}.get(app, APPS[app])
    entries = DATA / "applications"
    entries.mkdir(parents=True, exist_ok=True)
    entry = entries / f"khonager-core-{app}.desktop"
    path = str(manager).replace("%", "%%")
    if any(c in path for c in '"$\\`\n'):
        raise RuntimeError("Unsupported character in launcher path")
    classes = {"core": "dev.khonager.core.dev", "majika": "com.majika.majika"}
    window = f"StartupWMClass={classes[app]}" if app in classes else ""
    temp = entry.with_suffix(".tmp")
    temp.write_text(f"""[Desktop Entry]
Type=Application
Name={name}{'' if app == 'core' else ' (Core)'}
Exec=python3 "{path}" open {app}
Icon={icon if app == 'core' or icon.exists() else icons / 'core.png'}
Terminal=false
Categories=Utility;
{window}
""")
    temp.replace(entry)
    current = home / "current"
    previous = current.resolve() if current.exists() else None
    link = home / "next"
    link.unlink(missing_ok=True)
    link.symlink_to(dest.name)
    link.replace(current)
    refresh_launcher()
    for old in home.glob("version-*"):
        if old not in (dest, previous):
            shutil.rmtree(old, ignore_errors=True)


def install(app, force=False):
    home = ROOT / app
    home.mkdir(parents=True, exist_ok=True)
    with (home / "lock").open("w") as lock, tempfile.TemporaryDirectory() as work:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError("An installation is already running for this app.")
        source = Path(work) / "source"
        branch = ["--branch", "unstable"] if app == "riverfold" else []
        url = f"https://github.com/khonager/{APPS[app]}.git"
        current = home / "current/revision"
        if not force and app != "tipstroke" and current.exists():
            ref = "refs/heads/unstable" if branch else "HEAD"
            remote = sp.check_output(
                ["git", "ls-remote", "--exit-code", url, ref], text=True
            ).split()[0]
            if remote == current.read_text():
                return remote
        run("git", "clone", "--depth=1", *branch, url, source)
        rev = sp.check_output(["git", "rev-parse", "HEAD"], cwd=source, text=True).strip()
        if app == "tipstroke":
            channel = "tipstroke-" + tipstroke_channel()
            run("nix", "flake", "update", "--refresh", channel, cwd=source)
            nodes = json.loads((source / "flake.lock").read_text())["nodes"]
            rev = nodes[channel]["locked"]["narHash"].removeprefix("sha256-")
        if not force and current.exists() and current.read_text() == rev:
            return rev
        dest = Path(tempfile.mkdtemp(prefix="version-", dir=home))
        try:
            argv = build(app, source, dest)
            activate(app, dest, rev, argv)
        finally:
            if (home / "current").resolve() != dest:
                shutil.rmtree(dest, ignore_errors=True)
        return rev


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["install", "open", "rebuild"])
    parser.add_argument("app", choices=APPS)
    args = parser.parse_args()
    if args.action == "open":
        current = ROOT / args.app / "current"
        if not current.exists() and (binary := nix_package(args.app)):
            os.execv(binary, [str(binary)])
        current = current.resolve(strict=True)
        argv = json.loads((current / "argv.json").read_text())
        if args.app == "core":
            os.environ["CORE_LINUX_MANAGER"] = str(current / "manager/manager.py")
            os.environ["CORE_LINUX_HOME"] = str(ROOT)
            os.environ["CORE_NIX_PACKAGES"] = json.dumps({
                app: binary.parent.parent.name.split("-", 1)[-1]
                for app in APPS if (binary := nix_package(app))
            })
        os.chdir(current)
        os.execv(current / argv[0], argv)
    os.environ["GIT_TERMINAL_PROMPT"] = "0"
    print(install(args.app, args.action == "rebuild"))


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, sp.CalledProcessError) as error:
        sys.exit(str(error))
