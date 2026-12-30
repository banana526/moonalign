"""Prove that small behavioral regressions are observable in isolated copies."""
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
FAULTS = [
    ("model.mbt", "distance(time, a.time) <=", "distance(time, a.time) <",
     "prefer future on ties"),
    ("model.mbt", "hit.distance > limit", "hit.distance >= limit",
     "reject inclusive tolerance boundary"),
    ("history.mbt", "r.event.time > r.published", "r.event.time < r.published",
     "reveal corrections prematurely"),
    ("scan.mbt", "r.time < k.time || (!exact", "r.time < k.time || (exact",
     "reverse forward exact policy"),
    ("stream.mbt", "keys[0].time <= t", "keys[0].time < t",
     "allow late rows exactly on the closed watermark"),
]


def main():
    for file, original, modified, name in FAULTS:
        with TemporaryDirectory(dir=ROOT.parent, prefix="alignment-fault-") as d:
            for src in [*ROOT.glob("*.mbt"), ROOT/"moon.mod", ROOT/"moon.pkg",
                        ROOT/"README.md", ROOT/"LICENSE"]:
                shutil.copyfile(src, Path(d)/src.name)
            code = (ROOT / file).read_text(encoding="utf-8")
            if code.count(original) != 1:
                raise RuntimeError(f"mutation site changed: {name}")
            (Path(d) / file).write_text(code.replace(original, modified), encoding="utf-8")
            subprocess.run(["moon", "check", "--deny-warn"], cwd=d, check=True)
            result = subprocess.run(["moon", "test"], cwd=d, text=True, encoding="utf-8",
                                    errors="replace", stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            failures = re.search(r"failed: ([1-9][0-9]*)", result.stdout)
            if not result.returncode or not failures:
                raise RuntimeError(name + "\n" + result.stdout[-1000:])
            print(f"Detected: {name} ({failures[1]} failing tests)")


if __name__ == "__main__":
    main()
