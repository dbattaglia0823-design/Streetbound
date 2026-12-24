"""Bound the native editor's isolated publication subprocess.

The publisher commits the active pointer atomically and only after validating
both immutable files. A timeout is an unconfirmed result, never a promise
that the pointer did not change.
"""
import pathlib
import subprocess
import sys

TIMEOUT_SECONDS = 300


def main():
    publisher = pathlib.Path(__file__).with_name("publish_custom_world.py")
    try:
        result = subprocess.run([sys.executable, str(publisher), *sys.argv[1:]],
                                timeout=TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired:
        print("Map publication timed out after five minutes. Inspect the current PLAY selection before retrying; the saved draft was retained.", file=sys.stderr)
        return 124
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
