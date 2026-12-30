"""Bundle the seven-stage guide, screenshots and checklist for offline reading."""

import argparse
from base64 import b64encode
from collections import Counter
import json
from pathlib import Path
import re
import tempfile

from client_config import client_version


ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
DESTINATION = ROOT / "dist/OnAgents-Seven-Stages.html"
SLOT = '<script id="embedded" type="application/octet-stream">'


def encode(path: Path) -> str:
    if path.is_symlink() or not path.resolve().is_relative_to(DOCS.resolve()):
        raise ValueError(f"Unexpected documentation path: {path.name}")
    return b64encode(path.read_bytes()).decode("ascii")


def with_checklist_counts(checklist: str) -> str:
    """Keep the non-JavaScript counters consistent with the checked-in tasks."""
    remaining = {}
    p0 = 0
    counts = Counter()

    def module(match: re.Match) -> str:
        nonlocal p0
        key, priority = match[1], match[2]
        statuses = re.findall(r'data-base="([^"]+)"', match[0])
        if not statuses or key in remaining:
            raise ValueError("Missing tasks or duplicate checklist module.")
        counts.update(statuses)
        total, completed = len(statuses), statuses.count("done")
        remaining[key] = total - completed
        if priority == "P0":
            p0 += remaining[key]
        text = re.sub(
            r'<span class="counter">[0-9]+ / [0-9]+</span>',
            f'<span class="counter">{completed} / {total}</span>', match[0],
        )
        return re.sub(r'<progress value="[0-9]+" max="[0-9]+"',
                      f'<progress value="{completed}" max="{total}"', text)

    updated = re.sub(
        r'<section class="module" id="([^"]+)" data-priority="(P[0-3])".*?</section>',
        module, checklist, flags=re.S,
    )
    total = sum(counts.values())
    if not total or total != checklist.count('<article class="task"'):
        raise ValueError("Each task must belong to a checklist module.")
    pending = total - counts["done"]
    remaining["all"] = pending
    counts.update({"all": total, "pending": pending})
    for field, values in (("module", remaining), ("state", counts)):
        updated = re.sub(
            rf'(data-{field}="([^"]+)"[^>]*>.*?<span class="counter">)[0-9]+(</span>)',
            lambda match: f"{match[1]}{values[match[2]]}{match[3]}", updated,
        )
    updated = re.sub(r'剩余 [0-9]+ 项', f'剩余 {p0} 项', updated)
    return re.sub(r'共 [0-9]+ 项，[0-9]+ 项未完成', f'共 {total} 项，{pending} 项未完成', updated)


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

    counts = Counter(state for _, _, state in rows)
    filters = re.compile(r'(<a href="todo[.]html#state-([a-z]+)"[^>]*>[^<]*<b>)[^<]*(</b>)')
    if [item[1] for item in filters.findall(document)] != ["done", "open", "verify", "hold"]:
        raise ValueError("The overview must link to every checklist status.")

    def overview(match: re.Match) -> str:
        suffix = f" / {len(rows)}" if match[2] == "done" else ""
        return f"{match[1]}{counts[match[2]]}{suffix}{match[3]}"

    document = filters.sub(overview, links.sub(caption, document))
    version, build = client_version()
    document, count = re.subn(
        r'<span data-build>[^<]*</span>', f'<span data-build>{version}+{build}</span>', document,
    )
    if count != 2:
        raise ValueError("The release header and footer must both identify the client build.")
    # Local marks use the exact same edition and task IDs as the bundled
    # checklist. Include only validated identifiers and status metadata.
    edition = re.search(r'<html [^>]*data-edition="([A-Za-z0-9._-]+)"', checklist)
    if not edition or any(not re.fullmatch(r'[A-Z0-9-]+', key) for key in ids):
        raise ValueError("Invalid checklist edition or task ID.")
    index = json.dumps({"edition": edition[1], "tasks": rows}, separators=(',', ':'))
    document, count = re.subn(
        r'(<script id="task-index" type="application/json">)[^<]*(</script>)',
        lambda m: m[1] + index + m[2], document,
    )
    if count != 1:
        raise ValueError("Missing checklist index in guide.")
    return document


def render(*, sync: bool = False) -> str:
    def inline(match: re.Match) -> str:
        return f'src="data:image/png;base64,{encode(DOCS / match[1])}"'

    guide = DOCS / "progress.html"
    original = guide.read_text(encoding="utf-8")
    checklist = DOCS / "todo.html"
    if checklist.is_symlink():
        raise ValueError("Unexpected checklist path.")
    source = checklist.read_text(encoding="utf-8")
    tasks = with_checklist_counts(source)
    document = with_stage_counts(original, tasks)
    if document.count(SLOT + "</script>") != 1:
        raise ValueError("The checklist placeholder is missing or ambiguous.")
    embedded, count = re.subn(r'src="(screenshots/[a-zA-Z0-9_-]+[.]png)"', inline, document)
    if not count or count != document.count("<img ") - 1:  # excludes the empty zoom dialog
        raise ValueError("The guide must only contain local screenshots and the zoom dialog.")
    bundled = embedded.replace(SLOT, SLOT + b64encode(tasks.encode("utf-8")).decode("ascii"))
    if sync and source != tasks:
        checklist.write_text(tasks, encoding="utf-8")
    if sync and document != original:
        guide.write_text(document, encoding="utf-8")
    return bundled


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sync", action="store_true", help="Update both HTML sources with the checked-in task totals and client version")
    html = render(sync=parser.parse_args().sync)
    DESTINATION.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DESTINATION.parent) as temp:
        ready = Path(temp) / DESTINATION.name
        ready.write_text(html, encoding="utf-8")
        ready.replace(DESTINATION)
    print(DESTINATION)


if __name__ == "__main__":
    main()
