"""Audit and exercise the actual Moon package, not the build directory."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import hashlib
import os
import re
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
                     "tools/pages.py", "docs/design.md", "docs/verification.md", "docs/ecosystem.md",
                     "docs/api-guide.md", "docs/github-pages.md", "docs/review-report.md", "CHANGELOG.md"})
    for folder in [ROOT, ROOT/"csv", ROOT/"examples/demo", ROOT/"examples/bench",
                   ROOT/"examples/offline", ROOT/"examples/iot", ROOT/"examples/market",
                   ROOT/"examples/ops"]:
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


def downstream(archive, version):
    """With no archive, resolve the released module from the public registry."""
    with TemporaryDirectory(dir=ROOT.parent, prefix="moonalign-workspace-") as d:
        parent = Path(d)
        app = parent/"consumer"
        app.mkdir()
        if archive:
            with ZipFile(archive) as package:
                inspect_source(package)
                package.extractall(parent/"lib")
        (app/"moon.mod").write_text(
            'name = "external/check"\nversion = "0.1.0"\n'
            f'import {{ "banana526/moonalign@{version}" }}\n', encoding="utf-8")
        (app/"moon.pkg").write_text(
            'import { "banana526/moonalign" @ma, "banana526/moonalign/csv" }\n'
            'pkgtype(kind: "executable")\n', encoding="utf-8")
        (app/"main.mbt").write_text("""
fn main {
  let rows = @csv.parse("9007199254740993,x,88",readings=true).unwrap()
  let q = @ma.key(9007199254740994L,group="x")
  let d = @ma.index(rows.keys).lookup(q,rule=@ma.policy(tolerance=1))
  guard d is Matched(hit) && hit.distance == 1UL else { abort("expected one tick") }
  println(rows.values[hit.row])
}
""", encoding="utf-8")
        if archive:
            run("moon", "work", "init", "lib", "consumer", cwd=parent)
        else:
            run("moon", "update", cwd=app)
            run("moon", "check", "--deny-warn", cwd=app)
            tree = subprocess.check_output(["moon", "tree"], cwd=app, text=True, encoding="utf-8")
            print(tree, flush=True)
            check("banana526/moonalign@" + version in tree, "unexpected registry version")
        for target in ["wasm-gc", "js"]:
            output = subprocess.check_output(
                ["moon", "run", ".", "--target", target, "--deny-warn"],
                cwd=app, text=True)
            check(output.strip() == "88", f"external consumer failed on {target}")
            print("External consumer passed:", target)


def read_version(path):
    return next(line for line in path.read_text(encoding="utf-8").splitlines()
                if line.startswith("version")).split('"')[1]


def supported_compiler(output):
    match = re.search(r"\bmoonc\s+v?(\d+)\.(\d+)\.(\d+)(?:-([\w.-]+))?(?=[+\s]|$)", output)
    if not match:
        return False
    version = tuple(map(int, match.group(1, 2, 3)))
    if version != (1, 0, 0):
        return version > (1, 0, 0)
    if not match[4]:
        return True
    rc = re.fullmatch(r"rc\.?(\d+)", match[4])
    return bool(rc and int(rc[1]) >= 3)


def verify_notices():
    core = Path(os.environ.get("MOON_HOME", Path.home() / ".moon")) / "lib/core"
    print("Core", read_version(core / "moon.mod"), flush=True)
    for name in ("LICENSE", "NOTICE"):
        upstream = (core / name).read_text(encoding="utf-8")
        bundled = (ROOT / "licenses" / f"core-{name}.txt").read_text(encoding="utf-8")
        check(upstream == bundled, f"review changed Core {name} before release")


def main():
    compiler = subprocess.check_output(["moon", "version", "--all"], text=True)
    print(compiler, flush=True)
    check(supported_compiler(compiler), "MoonAlign release requires moonc >= 1.0.0-rc3")
    version = read_version(ROOT / "moon.mod")
    if "--registry" in sys.argv:
        downstream(None, version)
        return
    verify_notices()
    run("moon", "fmt", "--check")
    run("moon", "package")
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
                           "accepted=1/3 stale=1 absent=1", "row 1 | t=9 expired=true",
                           "late B1 at 1000 ms | retry=A1,B2"]:
                check(marker in demo, f"missing output: {marker}")
            print(demo, flush=True)
            cases = {
                "examples/iot": ["late corrected 1000 ms -> ClosedThrough(1000)", "coverage 2/6"],
                "examples/market": ["normal Backward=2 normal Nearest=3", "history row 0"],
                "examples/ops": ["stream == scan == index: true", "count=2 skipped=1 mean=70"],
            }
            for package, markers in cases.items():
                output = subprocess.check_output(
                    ["moon", "run", package, "--target", target], cwd=work,
                    text=True, encoding="utf-8")
                for marker in markers:
                    check(marker in output, f"missing {package} output: {marker}")
                print(output, flush=True)
        run(sys.executable, "-s", "tools/offline.py", cwd=work)
        run(sys.executable, "-s", "tools/pages.py", cwd=work)
        site = Path(work) / "_build/site/index.html"
        check(site.is_file(), "static site was not generated")
        page_text = site.read_text(encoding="utf-8")
        for marker in ["Apache License", "MIT License", "NOTICE ---", "globalThis.moonAlign"]:
            check(marker in page_text, f"static site missing {marker}")
        if "--browser" in sys.argv:
            run("node", "tools/browser_test.cjs", cwd=work)
        if "--oracle" in sys.argv:
            run(sys.executable, "-s", "tools/differential.py", cwd=work)
            run(sys.executable, "-s", "tools/differential.py", "--target", "js",
                "--seed", "867", "--batches", "30", cwd=work)
    downstream(packages[0], version)
    print("Verified SHA256", hashlib.sha256(packages[0].read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
