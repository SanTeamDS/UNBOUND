#!/usr/bin/env python3
"""Hydrate six licensed runtime dependencies from an already-authorized local M1 archive."""
import argparse
import hashlib
import os
from pathlib import Path
import stat
import tempfile
import zipfile

ARCHIVE_SHA256 = "9485903c9c3872e8fbf75739cb942c3b4f837dc9318ac33a516172a06e25a501"
ARCHIVE_SIZE = 30921325
ASSETS = {
    "equipment_native.res": (122903, "747d42a768df028d251018ce88ee741ca9bcb09ab9fb52e41f491575db8eb3f1"),
    "jump_native.res": (180460, "3fd3dcfbe4fffff2b8b5ff0e359976be384459470c32b1e87c0ab8b7213f111a"),
    "kevin_ground_native.res": (531522, "9c87627cb99db30782d984cb8c7fda2ac73121818d7c676f99904e459996a9a8"),
    "landing_motion.res": (99326, "e6877ef88e4479627e462cae2f22beb3efe950492873846e9d92281c9bd94fb5"),
    "native_body.scn": (768787, "dfb417d023dd9b9c847759d5624b9471613e8b05fdc3f4130228d3c73ae2705c"),
    "parkour_native.res": (124520, "07a427f47882d7519ac5178d43420d0f5ca443ba293e6d2e7bccb1b56a8a9058"),
}
def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()
def check_path(path, directory=False):
    """Reject symlinks/reparse points, even when the expected file does not exist."""
    try:
        s = path.lstat()
    except FileNotFoundError:
        return
    if stat.S_ISLNK(s.st_mode) or getattr(s, "st_file_attributes", 0) & 0x400:
        raise ValueError(f"Unsafe linked target: {path}")
    if not (stat.S_ISDIR(s.st_mode) if directory else stat.S_ISREG(s.st_mode)):
        raise ValueError(f"Unexpected target type: {path}")
def hydrate(archive, root):
    root = root.absolute()
    check_path(root, True)
    project = root / "godot"
    check_path(project, True)
    if not (project / "project.godot").is_file():
        raise ValueError("This tool must run inside the UNBOUND source checkout.")
    out = project / "native_assets"
    check_path(out, True)
    if archive.stat().st_size != ARCHIVE_SIZE or digest(archive) != ARCHIVE_SHA256:
        raise ValueError("Archive differs from the authorized M1 snapshot; nothing extracted.")
    blobs = {}
    with zipfile.ZipFile(archive) as z:
        for name, (size, sha) in ASSETS.items():
            entry = "UNBOUND/godot/native_assets/" + name
            matches = [i for i in z.infolist() if i.filename == entry]
            if len(matches) != 1:
                raise ValueError(f"Expected one archive entry: {entry}")
            i = matches[0]
            if i.is_dir() or stat.S_ISLNK(i.external_attr >> 16) or i.file_size != size:
                raise ValueError(f"Invalid permitted resource: {entry}")
            blob = z.read(i)
            if hashlib.sha256(blob).hexdigest() != sha:
                raise ValueError(f"Resource digest mismatch: {name}")
            blobs[name] = blob
    # Fixed allowlist paths only; all six validated before writing anything.
    for name in blobs:
        dest = out / name
        check_path(dest)
        if dest.exists() and digest(dest) != ASSETS[name][1]:
            raise ValueError(f"Local file differs, preserved: {name}. Nothing extracted.")
    out.mkdir(exist_ok=True)
    for name, blob in blobs.items():
        dest = out / name
        check_path(out, True)
        check_path(dest)
        if dest.exists():
            if digest(dest) != ASSETS[name][1]:
                raise ValueError(f"Local file differs, preserved: {name}")
            continue
        # Create complete temp file and install exclusively (no replacement).
        fd, tmp = tempfile.mkstemp(prefix=".hydrate-", dir=out)
        try:
            with os.fdopen(fd, "wb") as stream:
                stream.write(blob)
                stream.flush()
                os.fsync(stream.fileno())
            os.link(tmp, dest)
        finally:
            os.unlink(tmp)
    for name, (_, sha) in ASSETS.items():
        check_path(out / name)
        if digest(out / name) != sha:
            raise ValueError(f"Verification failed: {name}")
    print("Verified 6/6 licensed local runtime dependencies. Keep them out of Git.")
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="already-authorized private M1 full-source ZIP")
    args = parser.parse_args()
    try:
        hydrate(args.archive, Path(__file__).absolute().parent.parent)
    except (OSError, ValueError, zipfile.BadZipFile) as exc:
        parser.exit(1, f"Hydration stopped: {exc}\n")
if __name__ == "__main__":
    main()
