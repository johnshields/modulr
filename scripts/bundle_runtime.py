"""bundle_runtime

Assemble and verify the private runtime for the macOS disk image.
"""

import base64
import hashlib
import os
import platform
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

PYTHON = "3.12.13"
MEDIA = "cherrystudio-ffmpeg-darwin-arm64-8.1.3-2.tgz"
DIGEST = "Zw/Tgmz5rearcj9bP0SFiGgkNOETbv8Zx8dW5vcMwCwOoaVKxo4RqU9Vqf7/YyALuuDhSQSk6VSZdF8zyqQHKw=="


def media_tools(runtime):
    archive = Path(".build/media-tools") / MEDIA
    archive.parent.mkdir(exist_ok=True)
    if not archive.exists():
        url = "https://registry.npmjs.org/@cherrystudio/ffmpeg-darwin-arm64/-/ffmpeg-darwin-arm64-8.1.3-2.tgz"
        subprocess.run(["curl", "-fsSL", "--retry", "3", url, "-o", archive], check=True)
    if hashlib.sha512(archive.read_bytes()).digest() != base64.b64decode(DIGEST):
        raise SystemExit(f"Incorrect FFmpeg archive checksum: {archive}")
    with tarfile.open(archive) as package:
        for name in ("ffmpeg", "ffprobe", "COPYING.GPLv3", "README.md"):
            member = package.getmember("package/" + name)
            if not member.isfile():
                raise SystemExit(f"Invalid FFmpeg archive entry: {name}")
            target = runtime / ("bin" if name.startswith("ff") else "ffmpeg-notices") / name
            target.parent.mkdir(exist_ok=True)
            with package.extractfile(member) as source, target.open("wb") as out:
                shutil.copyfileobj(source, out)
            if name.startswith("ff"):
                target.chmod(0o755)


def python_runtime(runtime):
    subprocess.run(["uv", "python", "install", "--no-bin", PYTHON], check=True)
    binary = Path(subprocess.check_output(
        ["uv", "python", "find", "--managed-python", PYTHON], text=True
    ).strip()).resolve()
    root = binary.parent.parent
    shutil.copy2(binary, runtime / "bin/python3")
    version = "python" + PYTHON.rsplit(".", 1)[0]
    stdlib = runtime / "lib" / version
    shutil.copytree(root / "lib" / version, stdlib, ignore=shutil.ignore_patterns(
        "__pycache__", "site-packages", "idlelib", "ensurepip", "tkinter", "_tkinter*.so", "config-*"
    ))
    shutil.copy2(root / "lib" / f"lib{version}.dylib", runtime / "lib")
    site = stdlib / "site-packages"
    subprocess.run([
        "uv", "pip", "install", "--python", binary, "--target", site,
        "--link-mode", "copy", "-r", "scripts/runtime-requirements.txt",
    ], check=True)
    shutil.rmtree(site / "bin", ignore_errors=True)


def sign_runtime(runtime):
    files = [*runtime.joinpath("bin").iterdir(), *runtime.rglob("*.so"), *runtime.rglob("*.dylib")]
    identity = os.getenv("DEVELOPER_ID") or "-"
    flags = ["--options", "runtime", "--timestamp"] if identity != "-" else []
    for path in files:
        if path.is_symlink():
            if not path.resolve().is_relative_to(runtime.resolve()):
                raise SystemExit(f"External runtime link: {path}")
            continue
        subprocess.run(["codesign", "--force", *flags, "--sign", identity, path],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)


def verify(runtime):
    env = {"PATH": f"{runtime}/bin:/usr/bin:/bin", "HOME": str(Path.home())}
    for tool in ("ffmpeg", "ffprobe", "sockseek"):
        subprocess.run([runtime / "bin" / tool, "--version" if tool == "sockseek" else "-version"],
                       env=env, check=True, stdout=subprocess.DEVNULL)
    subprocess.run([runtime / "bin/python3", "-I", "-B", "-c",
                    "import essentia.standard, librosa, madmom, mutagen, pyrekordbox, sqlcipher3, coolname, faker_music"],
                   env=env, check=True)
    subprocess.run([runtime / "bin/python3", "-EsB", runtime.parent / "scripts/analyze.py", "--help"],
                   env=env, check=True, stdout=subprocess.DEVNULL)


def main():
    if platform.machine() != "arm64":
        raise SystemExit("Build the standalone DMG on Apple silicon.")
    runtime = Path(sys.argv[1]).resolve() / "Contents/Resources/runtime"
    sockseek = shutil.which("sockseek")
    if not sockseek:
        raise SystemExit("Sockseek is required on the packaging Mac.")
    (runtime / "bin").mkdir(parents=True)
    shutil.copy2(sockseek, runtime / "bin/sockseek")
    media_tools(runtime)
    python_runtime(runtime)
    sign_runtime(runtime)
    verify(runtime)


if __name__ == "__main__":
    main()
