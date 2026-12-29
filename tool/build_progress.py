"""Bundle the seven-stage guide, screenshots and checklist for offline reading."""

from base64 import b64encode
from pathlib import Path
import re
import tempfile


ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
DESTINATION = ROOT / "dist/OnAgents-Seven-Stages.html"
SLOT = '<script id="embedded" type="application/octet-stream">'


def encode(path: Path) -> str:
    if path.is_symlink() or not path.resolve().is_relative_to(DOCS.resolve()):
        raise ValueError(f"Unexpected documentation path: {path.name}")
    return b64encode(path.read_bytes()).decode("ascii")


def render() -> str:
    def inline(match: re.Match) -> str:
        return f'src="data:image/png;base64,{encode(DOCS / match[1])}"'

    document = (DOCS / "progress.html").read_text(encoding="utf-8")
    if document.count(SLOT + "</script>") != 1:
        raise ValueError("The checklist placeholder is missing or ambiguous.")
    embedded, count = re.subn(r'src="(screenshots/[a-zA-Z0-9_-]+[.]png)"', inline, document)
    if not count or count != document.count("<img ") - 1:  # excludes the empty zoom dialog
        raise ValueError("The guide must only contain local screenshots and the zoom dialog.")
    return embedded.replace(SLOT, SLOT + encode(DOCS / "todo.html"))


def main() -> None:
    html = render()
    DESTINATION.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DESTINATION.parent) as temp:
        ready = Path(temp) / DESTINATION.name
        ready.write_text(html, encoding="utf-8")
        ready.replace(DESTINATION)
    print(DESTINATION)


if __name__ == "__main__":
    main()
