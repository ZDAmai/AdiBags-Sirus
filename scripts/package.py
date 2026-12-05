"""Build an installable AdiBags archive, validating metadata and file layout."""
from pathlib import Path
import re
import hashlib
import zipfile
import struct

ROOT = Path(__file__).resolve().parents[1]
ADDON = ROOT / "AdiBags"
TOC = ADDON / "AdiBags.toc"
toc = TOC.read_text(encoding="utf-8-sig")
version = re.search(r"^## Version:\s*(\d+\.\d+\.\d+)\s*$", toc, re.M)
assert version, "TOC Version must be numeric major.minor.patch"
version = version.group(1)
assert "## Interface: 30300" in toc
assert "## X-Sirus-Update: https://github.com/ZDAmai/AdiBags-Sirus/tree/main/AdiBags" in toc
for raw in toc.splitlines():
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    path = (ADDON / line.replace("\\", "/")).resolve()
    assert ADDON in path.parents and path.is_file(), line
# Check the original quality textures are present and use legacy-compatible TGA.
for name, dimensions in (("SirusQualityRim", (64, 64)), ("SirusQualityWave", (128, 128))):
    data = (ADDON / "assets" / (name + ".tga")).read_bytes()
    assert data[2] == 2 and data[16:18] == bytes((32, 8)), name
    assert struct.unpack_from("<HH", data, 12) == dimensions, name
    assert len(data) == 18 + dimensions[0] * dimensions[1] * 4, name
files = sorted(p for p in ADDON.rglob("*") if p.is_file())
assert files and not any(p.is_symlink() for p in files)
dist = ROOT / "dist"
dist.mkdir(exist_ok=True)
archive = dist / f"AdiBags-Sirus-{version}.zip"
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for p in files:
        z.write(p, "AdiBags/" + p.relative_to(ADDON).as_posix())
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    assert len(z.namelist()) == len(files)
    assert z.read("AdiBags/AdiBags.toc").decode("utf-8-sig") == toc
    assert all(n.startswith("AdiBags/") for n in z.namelist())
(dist / "SHA256SUMS.txt").write_text(f"{hashlib.sha256(archive.read_bytes()).hexdigest()}  {archive.name}\n")
print(f"{archive.name}: {len(files)} files, {archive.stat().st_size} bytes")
