"""Bundle the seven-stage guide, screenshots and checklist for offline reading."""

import argparse
from base64 import b64encode
from collections import Counter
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


def with_stage_counts(document: str, checklist: str) -> str:
    # Publish only the checked-in baseline. A user's exported checklist has
    # its own data-view values and must never change the release snapshot.
    rows = re.findall(
        r'<article class="task" data-id="([^"]+)" data-stage="([1-7])" '
        r'data-base="(done|verify|open|hold)"',
        checklist,
    )
    ids = {number for number, _, _ in rows}
    total = Counter(stage for _, stage, _ in rows)
    done = Counter(stage for _, stage, state in rows if state == "done")
    if not rows or len(ids) != len(rows) or len(rows) != checklist.count('<article class="task"'):
        raise ValueError("Duplicate or malformed checklist task.")
    stages = re.findall(r'<article id="stage-([1-7])">', document)
    if stages != list("1234567") or set(total) != set(stages):
        raise ValueError("The guide and checklist must cover the same seven stages.")
    links = re.compile(r'(<a class="stage-tasks" href="todo[.]html#stage-([1-7])"[^>]*><span>)[^<]*(</span>)')
    if [item[1] for item in links.findall(document)] != stages:
        raise ValueError("Missing or misordered stage checklist links.")

    def caption(match: re.Match) -> str:
        stage = match[2]
        return f"{match[1]}已完成 {done[stage]} / {total[stage]} 项{match[3]}"

    return links.sub(caption, document)


def render(*, sync: bool = False) -> str:
    def inline(match: re.Match) -> str:
        return f'src="data:image/png;base64,{encode(DOCS / match[1])}"'

    guide = DOCS / "progress.html"
    original = guide.read_text(encoding="utf-8")
    checklist = DOCS / "todo.html"
    document = with_stage_counts(original, checklist.read_text(encoding="utf-8"))
    if document.count(SLOT + "</script>") != 1:
        raise ValueError("The checklist placeholder is missing or ambiguous.")
    embedded, count = re.subn(r'src="(screenshots/[a-zA-Z0-9_-]+[.]png)"', inline, document)
    if not count or count != document.count("<img ") - 1:  # excludes the empty zoom dialog
        raise ValueError("The guide must only contain local screenshots and the zoom dialog.")
    bundled = embedded.replace(SLOT, SLOT + encode(checklist))
    if sync and document != original:
        guide.write_text(document, encoding="utf-8")
    return bundled


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sync", action="store_true", help="Also update stage counts in docs/progress.html")
    html = render(sync=parser.parse_args().sync)
    DESTINATION.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DESTINATION.parent) as temp:
        ready = Path(temp) / DESTINATION.name
        ready.write_text(html, encoding="utf-8")
        ready.replace(DESTINATION)
    print(DESTINATION)


if __name__ == "__main__":
    main()
