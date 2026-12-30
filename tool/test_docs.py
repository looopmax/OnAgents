"""Fast local checks for the guide link validator."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from check_docs import check


class GuideLinks(unittest.TestCase):
    def test_relative_guides_unicode_sections_images_and_explicit_anchors(self):
        with TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            docs = root / "docs"
            docs.mkdir()
            (docs / "page.md").write_text(
                "# 搜索 Chat\n## 搜索 Chat\n<a id=\"search\"></a>\n", encoding="utf-8"
            )
            (docs / "screen shot.png").touch()
            guide = root / "README.md"
            guide.write_text(
                "# Test\n[home](#test) [first](docs/page.md#搜索-chat) "
                "[next](docs/page.md#搜索-chat-1) [named](docs/page.md#search)\n"
                "![pic](docs/screen%20shot.png) [remote](https://example.org/)\n"
                "[section](docs/page.md#unknown) [file](deleted.md) [outside](../)\n",
                encoding="utf-8",
            )
            count, issues = check(root, [guide])
            self.assertEqual(count, 8)
            self.assertEqual(issues, [
                "README.md:4 missing heading docs/page.md#unknown",
                "README.md:4 missing target deleted.md",
                "README.md:4 missing target ../",
            ])


if __name__ == "__main__":
    unittest.main()
