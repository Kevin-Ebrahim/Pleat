"""Require complete desktop coverage in CI and release builds."""

import io
import os
import sys
import time
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path


def cases(suite):
    for test in suite:
        if isinstance(test, unittest.TestSuite):
            yield from cases(test)
        else:
            yield test


def run_batch(tests):
    log = io.StringIO()
    result = unittest.TextTestRunner(stream=log, verbosity=2).run(unittest.TestSuite(tests))
    passed = result.wasSuccessful() and not result.skipped and result.testsRun == len(tests)
    return log.getvalue(), passed


def main():
    start = time.monotonic()
    suite = unittest.defaultTestLoader.discover(str(Path(__file__).resolve().parents[1]))
    tests = list(cases(suite))
    if not tests:
        raise SystemExit("Desktop verification requires a nonempty run.")
    count = os.getenv("PLEAT_TEST_WORKERS", "4")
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
    with ProcessPoolExecutor(max_workers=workers) as pool:
        for log, passed in pool.map(run_batch, batches):
            sys.stderr.write(log)
            success &= passed
    print(f"Desktop verification took {time.monotonic() - start:.1f}s", flush=True)
    if not success:
        raise SystemExit("Desktop verification requires all tests to pass with no skips.")


if __name__ == "__main__":
    main()
