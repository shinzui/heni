"""Run the compiled executable and record the independent object's file identity."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys


def record_objects():
    workspace = Path.cwd()
    root = workspace.stat()
    objects = []
    for path in sorted(Path("dist-newstyle/build").rglob("Helper.o")):
        stat = path.stat()
        objects.append([str(path), stat.st_ino, stat.st_mtime_ns])
    print("HENI_FIXTURE_OBJECTS " + json.dumps([root.st_dev, root.st_ino, objects]), file=sys.stderr, flush=True)


if __name__ == "__main__":
    record_objects()
    selector = os.environ["HENI_SELECTOR"]
    target = sys.argv[1] if len(sys.argv) > 1 else "exe:check-report"
    binary = subprocess.check_output(["cabal", "list-bin", target], text=True).strip()
    if selector in {"fault-missing", "fault-stale"}:
        receipt = Path(".heni-build/receipt.json")
        saved = receipt.with_name("baseline.json")
        if not saved.exists():
            shutil.copyfile(receipt, saved)
        elif selector == "fault-missing":
            receipt.unlink()
        else:
            shutil.copyfile(saved, receipt)
    os.execv(binary, [binary, selector])
