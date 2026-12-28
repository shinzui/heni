"""Compare fresh and retained builds using real Cabal artifacts and stage logs."""
import argparse
from collections import Counter, defaultdict
import copy
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
FIXTURE = ROOT / "examples/cabal-reuse"
LABEL = "cabal-ghc-fixture-v1"
ROLES = ("baseline", "candidate")


def run(argv, env=None, expected=0):
    completed = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=900)
    if completed.returncode != expected:
        raise RuntimeError(f"{shlex.join(map(str, argv))}: exit {completed.returncode}, expected {expected}\n{completed.stdout}\n{completed.stderr}")
    return completed.stdout


def fixture_environment(output):
    cabal = shutil.which("cabal")
    assert cabal, "Cabal unavailable"
    bin_dir = output / "bin"
    bin_dir.mkdir()
    wrapper = bin_dir / "cabal"
    wrapper.write_text(
        f"#!{sys.executable}\n"
        "import os, runpy, sys\n"
        "if sys.argv[1:2] == ['build']:\n"
        "    runpy.run_path('test.py')['record_objects']()\n"
        f"os.execv({cabal!r}, [{cabal!r}, *sys.argv[1:]])\n"
    )
    wrapper.chmod(0o700)
    cabal_home = output / "cabal-home"
    cabal_home.mkdir()
    config = output / "cabal.config"
    config.write_text("-- Base-only fixture. No remote repositories are needed.\n")
    return dict(os.environ, CABAL_CONFIG=str(config), CABAL_DIR=str(cabal_home), PATH=str(bin_dir) + os.pathsep + os.environ["PATH"])


def campaign(output, heni, env, manifest, name, mode, workers=1, expected=0):
    path = output / f"{name}.json"
    variant = copy.deepcopy(manifest)
    variant.pop("execution", None)
    if mode != "fresh":
        variant["execution"] = {
            "workers": workers,
            "buildReuse": {"provider": "cabal", "toolchain": LABEL},
        }
        if mode == "both":
            variant["execution"]["baselineReuse"] = {"toolchain": LABEL}
    path.write_text(json.dumps(variant))
    destination = output / "runs" / name
    run([heni, "run", str(path), "--output", str(destination), "--json"], env, expected)
    report = destination / "report.json"
    run([heni, "report", str(report), "--json"], env)
    return destination, json.loads(report.read_text())


def log(stage, directory, stream):
    return "".join((directory / entry["path"]).read_text() for entry in stage["logs"] if entry["stream"] == stream)


def object_marker(stage, directory):
    return next(json.loads(line.removeprefix("HENI_FIXTURE_OBJECTS ")) for line in log(stage, directory, "stderr").splitlines() if line.startswith("HENI_FIXTURE_OBJECTS "))


def measure(run_data, fresh=False, expected_generations=1):
    directory, report = run_data
    details = report["metadata"]["caseDetails"]
    observations = defaultdict(list)
    counter = Counter()
    for case in details.values():
        counter["result-hits"] += bool(case.get("baseline-reuse", {}).get("reused"))
        counter["edit-staging-us"] += case.get("edit-staging-microseconds", 0)
        for role in ROLES:
            build = case.get(f"{role}-build")
            test = case.get(f"{role}-test")
            for stage in (build, test):
                if stage:
                    counter["stage-seconds"] += stage["stage"]["durationSeconds"]
            if fresh:
                if build:
                    assert not object_marker(build, directory)[2]
                    counter["cold"] += 1
                continue
            reuse = case.get(f"{role}-build-reuse")
            if not reuse:
                assert not build
                continue
            group = reuse["worker"], reuse["generation"]
            observations[group].append((reuse["sequence"], reuse, build, test))
            counter[reuse["mode"]] += 1
            counter["changed-files"] += reuse["changedFiles"]
            counter["timestamp-wait-us"] += reuse["timestampWaitMicroseconds"]
    private_roots = {}
    worker_generations = Counter()
    for (worker, _generation), entries in observations.items():
        worker_generations[worker] += 1
        objects = None
        for index, (_, reuse, build, test) in enumerate(sorted(entries)):
            if build:
                device, inode, before = object_marker(build, directory)
                run_root = device, inode
                assert private_roots.setdefault(worker, run_root) == run_root, directory
                if index == 0:
                    assert reuse["mode"] == "cold" and not before, directory
                    assert re.search(r"Compiling\s+Helper\b", log(build, directory, "stdout")), directory
                else:
                    assert reuse["mode"] == "incremental" and before, directory
                    if objects is None:
                        objects = before
                    assert before == objects, directory
                    assert not re.search(r"Compiling\s+Helper\b", log(build, directory, "stdout")), directory
            else:
                assert reuse["mode"] == "verified-skip" and index > 0, directory
            if test:
                device, inode, observed = object_marker(test, directory)
                assert (device, inode) == private_roots[worker] and observed, directory
                assert objects is None or observed == objects, directory
                objects = observed
    assert len(set(private_roots.values())) == len(private_roots), directory
    if not fresh:
        assert observations and all(n == expected_generations for n in worker_generations.values()), directory
        assert counter["cold"] == len(observations), directory
    print(directory.name, dict(counter), flush=True)
    return counter


def results(run_data):
    result = run_data[1]["result"]
    return result["selectedIds"], result["status"], result["semanticScore"], {
        case["id"]: (case["verdict"], case["detection"])
        for case in result["cases"]
    }


def diagnostic_pair(output, heni, env, manifest):
    for ids in (["report-a", "report-b"], ["report-b", "report-a"]):
        pair = dict(manifest, cases=[next(case for case in manifest["cases"] if case["id"] == ident) for ident in ids])
        prefix = "pair-" + ids[0][-1]
        fresh = campaign(output, heni, env, pair, f"{prefix}-fresh", "fresh")
        assert measure(fresh, fresh=True)["cold"] == 4
        for mode in ("build", "both"):
            reused = campaign(output, heni, env, pair, f"{prefix}-{mode}", mode)
            assert results(reused) == results(fresh)
            counts = measure(reused)
            assert counts["cold"] == 1 and counts["incremental"] == 3 and not counts["result-hits"] and not counts["verified-skip"]
            for ident in ids:
                label = ident[-1].upper() * 2
                for built in (fresh, reused):
                    directory, report = built
                    details = report["metadata"]["caseDetails"][ident]
                    assert log(details["baseline-test"], directory, "stdout") == "report OK\n"
                    assert log(details["candidate-test"], directory, "stdout") == f"report {label}\n"
                    assert details["candidate-test"]["stage"]["stage"] == "test"
                    assert details["candidate-test"]["stage"]["outcome"] == {"kind": "exit", "code": 1}
                    assert results(built)[3][ident] == ("caught", "generic-diagnostic")
        print(f"{','.join(x[-1].upper() for x in ids)} baseline OK,OK candidate {','.join(x[-1].upper() * 2 for x in ids)} cold 1", flush=True)


def long_campaign(output, heni, env, manifest):
    fresh = campaign(output, heni, env, manifest, "full-fresh", "fresh", expected=1)
    measure(fresh, fresh=True)
    known = {
        "harmless": ("survived", None),
        "broken-semantic": ("unexpected-build-failure", None),
        "expected-rejection": ("caught", "expected-build-rejection"),
        "stale-replacement": ("invalid-mutation", None),
        "control": ("caught", "control-passed"),
    }
    assert all(results(fresh)[3][key] == value for key, value in known.items())
    for mode in ("build", "both"):
        for workers in (1, 2):
            candidate = campaign(output, heni, env, manifest, f"full-{mode}-{workers}", mode, workers, 1)
            assert results(fresh) == results(candidate)
            counts = measure(candidate)
            assert counts["cold"] == workers
            details = candidate[1]["metadata"]["caseDetails"]
            for rejected in ("broken-semantic", "expected-rejection"):
                assert "candidate-test" not in details[rejected]
            assert "candidate-build" not in details["stale-replacement"]
            if workers == 1 and mode == "both":
                assert details["shared-control-baseline"]["baseline-reuse"]["ownerCase"] == "same-input-baseline"
                assert details["same-input-baseline"]["baseline-build-reuse"]["owner"]["role"] == "candidate"


def switch_campaign(output, heni, env, manifest):
    first = manifest["cases"][:2]
    alternate = [dict(case, id=case["id"] + "-alternate", build="build-alternate", test="test-alternate") for case in first]
    switch = dict(manifest, cases=first + alternate)
    fresh = campaign(output, heni, env, switch, "switch-fresh", "fresh")
    reused = campaign(output, heni, env, switch, "switch-build", "build")
    assert results(fresh) == results(reused)
    counts = measure(reused, expected_generations=2)
    assert counts["cold"] == 2 and counts["incremental"] == 6
    entry = reused[1]["metadata"]["caseDetails"]["report-a-alternate"]["baseline-build-reuse"]
    assert entry["initialization"] == "configuration-changed"
    for case in switch["cases"]:
        for role in ROLES:
            key = f"{role}-test"
            assert log(fresh[1]["metadata"]["caseDetails"][case["id"]][key], fresh[0], "stdout") == log(reused[1]["metadata"]["caseDetails"][case["id"]][key], reused[0], "stdout")


def receipt_faults(output, heni, env, manifest):
    control = next(case for case in manifest["cases"] if case["id"] == "control")
    for fault in ("missing", "stale"):
        cases = [dict(control, id=f"fault-{fault}", selector=f"fault-{fault}"), *manifest["cases"][:2]]
        directory, report = campaign(output, heni, env, dict(manifest, cases=cases), f"receipt-{fault}", "build", expected=2)
        details = report["metadata"]["caseDetails"]
        assert results((directory, report))[3]["report-a"] == ("infrastructure-error", None)
        assert "baseline-test" not in details["report-a"] and "candidate-test" not in details["report-a"]
        assert details["report-b"]["baseline-build-reuse"]["initialization"] == "retired"
        assert results((directory, report))[3]["report-b"] == ("caught", "generic-diagnostic")
        assert log(details["report-b"]["candidate-test"], directory, "stdout") == "report BB\n"
        print(f"receipt-{fault} refused before testing and worker restarted cleanly", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--heni")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--pair-only", action="store_true")
    args = parser.parse_args()
    heni = str(Path(args.heni or run(["cabal", "list-bin", "heni-cli:exe:heni"]).strip()).resolve())
    output = (args.output or Path(tempfile.mkdtemp(prefix="heni-cabal-reuse-"))).resolve()
    output.mkdir(parents=True, exist_ok=True)
    assert not any(output.iterdir()), "evidence directory must be new or empty"
    print(f"Evidence in {output}", flush=True)
    (output / "runs").mkdir()
    shutil.copytree(FIXTURE / "target", output / "target", ignore=shutil.ignore_patterns("dist-newstyle", "__pycache__"))
    env = fixture_environment(output)
    manifest = json.loads((FIXTURE / "heni.json").read_text())
    diagnostic_pair(output, heni, env, manifest)
    if not args.pair_only:
        long_campaign(output, heni, env, manifest)
        switch_campaign(output, heni, env, manifest)
        receipt_faults(output, heni, env, manifest)


if __name__ == "__main__":
    main()
