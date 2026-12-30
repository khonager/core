"""Assemble Gram 0.1.2 from its packed runtime and pinned Godot 4.8 runners."""
import gzip
import hashlib
import io
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import zipfile

def checked(data, sha):
    if hashlib.sha256(data).hexdigest() != sha:
        raise ValueError("Distribution payload mismatch")
    return data

source = Path(sys.argv[1]) if len(sys.argv) == 2 else Path.cwd()
out = Path("out")
out.mkdir(exist_ok=True)
linux = source / "OddShift-1.6.0-Linux-x86_64.tar.gz"
windows = source / "OddShift-1.6.0-Windows-x86_64.zip"
checked(linux.read_bytes(), "a196b43e4af7b9a03db6b1046ae285d401f81a887b2e366c8ce819c8231a5b46")
checked(windows.read_bytes(), "ecd2be25fa20302960cd228f2d4ffd4ca62ac7cbac69bdb848946f23561d1b6d")
with tarfile.open(linux) as t:
    linux_runner = checked(t.extractfile("OddShift-Linux/OddShift.x86_64").read(),
                           "b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535")
with zipfile.ZipFile(windows) as z, tempfile.TemporaryDirectory() as tmp:
    win_runner = checked(z.read("OddShift-Windows/OddShift.exe"),
                         "582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb")
    base = Path(tmp) / "base.pck"
    base.write_bytes(checked(z.read("OddShift-Windows/OddShift.pck"),
                             "2a71fce897f75f3c84cec53f4f58d9cf8353367968f2d2af4f9eb6b7e45befe5"))
    delta = Path("distribution/desktop.zst")
    checked(delta.read_bytes(), "2962e7c7fb0d06d3cb2cc6449e15dc0e9ee7038100edfde67704a7d0211d5ae0")
    pack = checked(subprocess.check_output(["zstd", "-dq", "--patch-from=" + str(base), str(delta), "-c"]),
                   "55f0e292ac87073d2086f0a3ea30e7065eff7b213ee3257dfaaae6d26cfc10db")
    shared = [("Gram.pck", pack)]
    for filename in ["Godot-License.txt", "Godot-Notices.txt"]:
        shared.append((filename, z.read("OddShift-Windows/" + filename)))

with zipfile.ZipFile(out / "Gram-0.1.2-Windows-x86_64.zip", "w") as z:
    for name, data in [("Gram.exe", win_runner), *shared]:
        item = zipfile.ZipInfo("Gram-Windows/" + name, (2026, 12, 27, 0, 0, 0))
        item.external_attr = 0o100644 << 16
        z.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)

with (out / "Gram-0.1.2-Linux-x86_64.tar.gz").open("wb") as raw, \
        gzip.GzipFile(filename="", fileobj=raw, mode="wb", mtime=0, compresslevel=6) as gz, \
        tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as t:
    for name, data in [("Gram.x86_64", linux_runner), *shared]:
        item = tarfile.TarInfo("Gram-Linux/" + name)
        item.size = len(data)
        item.mode = 0o755 if name == "Gram.x86_64" else 0o644
        t.addfile(item, io.BytesIO(data))
subprocess.run(["sha256sum", "-c", "../distribution/Gram-0.1.2.sha256"], cwd=out, check=True)
