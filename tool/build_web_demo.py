"""Build the local-only UI review from the locked Flutter client on Debian."""

from pathlib import Path
import shutil
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile

from fontTools.ttLib import TTFont


ROOT = Path(__file__).resolve().parent.parent
FONT = Path("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
LICENSE = Path("/usr/share/doc/fonts-noto-cjk/copyright")


def build(stage: Path) -> None:
    # Keep desktop and mobile bundles free of the web font. The two packages
    # retain their existing relative paths and the client's dependency lock.
    for package in ("apps/client", "packages/demo"):
        src, dst = ROOT / package, stage / package
        shutil.copytree(src / "lib", dst / "lib")
        for name in ("pubspec.yaml", "pubspec.lock"):
            shutil.copyfile(src / name, dst / name)

    client = stage / "apps/client"
    shutil.copytree(ROOT / "apps/client/assets", client / "assets")
    web = client / "web"
    shutil.copytree(ROOT / "tool/web_demo", web)
    shutil.copyfile(ROOT / "apps/client/linux/runner/onagents.png", web / "favicon.png")
    shutil.copyfile(LICENSE, web / "Noto-OFL.txt")
    with TTFont(FONT, fontNumber=2, recalcTimestamp=False) as font:
        if font["name"].getDebugName(1) != "Noto Sans CJK SC":
            raise RuntimeError("Expected Noto Sans CJK SC in fonts-noto-cjk.")
        font.save(client / "NotoSansCJKsc-Regular.otf")

    # CanvasKit otherwise fetches its default Roboto family from an external CDN.
    with (client / "pubspec.yaml").open("a", encoding="utf-8") as spec:
        spec.write("\n  fonts:\n")
        for family in ("Noto Sans CJK SC", "Roboto"):
            spec.write(
                f"    - family: {family}\n      fonts:\n"
                "        - asset: NotoSansCJKsc-Regular.otf\n"
            )

    subprocess.run(["flutter", "pub", "get", "--enforce-lockfile"], cwd=client, check=True)
    subprocess.run(
        [
            "flutter", "build", "web", "--release", "--no-pub",
            "--no-web-resources-cdn", "--pwa-strategy=none", "--base-href", "/",
        ],
        cwd=client,
        check=True,
    )
    out = client / "build/web"
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    version = next(
        line.split()[1].split("+")[0]
        for line in (client / "pubspec.yaml").read_text(encoding="utf-8").splitlines()
        if line.startswith("version:")
    )
    archive = dist / f"OnAgents-{version}-web-demo.zip"
    with ZipFile(archive, "w", compression=ZIP_DEFLATED) as bundle:
        for item in sorted(out.rglob("*")):
            if item.is_file() and item.suffix != ".symbols" and not item.name.startswith("."):
                bundle.write(item, item.relative_to(out))
    print(archive)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="onagents-review-") as temp:
        build(Path(temp))
