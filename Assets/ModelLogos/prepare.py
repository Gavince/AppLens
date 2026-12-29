"""Prepare verified local icons without committing binary assets."""
from pathlib import Path
import hashlib
import subprocess
import tarfile
import tempfile

root = Path(__file__).resolve().parent
cache = root.parents[1] / ".build" / "ModelLogos"
cache.mkdir(parents=True, exist_ok=True)
url = "https://registry.npmjs.org/@lobehub/icons-static-png/-/icons-static-png-2.13.0.tgz"
archive_sha = "ca888e202e13d8c6dd635b266c56fed192964d8a0c07ed65efc5666b53609ad1"
missing = {}


def matches(data, digest):
    return hashlib.sha256(data).hexdigest() == digest


for line in (root / "SHA256SUMS").read_text().splitlines():
    digest, name = line.split()
    if Path(name).name != name:
        raise SystemExit("Invalid asset name")
    target = cache / name
    source = root / name
    if source.is_file() and matches(source.read_bytes(), digest):
        target.write_bytes(source.read_bytes())
    elif not target.is_file() or not matches(target.read_bytes(), digest):
        if not name.endswith(".png"):
            raise SystemExit("Missing or modified license")
        missing[name] = digest

if missing:
    with tempfile.TemporaryDirectory() as temp:
        archive = Path(temp) / "icons.tgz"
        subprocess.run(["curl", "-fsSL", "--proto", "=https", "--retry", "2",
                        "--max-time", "120", "-o", str(archive), url], check=True)
        if not matches(archive.read_bytes(), archive_sha):
            raise SystemExit("Icon archive checksum mismatch")
        with tarfile.open(archive) as package:
            for name, digest in missing.items():
                brand, theme = Path(name).stem.split("-")
                suffix = "" if brand in ("openai", "grok") else "-color"
                data = package.extractfile(f"package/{theme}/{brand}{suffix}.png").read()
                if not matches(data, digest):
                    raise SystemExit(f"Icon checksum mismatch: {name}")
                (cache / name).write_bytes(data)
