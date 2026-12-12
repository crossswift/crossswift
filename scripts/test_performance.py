"""Exercise the Release gate with recorded results, including failure paths."""
import copy
import json
from pathlib import Path
import tempfile
import unittest

import performance


class PerformanceGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        report = performance.ROOT / ".build/performance.json"
        if not report.exists():
            report = performance.ROOT / "docs/performance/current-m4-pro.json"
        cls.results = json.loads(report.read_text())["results"]

    def test_recorded_run_passes(self):
        self.assertLessEqual(performance.REQUIRED, self.results.keys())
        self.assertEqual(list(performance.gates(self.results)), [])

    def test_recorded_run_round_trip(self):
        with tempfile.TemporaryDirectory() as directory:
            for index, (name, row) in enumerate(self.results.items()):
                path = Path(directory, f"{index}.json")
                path.write_text(json.dumps(dict(row, scenario=name)))
            self.assertEqual(performance.read_results(directory), self.results)

    def test_gate_rejects_regressions(self):
        for name, key, value in [
            ("lazy.mixed.1000000.mount", "maxReads", 1_000_000),
            ("lazy.scrolled.1000000.delete", "maxReads", 1_000_000),
            ("lazy.scrolled.1000000.sort", "maxReads", 0),
            ("lazy.mixed.100000.reorder", "maxBuilds", 100_000),
            ("grid.adaptive.1000000.mount", "p95", 16.01),
            ("grid.adaptive.1000000.resize", "maxReads", 1000000),
            ("grid.adaptive.1000000.scroll", "maxBuilds", 1000000),
            ("state.siblings.0", "p95", 0.101),
            ("table.1000000.mount", "p95", 16.01),
            ("idle.observation", "passes", 1),
            ("roots.random.1000hz", "lateOnResume", 1_000_000),
            ("roots.random.1000hz", "passes", 1),
            ("roots.random.1000hz.dispatchLag", "samples", 1),
            ("roots.random.1000hz.completionLag", "mean", 10_000),
            ("text.paint.100", "textMeasures", 1),
            ("sidebar.switch", "removed", 1),
            ("desktop.sidebar.switch", "created", 1),
        ]:
            with self.subTest(name=name, metric=key):
                results = copy.deepcopy(self.results)
                row = results[name]
                (row if key in {"p95", "samples", "mean"} else row["counters"])[key] = value
                self.assertTrue(list(performance.gates(results)))

    def test_missing_duplicate_and_invalid_data_are_not_success(self):
        name = "state.siblings.0"
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(ValueError, "missing"):
                performance.read_results(directory)
            row = dict(self.results[name], scenario=name)
            for file in ["a.json", "b.json"]:
                Path(directory, file).write_text(json.dumps(row))
            with self.assertRaisesRegex(ValueError, "duplicate"):
                performance.read_results(directory)
            Path(directory, "b.json").unlink()
            for bad in [
                {"p95": -1}, {"p95": float("nan")}, {"p95": float("inf")},
                {"samples": 0}, {"samples": float("nan")}, {"samples": True},
                {"p50": row["max"] + 1}, {"p99": None},
                {"over16ms67": 1, "over8ms33": 0}, {"over8ms33": row["samples"] + 1},
                {"counters": {"passes": False}}, {"counters": {"maxReads": -1}},
                {"counters": {"maxReads": float("nan")}},
            ]:
                Path(directory, "a.json").write_text(json.dumps(dict(row, **bad)))
                with self.assertRaisesRegex(ValueError, "invalid"):
                    performance.read_results(directory)


if __name__ == "__main__":
    unittest.main()
