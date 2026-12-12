#!/usr/bin/env python3
"""Profile one macOS Release XCTest process, including its startup and teardown."""

import argparse
import json
import os
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--bundle", type=Path, default=Path(".build/release/CrossSwiftUIRuntimeTests.xctest"))
parser.add_argument("--test", default="PerformanceBenchmarks/testHighFrequencyLocalTextUpdateBenchmark")
parser.add_argument("--trace", type=Path, required=True)
args = parser.parse_args()
test = "CrossSwiftUIRuntimeTests." + args.test
# Check selection independently. Instruments can also successfully record an
# empty or failed test runner, which is not useful as a regression reference.
runner = subprocess.check_output(["xcrun", "-f", "xctest"], text=True).strip()
launch = [runner, "-XCTest", test, str(args.bundle.resolve())]
probe = subprocess.run(launch, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       env=dict(os.environ, CROSSSWIFT_PERF="1"), check=True)
if "Executed 1 test, with 0 failures" not in probe.stdout:
    raise SystemExit(probe.stdout)
subprocess.run(["xcrun", "xctrace", "record", "--template", "Allocations", "--no-prompt",
                "--output", str(args.trace), "--env", "CROSSSWIFT_PERF=1", "--launch", "--",
                *launch], check=True)
xpath = '/trace-toc/run[@number="1"]/tracks/track[@name="Allocations"]/details/detail[@name="Statistics"]'
data = subprocess.check_output(["xcrun", "xctrace", "export", str(args.trace), "--xpath", xpath])
row = ET.fromstring(data).find('.//row[@category="All Heap Allocations"]')
if row is None:
    raise SystemExit("No heap statistics in recording")
print(json.dumps({"test": test, "allocations": int(row.get("count-total")),
                  "bytes": int(row.get("total-bytes"))}))
