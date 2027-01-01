"""Build the static single-file demonstration for GitHub Pages.

The generated site is intentionally not deployed by this script. Reuse the
same engine, page template and license checks as the offline demo.
"""
from pathlib import Path
from offline import build

ROOT = Path(__file__).resolve().parents[1]


def main():
    output = build(ROOT / "_build" / "site" / "index.html")
    (output.parent / ".nojekyll").write_text("", encoding="utf-8")
    print(f"Static site ready: {output}")


if __name__ == "__main__":
    main()
