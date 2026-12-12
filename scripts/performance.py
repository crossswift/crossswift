#!/usr/bin/env python3
"""Run the Release workload suite, reject missing data, and save a JSON report."""

import argparse
import json
import math
import os
import platform
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCROLLED_MUTATIONS = {
    f"lazy.scrolled.1000000.{action}"
    for action in ("insert", "delete", "sort", "filter", "restore", "random")
}
ADAPTIVE = {
    f"grid.adaptive.{count}.{phase}" for count in (1000, 10000, 100000, 1000000)
    for phase in ("mount", "scroll", "resize")
}
REQUIRED = {
    *ADAPTIVE,
    *(f"{style}.{phase}" for style in ("tick", "desktop.tick")
      for phase in ("total", "evaluate", "layout", "coalesce", "reconcile", "fakeCommit")),
    *SCROLLED_MUTATIONS, "lazy.mixed.100000.reorder",
    "text.local.150", "text.paint.100", "observation.4096.empty", "animation.unanimated.1000", "lazy.mixed.10000.append",
    "sidebar.normalizeThroughCoalesce",
    *(f"desktop.sidebar.{phase}" for phase in
      ("switch", "evaluate", "layout", "normalizeThroughCoalesce", "reconcile", "fakeCommit")),
    "sidebar.layout", "state.depth.64", "evaluation_reverse_4096", "evaluation_ordered_4096",
    "registry_inactive_0", "registry_inactive_4096",
    "state_100_writes_depth_1", "state_100_writes_depth_256",
    "sidebar.switch", "sidebar.evaluate", "sidebar.reconcile", "sidebar.fakeCommit",
    "bridge.retained.delta", "bridge.retained.noop", "bridge.snapshot.1000",
    "layout.init", "layout.compress.1024", "layout.wrap.cjk.2048", "layout.resize.256",
    "layout.resize.prune", "animation.color.100", "roots.mount", "roots.random.1000hz",
    "roots.random.1000hz.dispatchLag", "roots.random.1000hz.completionLag",
    "idle.observation", "list.1000.mount", "grid.1000.mount",
    *(f"state.siblings.{count}" for count in (0, 100, 1000, 10000)),
    *(f"state.siblings.10000.{phase}" for phase in
      ("backend", "diff", "environment", "evaluate", "finalize", "layout", "normalize")),
    *(f"table.{count}.mount" for count in (10000, 100000, 1000000)),
    *(f"lazy.{kind}.{count}.{action}" for kind in ("fixed", "mixed")
      for count in (100, 10000, 100000, 1000000) for action in ("mount", "scroll", "update")),
}


def read_results(directory):
    results = {}
    for path in Path(directory).glob("*.json"):
        entry = json.loads(path.read_text())
        name = entry.pop("scenario")
        if name in results:
            raise ValueError(f"duplicate scenario {name}")
        samples = entry.get("samples")
        stats = [entry.get(k) for k in ("mean", "p50", "p95", "p99", "max")]
        if (type(samples) is not int or samples < 1 or
                any(type(v) not in (int, float) or not math.isfinite(v) or v < 0 for v in stats) or
                stats[1:] != sorted(stats[1:]) or stats[0] > stats[-1]):
            raise ValueError(f"invalid samples in {name}")
        counters = entry.get("counters")
        short, long = entry.get("over8ms33"), entry.get("over16ms67")
        if (not isinstance(counters, dict) or
                any(type(v) is not int or (v < 0 and not k.endswith("Delta"))
                    for k, v in counters.items()) or
                type(short) is not int or type(long) is not int or not 0 <= long <= short <= samples):
            raise ValueError(f"invalid counters in {name}")
        results[name] = entry
    missing = REQUIRED - results.keys()
    if missing:
        raise ValueError(f"missing scenarios {sorted(missing)}")
    return results


def gates(results):
    # Portable CI covers deterministic work and the two Release budgets with
    # ample headroom on shared runners. Keep hardware comparisons separate.
    for name in (*sorted(SCROLLED_MUTATIONS), "lazy.fixed.1000000.mount", "lazy.mixed.1000000.mount",
                 "grid.1000.mount", "list.1000.mount"):
        if not 0 < results[name]["counters"]["maxReads"] <= 100:
            yield f"{name} expected 1 to 100 reads for one viewport"
    for name in (*sorted(SCROLLED_MUTATIONS), "lazy.mixed.100000.reorder"):
        if results[name]["counters"]["maxBuilds"] > 100:
            yield f"{name} constructed more than 100 rows for one viewport"
    for name in sorted(ADAPTIVE):
        work = results[name]["counters"]
        if not 0 < work["maxReads"] <= 256 or not 0 < work["maxBuilds"] <= 256:
            yield f"{name} unbounded adaptive grid viewport work"
    for name in ("lazy.fixed.1000000.mount", "lazy.mixed.1000000.mount", "table.1000000.mount",
                 "grid.adaptive.1000000.mount"):
        if results[name]["p95"] > 16:
            yield f"{name} exceeds 16 ms p95"
    if results["state.siblings.0"]["p95"] > 0.1:
        yield "single state exceeds 0.1 ms p95"
    if results["text.paint.100"]["counters"]["textMeasures"] != 0:
        yield "paint-only updates remeasured text"
    for name in ("sidebar.switch", "desktop.sidebar.switch"):
        counters = results[name]["counters"]
        if counters["created"] or counters["removed"]:
            yield f"{name} recreated native nodes"
    for name in ("tick.total", "desktop.tick.total"):
        if results[name]["counters"]["created"] or results[name]["counters"]["removed"]:
            yield f"{name} recreated nodes on text update"
    rate = "roots.random.1000hz"
    update, dispatch, completion = (results[rate + suffix] for suffix in ("", ".dispatchLag", ".completionLag"))
    work = update["counters"]
    phases = ("lateBeforeWait", "lateOnResume", "lateDuringSetup", "lateDuringUpdate")
    if (not all(k in work for k in (*phases, "passes", "late")) or
            not sum(work[k] for k in phases) == work["late"] <= work["passes"]):
        yield "invalid 1 kHz deadline accounting"
    if any(row["samples"] != min(10_000, work.get("passes", 0)) for row in (update, dispatch, completion)):
        yield "inconsistent 1 kHz sampling windows"
    if not math.isclose(dispatch["mean"] + update["mean"], completion["mean"], abs_tol=1e-8):
        yield "inconsistent 1 kHz phase timing"
    if results["idle.observation"]["counters"]["passes"] != 0:
        yield "idle render detected"


def capture(*cmd):
    return subprocess.check_output(cmd, cwd=ROOT, text=True).strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / ".build/performance.json")
    parser.add_argument("--compare", type=Path, help="same-machine reference JSON")
    parser.add_argument("--soak-seconds", type=int, default=1)
    parser.add_argument("--idle-seconds", type=int, default=1)
    args = parser.parse_args()
    if not 1 <= args.idle_seconds <= 3600:
        parser.error("idle duration must be from 1 to 3600 seconds")
    if not 1 <= args.soak_seconds <= 86400:
        parser.error("soak duration must be from 1 to 86400 seconds")
    env = dict(os.environ, CROSSSWIFT_PERF="1", CROSSSWIFT_SOAK_SECONDS=str(args.soak_seconds))
    env["CROSSSWIFT_IDLE_SECONDS"] = str(args.idle_seconds)
    command = ["swift", "test", "-c", "release", "--filter", "CrossSwiftUIRuntimeTests.*Benchmarks"]
    with tempfile.TemporaryDirectory() as directory:
        env["CROSSSWIFT_RESULT_DIR"] = directory
        subprocess.run(command, cwd=ROOT, env=env, check=True)
        results = read_results(directory)
    meta = {
        "os": platform.platform(), "arch": platform.machine(), "swift": capture("swift", "--version"),
        "cpu": capture("sysctl", "-n", "machdep.cpu.brand_string") if sys.platform == "darwin"
               else platform.processor(),
        "configuration": "release", "soakSeconds": args.soak_seconds,
    }
    if args.idle_seconds != 1:
        meta["idleSeconds"] = args.idle_seconds
    failures = list(gates(results))
    previous = {}
    if args.compare:
        reference = json.loads(args.compare.read_text())
        if reference["environment"] != meta:
            parser.error("different environment or soak duration")
        previous = reference["results"]
    args.output.parent.mkdir(exist_ok=True, parents=True)
    args.output.write_text(json.dumps({"environment": meta, "results": results},
                                      indent=2, sort_keys=True) + "\n")
    print(f"{'milliseconds':36} {'mean':>9} {'p50':>9} {'p95':>9} {'p99':>9} {'max':>9}  p95 change")
    for name, row in sorted(results.items()):
        before = previous.get(name, {}).get("p95")
        delta = f"{row['p95'] / before - 1:+.1%}" if before else ""
        values = " ".join(f"{row[k]:9.5f}" for k in ("mean", "p50", "p95", "p99", "max"))
        print(f"{name:36} {values}  {delta}")
    for failure in failures:
        print(failure, file=sys.stderr)
    return int(bool(failures))


if __name__ == "__main__":
    sys.exit(main())
