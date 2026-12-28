"""Audit and exercise the actual Moon package, not the build directory."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import hashlib
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def run(*args, cwd=ROOT):
    print("+", *args, flush=True)
    subprocess.run(args, cwd=cwd, check=True)


def check(ok, message):
    if not ok:
        raise SystemExit(message)


def inspect_source(package):
    required = {"LICENSE", "README.md", "moon.mod", "moon.pkg", "THIRD_PARTY.md",
                "licenses/core-LICENSE.txt", "licenses/core-NOTICE.txt",
                "examples/demo/main.mbt", "tools/differential.py", "tools/verify.py"}
    required.update({"tools/preview.html", "tools/browser_test.cjs", "tools/offline.py", "tools/mutations.py",
                     "docs/design.md", "docs/verification.md", "CHANGELOG.md"})
    for folder in [ROOT, ROOT/"csv", ROOT/"examples/demo", ROOT/"examples/bench",
                   ROOT/"examples/offline"]:
        required.update(f.relative_to(ROOT).as_posix() for f in folder.iterdir()
                        if f.suffix in {".mbt", ".mbti", ".pkg"})
    allowed = {".mbt", ".mbti", ".md", ".pkg", ".mod", ".py"}
    names = package.namelist()
    check(len(names) == len(set(names)), "duplicate archive entries")
    check(required <= set(names), f"missing {required - set(names)}")
    for name in names:
        path = Path(name)
        check(not path.is_absolute() and not path.drive and ".." not in path.parts
              and not any(part.startswith(".") for part in path.parts)
              and "_build" not in path.parts and "\\" not in name, name)
        check(path.suffix in allowed or name in required, f"unexpected file: {name}")
        raw = package.read(name)
        check(b"\x00" not in raw and raw == (ROOT / path).read_bytes(), name)
        raw.decode("utf-8")
    print(f"Audited {len(names)} source and notice files", flush=True)


def main():
    run("moon", "version", "--all")
    run("moon", "fmt", "--check")
    run("moon", "package")
    version = next(line for line in (ROOT / "moon.mod").read_text().splitlines()
                   if line.startswith("version")).split('"')[1]
    packages = list((ROOT / "_build/publish").glob(f"*-{version}.zip"))
    check(len(packages) == 1, "expected one release candidate for this version")
    with TemporaryDirectory(dir=ROOT.parent, prefix="moonalign-release-") as work:
        with ZipFile(packages[0]) as package:
            inspect_source(package)
            package.extractall(work)
        for target in ["wasm-gc", "js"]:
            for cmd in ["check", "build", "test"]:
                run("moon", cmd, "--deny-warn", "--target", target, cwd=work)
            demo = subprocess.check_output(
                ["moon", "run", "examples/demo", "--target", target], cwd=work,
                text=True, encoding="utf-8")
            for marker in ["t=9s   stale", "A=101 B=205", "mean=70%", "estimate=3",
                           "accepted=1/3 stale=1 absent=1", "row 1 | t=9 expired=true"]:
                check(marker in demo, f"missing output: {marker}")
            print(demo, flush=True)
        run(sys.executable, "-s", "tools/offline.py", cwd=work)
        if "--browser" in sys.argv:
            run("node", "tools/browser_test.cjs", cwd=work)
        if "--oracle" in sys.argv:
            run(sys.executable, "-s", "tools/differential.py", cwd=work)
            run(sys.executable, "-s", "tools/differential.py", "--target", "js",
                "--seed", "867", "--batches", "30", cwd=work)
    print("Verified SHA256", hashlib.sha256(packages[0].read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
