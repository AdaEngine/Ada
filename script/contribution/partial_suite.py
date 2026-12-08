"""Run a unittest file without the classes whose prerequisites this host lacks."""

import argparse
import os
from pathlib import Path
import sys
import unittest


def cases(suite):
    for item in suite:
        if isinstance(item, unittest.TestSuite):
            yield from cases(item)
        else:
            yield item


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", type=Path)
    parser.add_argument("--without", nargs="+", required=True)
    args = parser.parse_args(argv)
    loader = unittest.TestLoader()
    found = list(cases(loader.discover(str(args.suite.parent), pattern=args.suite.name)))
    if loader.errors:
        print("\n".join(loader.errors), file=sys.stderr)
        return 1
    unknown = set(args.without) - {type(case).__name__ for case in found}
    if unknown:
        print("Suite does not define the gated test classes: " + ", ".join(sorted(unknown)), file=sys.stderr)
        return 1
    remaining = unittest.TestSuite(case for case in found if type(case).__name__ not in args.without)
    return 0 if unittest.TextTestRunner().run(remaining).wasSuccessful() else 1


if __name__ == "__main__":
    # Import as `python -m unittest` does: from the working directory, not from this file's directory.
    sys.path[0] = os.getcwd()
    raise SystemExit(main())
