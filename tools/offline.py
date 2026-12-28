"""Build a self-contained local demonstration with the active SDK's notices."""
from pathlib import Path
from html import escape
import os
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def build():
    core = Path(os.environ.get("MOON_HOME", Path.home() / ".moon")) / "lib/core"
    sources = [ROOT / "LICENSE", ROOT / "THIRD_PARTY.md", core / "moon.mod",
               core / "LICENSE", core / "NOTICE"]
    notices = "\n\n".join(f"--- {p.name} ---\n{p.read_text(encoding='utf-8')}" for p in sources)
    subprocess.run(["moon", "build", "examples/offline", "--release",
                    "--target", "js", "--deny-warn"], cwd=ROOT, check=True)
    script = (ROOT / "_build/js/release/build/examples/offline/offline.js").read_text(encoding="utf-8")
    if re.search(r"</script", script, re.I):
        raise ValueError("Embedded script contains an HTML end tag")
    template = (ROOT / "tools/preview.html").read_text(encoding="utf-8")
    page = template.replace("<!--ENGINE-->", "<script>\n" + script + "\n</script>", 1)
    page = page.replace("<!--NOTICES-->", escape(notices), 1)
    for marker in ["globalThis.moonAlign", "Apache License", "International Digital Economy Academy",
                   "MIT License", "NOTICE ---", "Version 2.0"]:
        if marker not in page:
            raise ValueError(f"Missing {marker}")
    output = ROOT / "_build/MoonAlign.html"
    output.write_text(page, encoding="utf-8")
    print(output)


if __name__ == "__main__":
    build()
