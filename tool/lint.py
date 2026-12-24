#!/usr/bin/env python3
"""Tells what plumb finds in the files that differ from where this branch left `develop`, committed or not, and what it
finds anywhere else that it did not find there. With `fix` it first mends what can be mended in those files.

usage: lint.py [check | fix] [base]
"""

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONFIGURATION = "lint.toml"


def git(*arguments):
    return subprocess.run(["git", *arguments], cwd=ROOT, check=True, stdout=subprocess.PIPE, text=True).stdout


def plumb(*arguments, folder=ROOT):
    result = subprocess.run(["plumb", *arguments], cwd=folder, stdout=subprocess.PIPE, text=True)

    # 1 is a report with an error in it, and 2 is one that is not whole, or none.
    if result.returncode > 1:
        print(result.stdout, end="")
        sys.exit(2)

    return result.stdout


def report(folder):
    return json.loads(plumb("check", "--json", folder=folder))


def report_at(commit):
    """The report of the repository as `commit` has it, under the configuration it has now."""
    with tempfile.TemporaryDirectory() as parent:
        folder = pathlib.Path(parent).resolve() / "base"
        git("worktree", "add", "--quiet", "--detach", str(folder), commit)

        try:
            shutil.copy(ROOT / CONFIGURATION, folder / CONFIGURATION)

            return report(folder)
        finally:
            git("worktree", "remove", "--force", str(folder))


def identity(diagnostic):
    return diagnostic["rule"], diagnostic["place"], diagnostic["message"]


def line(diagnostic):
    place = ":".join(str(diagnostic[key]) for key in ("place", "line") if key in diagnostic)

    return f"{place}: {diagnostic['severity']}: {diagnostic['message']} [{diagnostic['rule']}]"


def main(verb="check", base="develop"):
    if verb not in ("check", "fix"):
        sys.exit(__doc__)
    if not shutil.which("plumb"):
        sys.exit("no plumb on PATH: https://github.com/wlsdms0122/plumb")

    fork = git("merge-base", base, "HEAD").strip()
    names = git("diff", "--name-only", "-z", fork) + git("ls-files", "--others", "--exclude-standard", "-z")
    changed = set(names.split("\0")) - {""}
    present = sorted(name for name in changed if (ROOT / name).exists())

    if verb == "fix" and present:
        plumb("fix", "--", *present)

    now = report(ROOT)
    before = {identity(diagnostic) for diagnostic in report_at(fork)["diagnostics"]}
    told = [
        diagnostic for diagnostic in now["diagnostics"]
        if diagnostic["place"] in changed or identity(diagnostic) not in before
    ]

    for diagnostic in told:
        print(line(diagnostic))
    for entry in now["unused"]:
        print(f"{entry['configuration']}: unused: {entry.get('rule', 'ignored')} {entry['pattern']}")

    errors = sum(diagnostic["severity"] == "error" for diagnostic in told)
    print(f"{len(changed)} files changed, {errors} errors, {len(told) - errors} warnings")

    return 1 if errors or now["unused"] else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
