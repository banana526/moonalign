"""Recompute grouped join expectations from pandas in an isolated source copy."""
from pathlib import Path
from tempfile import TemporaryDirectory
from itertools import product
from random import Random
import argparse
import shutil
import subprocess
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]


def table(rng, n, groups):
    return pd.DataFrame({
        "tick": sorted(rng.randrange(-20, 21) for _ in range(n)),
        "group": [rng.choice(groups) for _ in range(n)],
    })


def keys(data):
    entries = [f'@moonalign.key({t},group="{g}")'
               for t, g in data.itertuples(index=False, name=None)]
    return "[" + ",".join(entries) + "]"


def harness(seed, batches):
    rng = Random(seed)
    total = cases = 0
    parts = []
    for batch in range(batches):
        left = table(rng, rng.randrange(12, 44), "abcx")
        right = table(rng, rng.randrange(10, 40), "abc")
        parts.append(f'test "seed {seed} batch {batch}" {{')
        parts.append(f'let left = {keys(left)}')
        parts.append(f'let right = {keys(right)}')
        parts.append('let ix = @moonalign.index(right)')
        right["pos"] = range(len(right))
        for direction, exact, limit in product(
                ["backward", "forward", "nearest"], [True, False], [None, 0, 3]):
            expected = pd.merge_asof(
                left, right, on="tick", by="group", direction=direction,
                allow_exact_matches=exact, tolerance=limit,
            )["pos"].fillna(-1).astype(int).tolist()
            tol = "" if limit is None else f", tolerance={limit}"
            rule = (f'@moonalign.policy(direction={direction.title()}, '
                    f'exact={str(exact).lower()}{tol})')
            parts.append(f'compare(left,right,ix,{rule},{expected})')
            total += len(left)
            cases += 1
        parts.append("}")
    return "\n".join(parts), cases, total


CHECK = """
fn compare(left : Array[@moonalign.Key], right : Array[@moonalign.Key],
           ix : @moonalign.Index, p : @moonalign.Policy, want : Array[Int]) -> Unit raise {
  let batch = @moonalign.scan(left,right,rule=p).unwrap()
  let indexed = ix.query(left,rule=p)
  assert_true(batch == indexed)
  let got = batch.map(fn(d) { d.row().unwrap_or(-1) })
  assert_eq(got,want)
}
"""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seed", type=int, default=526)
    parser.add_argument("--batches", type=int, default=16)
    parser.add_argument("--target", choices=["js", "wasm-gc"], default="wasm-gc")
    args = parser.parse_args()
    if args.batches < 1:
        parser.error("at least one batch required")
    code, cases, rows = harness(args.seed, args.batches)
    with TemporaryDirectory(dir=ROOT.parent, prefix="asof-check-") as temp:
        for name in ["moon.mod", "moon.pkg", "README.md", "LICENSE"]:
            shutil.copyfile(ROOT / name, Path(temp) / name)
        for src in ROOT.glob("*.mbt"):
            if not src.stem.endswith(("_test", "_wbtest", "_bench")):
                shutil.copyfile(src, Path(temp) / src.name)
        (Path(temp) / "oracle_test.mbt").write_text(CHECK + code, encoding="utf-8")
        subprocess.run(["moon", "test", "--target", args.target], cwd=temp, check=True)
    print(f"pandas {pd.__version__} | {args.target} | seed={args.seed} | "
          f"{cases} cases | {rows} row decisions verified on scan and index")


if __name__ == "__main__":
    main()
