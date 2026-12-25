"""Require complete desktop coverage in CI and release builds."""

import argparse
import io
import os
import sys
import time
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path


class TimedResult(unittest.TextTestResult):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.timings = []

    def startTest(self, test):
        super().startTest(test)
        self.started = time.monotonic()

    def stopTest(self, test):
        self.timings.append((time.monotonic() - self.started, test.id()))
        super().stopTest(test)


def cases(suite):
    for test in suite:
        if isinstance(test, unittest.TestSuite):
            yield from cases(test)
        else:
            yield test


def run_batch(tests):
    log = io.StringIO()
    runner = unittest.TextTestRunner(stream=log, verbosity=2, resultclass=TimedResult)
    result = runner.run(unittest.TestSuite(tests))
    passed = result.wasSuccessful() and not result.skipped and result.testsRun == len(tests)
    problems = [f"FAIL: {test.id()}" for test, _ in result.failures]
    problems.extend(f"ERROR: {test.id()}" for test, _ in result.errors)
    problems.extend(f"SKIP: {test.id()}" for test, _ in result.skipped)
    problems.extend(f"UNEXPECTED SUCCESS: {test.id()}" for test in result.unexpectedSuccesses)
    if result.testsRun != len(tests):
        problems.append(f"Worker ran {result.testsRun} of {len(tests)} tests")
    return log.getvalue(), passed, result.timings, problems


def report_timings(elapsed, timings):
    print(f"Desktop verification took {elapsed:.1f}s", flush=True)
    timings.sort(reverse=True)
    rows = [f"| {seconds:.2f}s | `{name}` |" for seconds, name in timings[:10]]
    table = "\n".join(["### Slowest desktop tests", "", "| Time | Test |", "| ---: | --- |", *rows])
    print(table, flush=True)
    if summary := os.getenv("PLEAT_TEST_SUMMARY"):
        if elapsed > 150:
            print(f"::warning::Desktop tests took {elapsed:.1f}s (budget 150s)")
        for seconds, name in timings:
            if seconds > 10:
                print(f"::warning::{name} took {seconds:.2f}s (budget 10s)")
        Path(summary).write_text(f"Desktop tests took {elapsed:.1f}s.\n\n{table}\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--shard", nargs=2, type=int, metavar=("INDEX", "COUNT"),
                        help="run one zero-based partition of the desktop suite")
    args = parser.parse_args()
    start = time.monotonic()
    suite = unittest.defaultTestLoader.discover(str(Path(__file__).resolve().parents[1]))
    tests = list(cases(suite))
    if args.shard:
        index, total = args.shard
        if not 0 <= index < total:
            parser.error("expected 0 <= INDEX < COUNT")
        print(f"Desktop shard {index + 1}/{total} of {len(tests)} tests", flush=True)
        tests = tests[index::total]
    if not tests:
        raise SystemExit("Desktop verification requires a nonempty run.")
    # Leave a CPU for the desktop on larger machines.
    cpus = len(os.sched_getaffinity(0))
    count = os.getenv("PLEAT_TEST_WORKERS", str(min(7, cpus - 1 if cpus > 4 else cpus)))
    if not count.isdecimal() or int(count) < 1:
        raise SystemExit("PLEAT_TEST_WORKERS must be positive.")
    workers = min(int(count), len(tests))

    # Balance each module across workers, then stagger the expensive shell launches.
    batches = []
    for i in range(workers):
        batch = tests[i::workers]
        offset = len(batch) * i // workers
        batches.append(batch[offset:] + batch[:offset])
    print(f"Desktop tests: {len(tests)}, workers: {workers}", flush=True)
    success = True
    timings = []
    problems = []
    with ProcessPoolExecutor(max_workers=workers) as pool:
        for log, passed, batch_timings, batch_problems in pool.map(run_batch, batches):
            sys.stderr.write(log)
            success &= passed
            timings.extend(batch_timings)
            problems.extend(batch_problems)
    report_timings(time.monotonic() - start, timings)
    if not success:
        for problem in problems:
            print(problem, file=sys.stderr)
        raise SystemExit("Desktop verification requires all tests to pass with no skips.")


if __name__ == "__main__":
    main()
