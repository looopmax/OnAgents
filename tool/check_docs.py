"""Validate local links in the product, protocol and developer guides, offline."""

from pathlib import Path
import re
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
GUIDES = ("README.md", "apps/client/README.md", "apps/host/README.md",
          "protocols/README.md", "crates/README.md")
LINK = re.compile(r"\[[^]\n]*\]\(([^) ]+)\)")


def anchors(source: str) -> set[str]:
    result = set(re.findall(r'\bid="([^"]+)"', source))
    for title in re.findall(r"^#{1,6} +(.+)", source, re.M):
        slug = re.sub(r"[^\w \-]", "", title.strip().lower()).replace(" ", "-")
        name = slug
        i = 0
        while name in result:
            i += 1
            name = f"{slug}-{i}"
        result.add(name)
    return result


def check(root: Path, files: list[Path]) -> tuple[int, list[str]]:
    cache: dict[Path, set[str]] = {}
    problems = []
    total = 0
    for file in files:
        data = file.read_text(encoding="utf-8")
        for match in LINK.finditer(data):
            uri = urlsplit(match[1])
            if uri.scheme or uri.netloc:
                continue
            total += 1
            path = (file.parent / unquote(uri.path)).resolve() if uri.path else file
            fragment = unquote(uri.fragment)
            if not path.is_relative_to(root) or not path.exists():
                detail = "missing target"
            elif not fragment or path.suffix != ".md" or not path.is_file():
                continue
            else:
                if path not in cache:
                    cache[path] = anchors(path.read_text(encoding="utf-8"))
                if fragment in cache[path]:
                    continue
                detail = "missing heading"
            line = data.count("\n", 0, match.start()) + 1
            problems.append(f"{file.relative_to(root)}:{line} {detail} {match[1]}")
    return total, problems


def main() -> None:
    files = [ROOT / guide for guide in GUIDES] + sorted((ROOT / "docs").glob("*.md"))
    count, problems = check(ROOT, files)
    if problems:
        raise SystemExit("\n".join(problems))
    print(f"PASS  {count} local links across {len(files)} guides")


if __name__ == "__main__":
    main()
